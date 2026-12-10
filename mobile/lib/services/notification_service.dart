import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/services/auth_storage.dart';
import '../core/services/api_service.dart';
import '../core/services/local_database.dart';
import '../core/services/event_cache_scope.dart';
import '../core/utils/notification_identity.dart';
import '../models/event_model.dart';
import '../models/notification_payload.dart';
import '../firebase_options.dart';
import '../repositories/notification_repository.dart';
import '../repositories/proposal_repository.dart';
import '../routes/app_routes.dart';
import 'event_notification_coordinator.dart';

/// Handler untuk pesan FCM yang tiba saat aplikasi berada di background
/// atau sudah ditutup (terminated).
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    final payload = NotificationPayload.parse(message.data);
    if (payload?.ownerId == null) {
      return; // Unscoped legacy pushes cannot select an account.
    }
    final db = LocalDatabase.instance;
    if (!await db.ensureInitialized()) return;
    if (await db.getOwnerUserId() != payload!.ownerId) return;
    await db.queueNotificationHint(payload.toJson());
  } catch (_) {
    debugPrint(
      'Hint notifikasi background belum dapat disimpan. REST akan direkonsiliasi saat aplikasi dibuka.',
    );
  }
}

/// Mengatur izin notifikasi, registrasi Firebase Installation ID (FID),
/// notifikasi pop-up heads-up Android, sinkronisasi ke [NotificationRepository],
/// serta navigasi FCM untuk SPONTAN.
class NotificationService implements EventNotificationDevice {
  NotificationService._internal();

  static final NotificationService instance = NotificationService._internal();

  static const String androidChannelId = 'spontan_high_importance';
  static const String androidChannelName = 'Notifikasi SPONTAN';
  static const String androidChannelDescription =
      'Notifikasi pop-up untuk pembaruan status proposal dan sponsorship SPONTAN.';

  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  /// Firebase Installation ID perangkat ini (untuk direct-send FID / pengujian).
  final ValueNotifier<String?> installationId = ValueNotifier<String?>(null);

  /// FCM Registration Token perangkat ini (untuk dialog "Add an FCM registration token" di Firebase Console).
  final ValueNotifier<String?> fcmToken = ValueNotifier<String?>(null);

  /// Status izin notifikasi pengguna.
  final ValueNotifier<AuthorizationStatus?> authorizationStatus =
      ValueNotifier<AuthorizationStatus?>(null);

