import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/services/api_service.dart';
import '../core/services/auth_storage.dart';
import '../core/services/event_cache_scope.dart';
import '../core/services/local_database.dart';
import '../core/utils/notification_identity.dart';
import '../firebase_options.dart';
import '../models/event_model.dart';
import '../models/notification_payload.dart';
import '../repositories/notification_repository.dart';
import '../repositories/proposal_repository.dart';
import '../routes/app_routes.dart';
import 'event_notification_coordinator.dart';

/// Status gabungan izin notifikasi OS dan konfigurasi channel Android.
class NotificationDeviceStatus {
  final bool appEnabled;
  final bool channelExists;
  final bool channelBlocked;
  final int channelImportance;
  final bool canHeadsUp;

  const NotificationDeviceStatus({
    required this.appEnabled,
    required this.channelExists,
    required this.channelBlocked,
    required this.channelImportance,
    required this.canHeadsUp,
  });

  bool get isChannelRestricted => appEnabled && (channelBlocked || !canHeadsUp);
  bool get needsUserAction => !appEnabled || isChannelRestricted;
}

/// Handler untuk pesan FCM yang tiba saat aplikasi berada di background
/// atau sudah ditutup (terminated, non force-stop).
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

    // Untuk pesan data-only FCM (tanpa blok `notification` dari server),
    // tampilkan heads-up notification native agar muncul di layar & panel Android.
    if (message.notification == null &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      final plugin = FlutterLocalNotificationsPlugin();
      const initSettings = InitializationSettings(
        android: AndroidInitializationSettings(
          NotificationService.androidSmallIcon,
        ),
      );
      await plugin.initialize(initSettings);
      final androidPlugin = plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          NotificationService.androidChannelId,
          NotificationService.androidChannelName,
          description: NotificationService.androidChannelDescription,
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
        ),
      );
      final rawTitle = message.data['title']?.toString().trim();
      final rawBody = message.data['body']?.toString().trim();
      final title = (rawTitle != null && rawTitle.isNotEmpty)
          ? rawTitle
          : 'Pembaruan SPONTAN';
      final body = (rawBody != null && rawBody.isNotEmpty)
          ? rawBody
          : 'Buka aplikasi untuk melihat pembaruan event atau proposal Anda.';
      final deviceId = notificationDeviceId(
        payload.businessKey ??
            message.messageId ??
            '${payload.type}:${payload.eventId ?? payload.proposalId}',
      );
      await plugin.show(
        deviceId,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            NotificationService.androidChannelId,
            NotificationService.androidChannelName,
            channelDescription: NotificationService.androidChannelDescription,
            importance: Importance.max,
            priority: Priority.max,
            icon: NotificationService.androidSmallIcon,
            ticker: 'Notifikasi SPONTAN',
            category: AndroidNotificationCategory.status,
            visibility: NotificationVisibility.public,
            autoCancel: true,
            showWhen: true,
            onlyAlertOnce: true,
            playSound: true,
            enableVibration: true,
          ),
        ),
        payload: jsonEncode(payload.toJson()),
      );
    }
  } catch (_) {
    debugPrint(
      'Hint notifikasi background belum dapat disimpan. REST akan direkonsiliasi saat aplikasi dibuka.',
    );
  }
}

/// Mengatur izin notifikasi, pemeriksaan channel Android, registrasi FCM,
/// notifikasi pop-up heads-up Android, sinkronisasi ke [NotificationRepository],
/// serta navigasi notifikasi untuk SPONTAN.
class NotificationService implements EventNotificationDevice {
  NotificationService._internal();

  static final NotificationService instance = NotificationService._internal();

  static const String androidChannelId = 'spontan_high_importance';
  static const String androidChannelName = 'Notifikasi SPONTAN';
  static const String androidChannelDescription =
      'Notifikasi pop-up untuk pembaruan status event, pengingat H-7, dan proposal sponsorship SPONTAN.';
  static const String androidSmallIcon = 'ic_stat_spontan';
  static const String _promptedOnceKey = 'spontan_notif_prompted_once_v1';
  static const MethodChannel _settingsChannel = MethodChannel(
    'com.spontan.spontan/notification_settings',
  );

  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  /// Firebase Installation ID perangkat ini (untuk diagnostik debug).
  final ValueNotifier<String?> installationId = ValueNotifier<String?>(null);