  /// Pesan kesalahan registrasi/inisialisasi terbaru (jika ada).
  final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);

  StreamSubscription<String>? _registrationSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedAppSubscription;
  final Set<String> _recordedMessageIds = <String>{};

  RemoteMessage? _pendingNavigationMessage;
  bool _initialized = false;
  bool _localNotificationsReady = false;
  String? _verifiedOwner;
  Map<String, dynamic>? _pendingNavigationData;
  final ValueNotifier<String?> navigationNotice = ValueNotifier(null);
  EventNotificationCoordinator? _coordinator;
  EventNotificationCoordinator get _eventNotifications =>
      _coordinator ??= EventNotificationCoordinator(
        device: this,
        isCurrentOwner: (owner) =>
            _verifiedOwner == owner &&
            '${AuthStorage.currentUser.value?.idUser}' == owner &&
            AuthStorage.cachedToken != null,
      );

  void configureDebugCoordinator(EventNotificationCoordinator coordinator) {
    if (kReleaseMode) throw StateError('Clock injection is debug-only');
    _coordinator = coordinator;
  }

  void bindVerifiedSession(String? owner) {
    _verifiedOwner = owner;
  }

  Future<void> onEventsConfirmed(
    List<EventModel> events, {
    bool completeSnapshot = true,
  }) async {
    final owner = _verifiedOwner;
    if (owner == null || AuthStorage.cachedToken == null) return;
    final available = events
        .where(
          (event) => completeSnapshot
              ? !EventCacheScope.isDeleted('${event.idEvent}')
              : EventCacheScope.canApplySave('${event.idEvent}'),
        )
        .toList();
    try {
      await _eventNotifications.sync(
        owner,
        available,
        completeSnapshot: completeSnapshot,
      );
    } catch (_) {
      lastError.value =
          'Pengingat belum tersinkron. Muat ulang saat aplikasi aktif.';
    }
  }

  Future<void> onEventDeleted(int id) async {
    final owner = _verifiedOwner;
    if (owner == null) return;
    try {
      await _eventNotifications.remove(owner, '$id');
    } catch (_) {
      lastError.value = 'Pembatalan pengingat belum selesai. Buka kembali aplikasi untuk rekonsiliasi.';
    }
  }

  Future<void> reconcileCachedSchedules() async {
    final owner = _verifiedOwner;
    if (owner == null) return;
    try {
      await _eventNotifications.resume(owner);
    } catch (_) {
      lastError.value = 'Pengingat belum dapat dipulihkan. Coba muat ulang.';
    }
  }

  /// Saat ini konfigurasi Firebase (`firebase_options.dart`) tersedia untuk Android.
  bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get isInitialized => _initialized;

  Future<void> initializeLocalDevice() async {
    if (isSupportedPlatform && !_localNotificationsReady) {
      await _initLocalNotifications();
    }
  }

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  Future<void> init() async {
    if (!isSupportedPlatform) return;

    if (!_localNotificationsReady) {
      try {
        await _initLocalNotifications();
      } catch (e) {
        debugPrint('Gagal inisialisasi local notifications: $e');
      }
    }

    if (_initialized) return;

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      await _requestPermission();
      _listenRegistration();
      await _messaging.register();
      await _loadFcmToken();
      _listenMessages();

      _pendingNavigationMessage = await _messaging.getInitialMessage();
      lastError.value = null;
      _initialized = true;
    } catch (e) {
      lastError.value = e.toString();
      debugPrint('Gagal inisialisasi NotificationService: $e');
    }
  }

  Future<void> _initLocalNotifications() async {
    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const initSettings = InitializationSettings(android: androidSettings);

    await _localNotifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        final payload = response.payload;
        if (payload == null || payload.isEmpty) return;
        try {
          final decoded = jsonDecode(payload);
          if (decoded is Map<String, dynamic>) {
            unawaited(handleDataNavigation(decoded));
          }
        } catch (e) {
          debugPrint('Gagal membaca payload notifikasi: $e');
        }
      },
    );
    tzdata.initializeTimeZones();
    final launch = await _localNotifications.getNotificationAppLaunchDetails();
    final launchPayload = launch?.notificationResponse?.payload;
    if (launch?.didNotificationLaunchApp == true && launchPayload != null) {
      try {
        _pendingNavigationData = Map<String, dynamic>.from(
          jsonDecode(launchPayload) as Map,
        );
      } catch (_) {}
    }

    final androidPlugin = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        androidChannelId,
        androidChannelName,
        description: androidChannelDescription,
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      ),
    );
    _localNotificationsReady = true;
  }

  Future<void> _requestPermission() async {
    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    authorizationStatus.value = settings.authorizationStatus;
    debugPrint('Status izin notifikasi FCM: ${settings.authorizationStatus}');
  }

  void _listenRegistration() {
    _registrationSubscription?.cancel();
    _registrationSubscription = _messaging.onRegistered.listen(
      (String id) {
        installationId.value = id;
        lastError.value = null;
      },
      onError: (Object error) {
        lastError.value = error.toString();
        debugPrint('Gagal registrasi ke FCM: $error');
      },
    );

    _tokenRefreshSubscription?.cancel();
    // ignore: deprecated_member_use
    _tokenRefreshSubscription = _messaging.onTokenRefresh.listen(
      (String token) {
        fcmToken.value = token;
      },
      onError: (Object error) {
        debugPrint('Gagal refresh FCM token: $error');
      },
    );
  }

  Future<void> _loadFcmToken() async {
    try {
      // ignore: deprecated_member_use
      final token = await _messaging.getToken();
      if (token != null && token.isNotEmpty) {
        fcmToken.value = token;
      }
    } catch (e) {
      debugPrint('Gagal mengambil FCM token: $e');
    }
  }

  /// Menampilkan pop-up notifikasi lokal untuk memastikan channel heads-up Android aktif.
  Future<void> showLocalTestPopup() async {
    const testMessage = RemoteMessage(
      notification: RemoteNotification(
        title: 'Proposal Diterima!',
        body:
            'Uji pop-up notifikasi SPONTAN berhasil tampil dari layar atas HP.',
      ),
      data: {'type': 'proposal_detail', 'status': 'accepted'},
    );
    recordRemoteMessage(testMessage);
    await _showHeadsUpNotification(testMessage);
  }

  void _listenMessages() {
    _foregroundSubscription?.cancel();
    _foregroundSubscription = FirebaseMessaging.onMessage.listen((message) {
      recordRemoteMessage(message);
    });

    _openedAppSubscription?.cancel();
    _openedAppSubscription = FirebaseMessaging.onMessageOpenedApp.listen((
      message,
    ) {
      recordRemoteMessage(message);
      unawaited(handleMessageTap(message));
    });
  }

  /// Memproses notifikasi yang men-trigger peluncuran aplikasi dari kondisi terminated.
  Future<void> processPendingNavigation() async {
    if (AuthStorage.cachedToken == null || AuthStorage.cachedToken!.isEmpty) {
      _pendingNavigationMessage = null;
      _pendingNavigationData = null;
      return;
    }
    if (_verifiedOwner == null) return;
    if (LocalDatabase.instance.isReady) {
      for (final data in await LocalDatabase.instance.notificationHints(
        _verifiedOwner!,
      )) {
        final payload = NotificationPayload.parse(data);
        if (payload != null) await _recordScopedMessage(payload);
      }
      await LocalDatabase.instance.clearNotificationHints();
    }
    final local = _pendingNavigationData;
    _pendingNavigationData = null;
    if (local != null) await handleDataNavigation(local);
    final pending = _pendingNavigationMessage;
    if (pending == null) return;
    _pendingNavigationMessage = null;
    recordRemoteMessage(pending);
    await handleMessageTap(pending);
  }

  /// Membersihkan antrean navigasi notifikasi & pop-up lokal milik sesi lama saat logout / ganti akun (Task P2.3).
  Future<void> clearPendingSessionState() async {
    _verifiedOwner = null;
    _pendingNavigationMessage = null;
    _pendingNavigationData = null;
    _recordedMessageIds.clear();
    await _eventNotifications.clearSession();
    if (LocalDatabase.instance.isReady) {
      await LocalDatabase.instance.clearNotificationHints();
    }
    if (_localNotificationsReady && isSupportedPlatform) {
      try {
        await _localNotifications.cancelAll();
      } catch (_) {}
    }
  }

  /// Menyimpan pesan FCM ke [NotificationRepository] agar muncul di tab Notifikasi.
  void recordRemoteMessage(RemoteMessage message) {
    final payload = NotificationPayload.parse(message.data);
    if (payload != null && (payload.isEvent || _verifiedOwner != null)) {
      unawaited(_recordScopedMessage(payload));
      return;
    }
    // Legacy standalone/demo proposal notifications remain compatible. Real
    // accounts always validate entity ownership before accepting display text.
    if (AuthStorage.cachedToken != null &&
        (_verifiedOwner == null || payload == null)) {
      return;
    }
    final messageId = message.messageId;
    if (messageId != null && messageId.isNotEmpty) {
      if (_recordedMessageIds.contains(messageId)) return;
      _recordedMessageIds.add(messageId);
    }

    final title =
        message.notification?.title ??
        message.data['title']?.toString() ??
        'Pembaruan SPONTAN';
    final body =
        message.notification?.body ??
        message.data['body']?.toString() ??
        'Ada pembaruan baru terkait sponsorship event Anda.';

    final rawType =
        (message.data['notifType'] ??
                message.data['status'] ??
                message.data['type'])
            ?.toString()
            .toLowerCase();

    final mappedType = _resolveNotificationType(rawType, title);

    NotificationRepository.instance.addNotification(
      title: title,
      message: body,
      type: mappedType,
      proposalId: payload?.proposalId,
      businessKey: payload?.proposalId != null
          ? 'proposal:${NotificationRepository.instance.ownerId}:${payload!.proposalId}:$mappedType'
          : messageId == null
          ? null
          : 'fcm:${NotificationRepository.instance.ownerId}:$messageId',
      payload: payload?.toJson(),
    );
  }

  Future<void> _recordScopedMessage(NotificationPayload payload) async {
    final owner = _verifiedOwner;
    final epoch = AuthStorage.sessionEpoch;
    if (owner == null ||
        (payload.ownerId != null && payload.ownerId != owner)) {
      return;
    }
    try {
      if (payload.isEvent) {
        final event = await ApiService.getEvent(int.parse(payload.eventId!));
        if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) {
          return;
        }
        await onEventsConfirmed([event], completeSnapshot: false);
      } else {
        await ProposalRepository.instance.refreshProposalStatuses();
        if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) {
          return;
        }
        if (ProposalRepository.instance.lastSyncUsedFallback) return;
        final proposal = await ProposalRepository.instance.getById(
          payload.proposalId!,
        );
        if (proposal == null) return;
        if (proposal.status.toLowerCase() == 'pending') {
          NotificationRepository.instance.notifyProposalSubmitted(proposal);
        } else if ([
          'accepted',
          'rejected',
        ].contains(proposal.status.toLowerCase())) {
          NotificationRepository.instance.notifyProposalStatusChanged(proposal);
        }
      }
    } catch (_) {
      /* REST snapshot will retry; never trust unverified push text. */
    }
  }

  String _resolveNotificationType(String? rawType, String title) {
    switch (rawType) {
      case 'accepted':
      case 'diterima':
        return 'accepted';
      case 'rejected':
      case 'ditolak':
        return 'rejected';
      case 'submitted':
      case 'pending':
      case 'terkirim':
        return 'submitted';
      case 'reminder':
      case 'pengingat':
        return 'reminder';
    }

    final lowerTitle = title.toLowerCase();
    if (lowerTitle.contains('diterima') || lowerTitle.contains('disetujui')) {
      return 'accepted';
    }
    if (lowerTitle.contains('ditolak')) {
      return 'rejected';
    }
    if (lowerTitle.contains('terkirim')) {
      return 'submitted';
    }
    if (lowerTitle.contains('deadline') || lowerTitle.contains('pengingat')) {
      return 'reminder';
    }
    return 'matching';
  }

  /// Menampilkan pop-up notifikasi sistem (heads-up) dari layar atas HP
  /// untuk aktivitas lokal aplikasi (mis. Proposal Terkirim / Diterima / Ditolak).
  Future<void> showSystemPopup({
    required String title,
    required String body,
    Map<String, dynamic> data = const {},
    int? notificationId,
  }) async {
    final epoch = AuthStorage.sessionEpoch;
    final owner = data['ownerId']?.toString();
    if (owner != null && owner != 'demo' && owner != _verifiedOwner) return;
    if (!isSupportedPlatform) return;
    if (!_localNotificationsReady) {
      try {
        await _initLocalNotifications();
      } catch (_) {
        return;
      }
    }
    if (epoch != AuthStorage.sessionEpoch) return;
    await _showHeadsUpNotification(
      RemoteMessage(
        notification: RemoteNotification(title: title, body: body),
        data: data,
      ),
      notificationId: notificationId,
    );
  }

  /// Menampilkan pop-up notifikasi sistem (heads-up) dari layar atas HP
  /// saat pesan FCM diterima di foreground.
  Future<void> _showHeadsUpNotification(
    RemoteMessage message, {
    int? notificationId,
  }) async {
    final deviceId =
        notificationId ??
        notificationDeviceId(
          message.messageId ?? '${DateTime.now().microsecondsSinceEpoch}',
        );

    try {
      await _localNotifications.show(
        deviceId,
        'Pembaruan SPONTAN',
        'Buka aplikasi untuk melihat pembaruan akun Anda.',
        NotificationDetails(
          android: AndroidNotificationDetails(
            androidChannelId,
            androidChannelName,
            channelDescription: androidChannelDescription,
            importance: Importance.max,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
            ticker: 'Pembaruan SPONTAN',
            category: AndroidNotificationCategory.status,
            visibility: NotificationVisibility.private,
            onlyAlertOnce: true,
            playSound: true,
            enableVibration: true,
          ),
        ),
        payload: message.data.isEmpty ? null : jsonEncode(message.data),
      );
    } catch (e) {
      debugPrint('Gagal menampilkan pop-up notifikasi: $e');
    }
  }

  /// Menangani klik notifikasi FCM untuk membuka detail proposal terkait.
  Future<void> handleMessageTap(RemoteMessage message) async {
    await handleDataNavigation(message.data);
  }

  Future<void> handleDataNavigation(Map<String, dynamic> data) async {
    if (AuthStorage.cachedToken == null || AuthStorage.cachedToken!.isEmpty) {
      return;
    }
    if (_verifiedOwner == null) {
      _pendingNavigationData = Map.of(data);
      return;
    }
    final payload = NotificationPayload.parse(data);
    final owner = _verifiedOwner;
    final epoch = AuthStorage.sessionEpoch;
    if (payload == null ||
        (payload.ownerId != null && payload.ownerId != owner)) {
      navigationNotice.value =
          'Notifikasi ini tidak tersedia untuk akun aktif.';
      return;
    }
    try {
      if (payload.isEvent) {
        final event = await ApiService.getEvent(int.parse(payload.eventId!));
        if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) {
          return;
        }
        if ('${event.idPembuat}' != owner) throw StateError('Owner mismatch');
        await onEventsConfirmed([event], completeSnapshot: false);
        if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) {
          return;
        }
        if (payload.businessKey != null) {
          await NotificationRepository.instance.markRead(payload.businessKey!);
        }
        if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) {
          return;
        }
        navigatorKey.currentState?.pushNamed(
          AppRoutes.eventDetail,
          arguments: event.idEvent,
        );
        return;
      }
      // Refresh even when a cached proposal exists. A stale cache cannot prove
      // current ownership or that the proposal still exists after deletion.
      await ProposalRepository.instance.refreshProposalStatuses();
      if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) return;
      if (ProposalRepository.instance.lastSyncUsedFallback) {
        navigationNotice.value = 'Belum dapat memverifikasi proposal. Periksa koneksi lalu coba lagi.';
        return;
      }
      final proposal = await ProposalRepository.instance.getById(
        payload.proposalId!,
      );
      if (proposal != null) {
        if (payload.businessKey != null) {
          await NotificationRepository.instance.markRead(payload.businessKey!);
        }
        if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) {
          return;
        }
        navigatorKey.currentState?.pushNamed(
          AppRoutes.proposalDetail,
          arguments: proposal,
        );
        return;
      }
      navigationNotice.value =
          'Proposal sudah tidak tersedia untuk akun aktif.';
    } on ApiFailure catch (error) {
      navigationNotice.value =
          error.statusCode == 404 || error.statusCode == 403
          ? 'Event sudah tidak tersedia untuk akun aktif.'
          : 'Belum dapat membuka notifikasi. Periksa koneksi lalu coba lagi.';
    } catch (_) {
      navigationNotice.value = 'Notifikasi sudah tidak tersedia.';
    }
  }

  @override
  Future<bool> notificationsEnabled() async {
    if (!isSupportedPlatform || !_localNotificationsReady) return false;
    final enabled =
        await _localNotifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.areNotificationsEnabled() ??
        false;
    authorizationStatus.value = enabled
        ? AuthorizationStatus.authorized
        : AuthorizationStatus.denied;
    return enabled;
  }

  Future<void> requestDevicePermission() async {
    if (!isSupportedPlatform) return;
    if (!_localNotificationsReady) await _initLocalNotifications();
    final granted = await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    authorizationStatus.value = granted == true
        ? AuthorizationStatus.authorized
        : AuthorizationStatus.denied;
    await reconcileCachedSchedules();
  }

  @override
  Future<Map<int, Map<String, dynamic>>> pendingEventNotifications() async {
    if (!isSupportedPlatform || !_localNotificationsReady) return {};
    final result = <int, Map<String, dynamic>>{};
    for (final item
        in await _localNotifications.pendingNotificationRequests()) {
      try {
        final data = Map<String, dynamic>.from(
          jsonDecode(item.payload ?? '') as Map,
        );
        if (NotificationPayload.parse(data)?.isEvent == true) {
          result[item.id] = data;
        }
      } catch (_) {}
    }
    return result;
  }

  @override
  Future<Set<int>> displayedNotificationIds() async {
    if (!isSupportedPlatform || !_localNotificationsReady) return {};
    return {
      for (final item in await _localNotifications.getActiveNotifications())
        item.id!,
    };
  }

  @override
  Future<void> scheduleEvent(
    int id,
    DateTime due,
    Map<String, dynamic> payload, {
    String? debugLabel,
  }) async {
    await _localNotifications.zonedSchedule(
      id,
      kDebugMode
          ? debugLabel ?? 'Pengingat event SPONTAN'
          : 'Pengingat event SPONTAN',
      'Buka aplikasi untuk memeriksa jadwal event Anda.',
      tz.TZDateTime.from(due, tz.getLocation('Asia/Jakarta')),
      const NotificationDetails(
        android: AndroidNotificationDetails(
          androidChannelId,
          androidChannelName,
          channelDescription: androidChannelDescription,
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.private,
          onlyAlertOnce: true,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: jsonEncode(payload),
    );
  }

  @override
  Future<bool> presentEvent(int id, Map<String, dynamic> payload) async {
    if (!await notificationsEnabled()) return false;
    await _localNotifications.show(
      id,
      'Pembaruan event SPONTAN',
      'Buka aplikasi untuk melihat pengingat atau perubahan status event.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          androidChannelId,
          androidChannelName,
          channelDescription: androidChannelDescription,
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.private,
          onlyAlertOnce: true,
        ),
      ),
      payload: jsonEncode(payload),
    );
    return true;
  }

  @override
  Future<void> cancelEvent(int id) async {
    if (isSupportedPlatform && _localNotificationsReady) {
      await _localNotifications.cancel(id);
    }
  }

  void dispose() {
    _registrationSubscription?.cancel();
    _tokenRefreshSubscription?.cancel();
    _foregroundSubscription?.cancel();
    _openedAppSubscription?.cancel();
    installationId.dispose();
    fcmToken.dispose();
    authorizationStatus.dispose();
    lastError.dispose();
  }
}