  /// FCM Registration Token perangkat ini (disinkronkan ke backend saat login).
  final ValueNotifier<String?> fcmToken = ValueNotifier<String?>(null);

  /// Status izin notifikasi pengguna.
  final ValueNotifier<AuthorizationStatus?> authorizationStatus =
      ValueNotifier<AuthorizationStatus?>(null);

  /// Status detail izin aplikasi & channel heads-up Android.
  final ValueNotifier<NotificationDeviceStatus?> deviceStatus =
      ValueNotifier<NotificationDeviceStatus?>(null);

  /// Pesan kesalahan sinkronisasi pengingat terbaru (jika ada).
  final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);

  /// Pesan kesalahan registrasi FCM / token perangkat terbaru (jika ada).
  final ValueNotifier<String?> fcmError = ValueNotifier<String?>(null);

  StreamSubscription<String>? _registrationSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedAppSubscription;
  final Set<String> _recordedMessageIds = <String>{};

  RemoteMessage? _pendingNavigationMessage;
  bool _initialized = false;
  bool _localNotificationsReady = false;
  bool _promptedInCurrentRun = false;
  String? _verifiedOwner;
  String? _lastSyncedToken;
  String? _lastSyncedOwner;
  Map<String, dynamic>? _pendingNavigationData;
  final ValueNotifier<String?> navigationNotice = ValueNotifier(null);
  final ValueNotifier<int?> requestedTabIndex = ValueNotifier<int?>(null);
  EventNotificationCoordinator? _coordinator;

  int? consumeRequestedTab() {
    final target = requestedTabIndex.value;
    requestedTabIndex.value = null;
    return target;
  }

  void openMainTab(int index) {
    navigatorKey.currentState?.popUntil((route) => route.isFirst);
    requestedTabIndex.value = index;
  }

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
    if (owner != null && owner.isNotEmpty) {
      unawaited(syncDeviceTokenWithBackend());
    }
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
      lastError.value =
          'Pembatalan pengingat belum selesai. Buka kembali aplikasi untuk rekonsiliasi.';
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
    if (isSupportedPlatform) {
      await refreshPermissionAndChannelStatus();
    }
  }

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  Future<void> init({bool requestPermissionOnInit = false}) async {
    if (!isSupportedPlatform) return;

    if (!_localNotificationsReady) {
      try {
        await _initLocalNotifications();
      } catch (e) {
        debugPrint('Gagal inisialisasi local notifications: $e');
      }
    }

    if (_initialized) {
      await refreshPermissionAndChannelStatus();
      return;
    }

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      if (requestPermissionOnInit) {
        await _requestPermission();
      }
      await refreshPermissionAndChannelStatus();
      _listenRegistration();
      try {
        await _messaging.register();
      } catch (e) {
        debugPrint('Registrasi FID FCM belum selesai: $e');
      }
      await _loadFcmToken();
      _listenMessages();

      _pendingNavigationMessage = await _messaging.getInitialMessage();
      lastError.value = null;
      _initialized = true;
    } catch (e) {
      fcmError.value = e.toString();
      lastError.value = e.toString();
      debugPrint('Gagal inisialisasi NotificationService: $e');
    }
  }

  Future<void> refreshFcmTokens() async {
    if (!isSupportedPlatform) return;
    if (!_initialized) {
      await init();
      return;
    }
    fcmError.value = null;
    await refreshPermissionAndChannelStatus();
    try {
      await _messaging.register();
    } catch (e) {
      debugPrint('Registrasi ulang FID FCM belum selesai: $e');
    }
    await _loadFcmToken();
  }

  Future<void> _initLocalNotifications() async {
    const androidSettings = AndroidInitializationSettings(androidSmallIcon);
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
        fcmError.value = null;
      },
      onError: (Object error) {
        debugPrint('Gagal registrasi ke FCM: $error');
      },
    );

    _tokenRefreshSubscription?.cancel();
    // ignore: deprecated_member_use
    _tokenRefreshSubscription = _messaging.onTokenRefresh.listen(
      (String token) {
        fcmToken.value = token;
        unawaited(syncDeviceTokenWithBackend());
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
        fcmError.value = null;
        unawaited(syncDeviceTokenWithBackend());
      }
    } catch (e) {
      fcmError.value = e.toString();
      debugPrint('Gagal mengambil FCM token: $e');
    }
  }

  /// Menyelaraskan token perangkat FCM ke backend untuk sesi login aktif.
  Future<bool> syncDeviceTokenWithBackend() async {
    final owner = _verifiedOwner;
    final token = fcmToken.value?.trim();
    if (owner == null ||
        owner.isEmpty ||
        token == null ||
        token.isEmpty ||
        AuthStorage.cachedToken == null) {
      return false;
    }
    if (_lastSyncedOwner == owner && _lastSyncedToken == token) {
      return true;
    }
    final ok = await ApiService.registerDeviceToken(token, platform: 'android');
    if (ok && _verifiedOwner == owner && fcmToken.value?.trim() == token) {
      _lastSyncedOwner = owner;
      _lastSyncedToken = token;
    }
    return ok;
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
      recordRemoteMessage(message, showForegroundPopup: true);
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

  /// Membersihkan antrean navigasi notifikasi, token FCM, & pop-up lokal milik sesi lama saat logout / ganti akun.
  Future<void> clearPendingSessionState({String? previousAuthToken}) async {
    final tokenToRevoke = fcmToken.value?.trim() ?? _lastSyncedToken;
    _verifiedOwner = null;
    _lastSyncedOwner = null;
    _lastSyncedToken = null;
    _pendingNavigationMessage = null;
    _pendingNavigationData = null;
    _recordedMessageIds.clear();

    if (previousAuthToken != null &&
        previousAuthToken.isNotEmpty &&
        tokenToRevoke != null &&
        tokenToRevoke.isNotEmpty) {
      await ApiService.unregisterDeviceToken(
        fcmToken: tokenToRevoke,
        authToken: previousAuthToken,
      );
    }

    await _eventNotifications.clearSession();
    if (LocalDatabase.instance.isReady) {
      await LocalDatabase.instance.clearNotificationHints();
    }
    if (_localNotificationsReady && isSupportedPlatform) {
      try {
        await _localNotifications.cancelAll();
      } catch (_) {}
    }
    if (_initialized && isSupportedPlatform) {
      try {
        // ignore: deprecated_member_use
        await _messaging.deleteToken();
        fcmToken.value = null;
        unawaited(_loadFcmToken());
      } catch (_) {}
    }
  }

  /// Menyimpan pesan FCM ke [NotificationRepository] agar muncul di tab Notifikasi.
  void recordRemoteMessage(
    RemoteMessage message, {
    bool showForegroundPopup = false,
  }) {
    final rawOwner =
        (message.data['ownerId'] ?? message.data['owner_user_id'])?.toString();
    final hasForeignOwner = rawOwner != null &&
        rawOwner.isNotEmpty &&
        rawOwner != 'demo' &&
        rawOwner != _verifiedOwner;
    final rawVersion = message.data['v'];
    final hasUnsupportedVersion =
        rawVersion != null && ![1, 2, '1', '2'].contains(rawVersion);

    final payload = NotificationPayload.parse(message.data);
    if (payload != null &&
        (payload.isEvent ||
            (!payload.isSponsorMatching && _verifiedOwner != null))) {
      unawaited(_recordScopedMessage(payload));
      if (showForegroundPopup &&
          message.notification != null &&
          !hasForeignOwner &&
          !hasUnsupportedVersion) {
        final title = message.notification?.title?.trim();
        final body = message.notification?.body?.trim();
        final popupKey =
            'fcm:${_verifiedOwner ?? 'guest'}:${message.messageId ?? DateTime.now().microsecondsSinceEpoch}';
        unawaited(
          _presentForegroundMessageIfAllowed(
            businessKey: popupKey,
            message: message,
            title: (title != null && title.isNotEmpty)
                ? title
                : 'Pembaruan SPONTAN',
            body: (body != null && body.isNotEmpty)
                ? body
                : 'Buka aplikasi untuk melihat pembaruan akun Anda.',
          ),
        );
      }
      return;
    }

    final isConsoleNotification =
        message.notification != null && !hasForeignOwner && !hasUnsupportedVersion;

    // Legacy standalone/demo proposal notifications remain compatible. Real
    // accounts always validate entity ownership before accepting display text.
    if (AuthStorage.cachedToken != null &&
        (_verifiedOwner == null ||
            hasForeignOwner ||
            hasUnsupportedVersion ||
            (payload == null && !isConsoleNotification))) {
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
                message.data['type'] ??
                message.data['target'])
            ?.toString()
            .toLowerCase();

    final mappedType = _resolveNotificationType(rawType, title);
    final businessKey = payload?.businessKey ??
        (payload?.proposalId != null
            ? 'proposal:${NotificationRepository.instance.ownerId}:${payload!.proposalId}:$mappedType'
            : messageId == null
            ? null
            : 'fcm:${NotificationRepository.instance.ownerId}:$messageId');

    final storedPayload = payload?.toJson() ??
        (message.data.isNotEmpty
            ? Map<String, dynamic>.from(message.data)
            : <String, dynamic>{'target': 'notifications'});

    NotificationRepository.instance.addNotification(
      title: title,
      message: body,
      type: mappedType,
      eventId: payload?.eventId,
      proposalId: payload?.proposalId,
      businessKey: businessKey,
      payload: storedPayload,
    );

    if (showForegroundPopup) {
      unawaited(
        _presentForegroundMessageIfAllowed(
          businessKey: businessKey,
          message: message,
          title: title,
          body: body,
        ),
      );
    }
  }

  Future<void> _presentForegroundMessageIfAllowed({
    required String? businessKey,
    required RemoteMessage message,
    required String title,
    required String body,
  }) async {
    if (!await notificationsEnabled()) return;
    if (businessKey != null) {
      if (!await NotificationRepository.instance.claimPresentation(
        businessKey,
      )) {
        return;
      }
    }
    final shown = await showSystemPopup(
      title: title,
      body: body,
      data: message.data,
      notificationId: businessKey != null
          ? notificationDeviceId(businessKey)
          : null,
    );
    if (businessKey != null) {
      if (shown) {
        await NotificationRepository.instance.markPresented(businessKey);
      } else {
        await NotificationRepository.instance.releasePresentation(businessKey);
      }
    }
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
      } else if (payload.proposalId != null) {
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
          'cancelled',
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
      case 'cancelled':
      case 'dibatalkan':
        return 'cancelled';
      case 'submitted':
      case 'pending':
      case 'terkirim':
        return 'submitted';
      case 'reminder':
      case 'pengingat':
      case 'deadline_event':
        return 'reminder';
      case 'event_status':
        return 'event_status';
      case 'sponsor_matching':
      case 'matching':
        return 'matching';
    }

    final lowerTitle = title.toLowerCase();
    if (lowerTitle.contains('diterima') || lowerTitle.contains('disetujui')) {
      return 'accepted';
    }
    if (lowerTitle.contains('ditolak')) {
      return 'rejected';
    }
    if (lowerTitle.contains('dibatalkan')) {
      return 'cancelled';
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
  /// untuk aktivitas aplikasi (mis. Proposal Terkirim / Diterima / Ditolak).
  Future<bool> showSystemPopup({
    required String title,
    required String body,
    Map<String, dynamic> data = const {},
    int? notificationId,
  }) async {
    final epoch = AuthStorage.sessionEpoch;
    final owner = data['ownerId']?.toString();
    if (owner != null && owner != 'demo' && owner != _verifiedOwner) {
      return false;
    }
    if (!isSupportedPlatform) return false;
    if (!_localNotificationsReady) {
      try {
        await _initLocalNotifications();
      } catch (_) {
        return false;
      }
    }
    if (epoch != AuthStorage.sessionEpoch) return false;
    return _showHeadsUpNotification(
      RemoteMessage(
        notification: RemoteNotification(title: title, body: body),
        data: data,
      ),
      notificationId: notificationId,
    );
  }

  /// Menampilkan pop-up notifikasi sistem (heads-up) native Android dengan judul & isi relevan
  /// saat perangkat terbuka maupun saat layar terkunci.
  Future<bool> _showHeadsUpNotification(
    RemoteMessage message, {
    int? notificationId,
  }) async {
    final deviceId =
        notificationId ??
        notificationDeviceId(
          message.messageId ?? '${DateTime.now().microsecondsSinceEpoch}',
        );
    final rawTitle =
        message.notification?.title ?? message.data['title']?.toString();
    final rawBody =
        message.notification?.body ?? message.data['body']?.toString();
    final title = (rawTitle != null && rawTitle.trim().isNotEmpty)
        ? rawTitle.trim()
        : 'Pembaruan SPONTAN';
    final body = (rawBody != null && rawBody.trim().isNotEmpty)
        ? rawBody.trim()
        : 'Buka aplikasi untuk melihat pembaruan akun Anda.';
    final tapPayload = message.data.isEmpty
        ? const <String, dynamic>{'target': 'notifications'}
        : message.data;

    try {
      await _localNotifications.show(
        deviceId,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            androidChannelId,
            androidChannelName,
            channelDescription: androidChannelDescription,
            importance: Importance.max,
            priority: Priority.max,
            icon: androidSmallIcon,
            ticker: title,
            category: AndroidNotificationCategory.status,
            visibility: NotificationVisibility.public,
            autoCancel: true,
            showWhen: true,
            onlyAlertOnce: true,
            playSound: true,
            enableVibration: true,
          ),
        ),
        payload: jsonEncode(tapPayload),
      );
      return true;
    } catch (e) {
      debugPrint('Gagal menampilkan pop-up notifikasi: $e');
      return false;
    }
  }

  /// Menangani klik notifikasi FCM untuk membuka halaman tujuan terkait.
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
    final owner = _verifiedOwner;
    final epoch = AuthStorage.sessionEpoch;
    final rawVersion = data['v'];
    if (rawVersion != null && ![1, 2, '1', '2'].contains(rawVersion)) {
      navigationNotice.value =
          'Notifikasi ini tidak tersedia untuk akun aktif.';
      return;
    }
    final explicitOwner =
        (data['ownerId'] ?? data['owner_user_id'])?.toString().trim();
    if (explicitOwner != null &&
        explicitOwner.isNotEmpty &&
        explicitOwner != 'demo' &&
        explicitOwner != owner) {
      navigationNotice.value =
          'Notifikasi ini tidak tersedia untuk akun aktif.';
      return;
    }

    final payload = NotificationPayload.parse(data);
    final rawEventId =
        payload?.eventId ?? (data['eventId'] ?? data['event_id'])?.toString().trim();
    final parsedEventId = rawEventId != null ? int.tryParse(rawEventId) : null;
    final rawProposalId =
        payload?.proposalId ??
        (data['proposalId'] ?? data['proposal_id'])?.toString().trim();
    final rawKey =
        payload?.businessKey ??
        (data['businessKey'] ?? data['business_key'])?.toString().trim();

    Future<void> markTapRead() async {
      if (rawKey != null && rawKey.isNotEmpty) {
        await NotificationRepository.instance.markRead(rawKey);
      }
    }

    try {
      if (payload != null) {
        if (payload.isEvent ||
            (payload.isSponsorMatching && payload.eventId != null)) {
          final event = await ApiService.getEvent(int.parse(payload.eventId!));
          if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) {
            return;
          }
          if ('${event.idPembuat}' != owner) throw StateError('Owner mismatch');
          await onEventsConfirmed([event], completeSnapshot: false);
          if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) {
            return;
          }
          await markTapRead();
          if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) {
            return;
          }
          navigatorKey.currentState?.pushNamed(
            AppRoutes.eventDetail,
            arguments: event.idEvent,
          );
          return;
        }
        if (payload.isSponsorMatching) {
          await markTapRead();
          navigatorKey.currentState?.pushNamed(AppRoutes.savedSponsors);
          return;
        }
        // Refresh even when a cached proposal exists. A stale cache cannot prove
        // current ownership or that the proposal still exists after deletion.
        await ProposalRepository.instance.refreshProposalStatuses();
        if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) return;
        if (ProposalRepository.instance.lastSyncUsedFallback) {
          navigationNotice.value =
              'Belum dapat memverifikasi proposal. Periksa koneksi lalu coba lagi.';
          return;
        }
        final proposal = await ProposalRepository.instance.getById(
          payload.proposalId!,
        );
        if (proposal != null) {
          await markTapRead();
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
        return;
      }

      if (parsedEventId != null && parsedEventId > 0) {
        final event = await ApiService.getEvent(parsedEventId);
        if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) {
          return;
        }
        if ('${event.idPembuat}' != owner) throw StateError('Owner mismatch');
        await onEventsConfirmed([event], completeSnapshot: false);
        if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) {
          return;
        }
        await markTapRead();
        if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) {
          return;
        }
        navigatorKey.currentState?.pushNamed(
          AppRoutes.eventDetail,
          arguments: event.idEvent,
        );
        return;
      }

      if (rawProposalId != null && rawProposalId.isNotEmpty) {
        await ProposalRepository.instance.refreshProposalStatuses();
        if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) return;
        final proposal = await ProposalRepository.instance.getById(rawProposalId);
        if (proposal != null) {
          await markTapRead();
          if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) {
            return;
          }
          navigatorKey.currentState?.pushNamed(
            AppRoutes.proposalDetail,
            arguments: proposal,
          );
          return;
        }
      }

      final hint = (data['route'] ??
              data['target'] ??
              data['screen'] ??
              data['page'] ??
              data['type'] ??
              '')
          .toString()
          .trim()
          .toLowerCase();

      await markTapRead();
      if (epoch != AuthStorage.sessionEpoch || owner != _verifiedOwner) return;

      if (hint == AppRoutes.savedSponsors ||
          hint == 'saved_sponsors' ||
          hint == 'saved-sponsors' ||
          hint == 'sponsor' ||
          hint == 'sponsors') {
        navigatorKey.currentState?.pushNamed(AppRoutes.savedSponsors);
        return;
      }
      if (hint == '/proposals' ||
          hint == 'proposals' ||
          hint == 'proposal' ||
          hint == 'proposal_list' ||
          hint == 'submitted' ||
          hint == 'accepted' ||
          hint == 'rejected' ||
          hint == 'cancelled') {
        openMainTab(2);
        return;
      }
      if (hint == AppRoutes.eventList ||
          hint == 'events' ||
          hint == 'event' ||
          hint == 'event_list' ||
          hint == 'event_status' ||
          hint == 'deadline_event' ||
          hint == 'reminder') {
        openMainTab(1);
        return;
      }
      if (hint == '/profile' || hint == 'profile' || hint == 'profil') {
        openMainTab(4);
        return;
      }
      if (hint == AppRoutes.main || hint == 'home' || hint == 'beranda') {
        openMainTab(0);
        return;
      }
      openMainTab(3);
    } on ApiFailure catch (error) {
      navigationNotice.value =
          error.statusCode == 404 || error.statusCode == 403
          ? 'Event sudah tidak tersedia untuk akun aktif.'
          : 'Belum dapat membuka notifikasi. Periksa koneksi lalu coba lagi.';
    } catch (_) {
      navigationNotice.value = 'Notifikasi sudah tidak tersedia.';
    }
  }

  /// Membaca status izin aplikasi dan status channel heads-up dari Android OS.
  Future<NotificationDeviceStatus> refreshPermissionAndChannelStatus() async {
    if (!isSupportedPlatform) {
      const unsupported = NotificationDeviceStatus(
        appEnabled: true,
        channelExists: true,
        channelBlocked: false,
        channelImportance: 4,
        canHeadsUp: true,
      );
      deviceStatus.value = unsupported;
      return unsupported;
    }

    try {
      final raw = await _settingsChannel.invokeMapMethod<String, dynamic>(
        'getNotificationStatus',
        {'channelId': androidChannelId},
      );
      if (raw != null) {
        final status = NotificationDeviceStatus(
          appEnabled: raw['appEnabled'] == true,
          channelExists: raw['channelExists'] == true,
          channelBlocked: raw['channelBlocked'] == true,
          channelImportance: (raw['channelImportance'] as num?)?.toInt() ?? 4,
          canHeadsUp: raw['canHeadsUp'] == true,
        );
        deviceStatus.value = status;
        authorizationStatus.value = status.appEnabled
            ? AuthorizationStatus.authorized
            : AuthorizationStatus.denied;
        return status;
      }
    } catch (_) {
      // Fallback ke flutter_local_notifications jika channel native belum tersedia (mis. VM test).
    }

    final enabled = _localNotificationsReady
        ? (await _localNotifications
                  .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin
                  >()
                  ?.areNotificationsEnabled() ??
              false)
        : false;
    final fallback = NotificationDeviceStatus(
      appEnabled: enabled,
      channelExists: true,
      channelBlocked: !enabled,
      channelImportance: enabled ? 4 : 0,
      canHeadsUp: enabled,
    );
    deviceStatus.value = fallback;
    authorizationStatus.value = enabled
        ? AuthorizationStatus.authorized
        : AuthorizationStatus.denied;
    return fallback;
  }

  @override
  Future<bool> notificationsEnabled() async {
    if (!isSupportedPlatform || !_localNotificationsReady) return false;
    final status = await refreshPermissionAndChannelStatus();
    return status.appEnabled && !status.channelBlocked;
  }

  /// Meminta izin notifikasi secara kontekstual SATU kali pasca-login bila belum aktif.
  Future<void> requestContextualPermissionIfNeeded() async {
    if (!isSupportedPlatform || _promptedInCurrentRun) return;
    _promptedInCurrentRun = true;
    final current = await refreshPermissionAndChannelStatus();
    if (current.appEnabled) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_promptedOnceKey) == true) return;
      await prefs.setBool(_promptedOnceKey, true);
    } catch (_) {}
    await requestDevicePermission();
  }

  Future<void> requestDevicePermission() async {
    if (!isSupportedPlatform) return;
    if (!_localNotificationsReady) await _initLocalNotifications();
    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_promptedOnceKey, true);
    } catch (_) {}
    await refreshPermissionAndChannelStatus();
    await reconcileCachedSchedules();
  }

  /// Alur cerdas tombol "Aktifkan Notifikasi":
  /// 1) Jika belum diizinkan & belum pernah ditolak permanen -> minta dialog runtime Android.
  /// 2) Jika tetap ditolak (ditolak permanen) -> buka Setelan Notifikasi Aplikasi Android.
  /// 3) Jika izin aplikasi aktif tetapi channel dimatikan/dibatasi -> buka Setelan Channel Android.
  Future<void> requestOrOpenNotificationSettings() async {
    if (!isSupportedPlatform) return;
    if (!_localNotificationsReady) await _initLocalNotifications();

    final before = await refreshPermissionAndChannelStatus();
    if (!before.appEnabled) {
      var promptedBefore = false;
      try {
        final prefs = await SharedPreferences.getInstance();
        promptedBefore = prefs.getBool(_promptedOnceKey) == true;
      } catch (_) {}

      if (!promptedBefore) {
        await requestDevicePermission();
        final after = await refreshPermissionAndChannelStatus();
        if (after.appEnabled && !after.isChannelRestricted) return;
      } else {
        // Coba prompt sekali lagi (Android 13 mengizinkan 2x sebelum permanently denied);
        // bila tetap false tanpa dialog, langsung arahkan ke Setelan Android.
        final sw = Stopwatch()..start();
        await requestDevicePermission();
        sw.stop();
        final after = await refreshPermissionAndChannelStatus();
        if (after.appEnabled && !after.isChannelRestricted) return;
        if (sw.elapsedMilliseconds < 400 || !after.appEnabled) {
          await openNotificationSettings();
        }
        return;
      }
      if (!(await refreshPermissionAndChannelStatus()).appEnabled) {
        await openNotificationSettings();
      }
      return;
    }

    if (before.isChannelRestricted) {
      await openChannelSettings();
      return;
    }

    await reconcileCachedSchedules();
  }

  Future<bool> openNotificationSettings() async {
    if (!isSupportedPlatform) return false;
    try {
      return await _settingsChannel.invokeMethod<bool>(
            'openNotificationSettings',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openChannelSettings() async {
    if (!isSupportedPlatform) return false;
    try {
      return await _settingsChannel.invokeMethod<bool>(
            'openChannelSettings',
            {'channelId': androidChannelId},
          ) ??
          false;
    } catch (_) {
      return openNotificationSettings();
    }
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
        if (item.id != null) item.id!,
    };
  }

  @override
  Future<void> scheduleEvent(
    int id,
    DateTime due,
    Map<String, dynamic> payload, {
    String? title,
    String? body,
    String? debugLabel,
  }) async {
    final resolvedTitle = kDebugMode && debugLabel != null
        ? debugLabel
        : (title != null && title.trim().isNotEmpty
              ? title.trim()
              : 'Pengingat Event H-7');
    final resolvedBody = (body != null && body.trim().isNotEmpty)
        ? body.trim()
        : 'Buka aplikasi untuk memeriksa jadwal event Anda.';

    await _localNotifications.zonedSchedule(
      id,
      resolvedTitle,
      resolvedBody,
      tz.TZDateTime.from(due, tz.getLocation('Asia/Jakarta')),
      NotificationDetails(
        android: AndroidNotificationDetails(
          androidChannelId,
          androidChannelName,
          channelDescription: androidChannelDescription,
          importance: Importance.max,
          priority: Priority.max,
          icon: androidSmallIcon,
          ticker: resolvedTitle,
          category: AndroidNotificationCategory.reminder,
          visibility: NotificationVisibility.public,
          autoCancel: true,
          showWhen: true,
          onlyAlertOnce: true,
          playSound: true,
          enableVibration: true,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: jsonEncode(payload),
    );
  }

  @override
  Future<bool> presentEvent(
    int id,
    Map<String, dynamic> payload, {
    String? title,
    String? body,
  }) async {
    if (!await notificationsEnabled()) return false;
    final resolvedTitle = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : 'Pembaruan event SPONTAN';
    final resolvedBody = (body != null && body.trim().isNotEmpty)
        ? body.trim()
        : 'Buka aplikasi untuk melihat pengingat atau perubahan status event.';

    await _localNotifications.show(
      id,
      resolvedTitle,
      resolvedBody,
      NotificationDetails(
        android: AndroidNotificationDetails(
          androidChannelId,
          androidChannelName,
          channelDescription: androidChannelDescription,
          importance: Importance.max,
          priority: Priority.max,
          icon: androidSmallIcon,
          ticker: resolvedTitle,
          category: AndroidNotificationCategory.status,
          visibility: NotificationVisibility.public,
          autoCancel: true,
          showWhen: true,
          onlyAlertOnce: true,
          playSound: true,
          enableVibration: true,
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
    deviceStatus.dispose();
    lastError.dispose();
  }
}
