import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../firebase_options.dart';
import '../repositories/notification_repository.dart';
import '../repositories/proposal_repository.dart';
import '../routes/app_routes.dart';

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
  } catch (e) {
    debugPrint('Gagal inisialisasi Firebase di background isolate: $e');
  }
  debugPrint('Pesan FCM background diterima: ${message.messageId}');
  debugPrint('Data pesan: ${message.data}');
}

/// Mengatur izin notifikasi, registrasi Firebase Installation ID (FID),
/// notifikasi pop-up heads-up Android, sinkronisasi ke [NotificationRepository],
/// serta navigasi FCM untuk SPONTAN.
class NotificationService {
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

  /// Saat ini konfigurasi Firebase (`firebase_options.dart`) tersedia untuk Android.
  bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get isInitialized => _initialized;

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
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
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
        debugPrint('Firebase Installation ID: $id');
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
        debugPrint('FCM Registration Token (refreshed): $token');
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
        debugPrint('FCM Registration Token: $token');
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
        body: 'Uji pop-up notifikasi SPONTAN berhasil tampil dari layar atas HP.',
      ),
      data: {
        'type': 'proposal_detail',
        'status': 'accepted',
      },
    );
    recordRemoteMessage(testMessage);
    await _showHeadsUpNotification(testMessage);
  }

  void _listenMessages() {
    _foregroundSubscription?.cancel();
    _foregroundSubscription = FirebaseMessaging.onMessage.listen((message) {
      debugPrint('Pesan FCM foreground: ${message.messageId}');
      recordRemoteMessage(message);
      unawaited(_showHeadsUpNotification(message));
    });

    _openedAppSubscription?.cancel();
    _openedAppSubscription = FirebaseMessaging.onMessageOpenedApp.listen((message) {
      recordRemoteMessage(message);
      unawaited(handleMessageTap(message));
    });
  }

  /// Memproses notifikasi yang men-trigger peluncuran aplikasi dari kondisi terminated.
  Future<void> processPendingNavigation() async {
    final pending = _pendingNavigationMessage;
    if (pending == null) return;
    _pendingNavigationMessage = null;
    recordRemoteMessage(pending);
    await handleMessageTap(pending);
  }

  /// Menyimpan pesan FCM ke [NotificationRepository] agar muncul di tab Notifikasi.
  void recordRemoteMessage(RemoteMessage message) {
    final messageId = message.messageId;
    if (messageId != null && messageId.isNotEmpty) {
      if (_recordedMessageIds.contains(messageId)) return;
      _recordedMessageIds.add(messageId);
    }

    final title = message.notification?.title ??
        message.data['title']?.toString() ??
        'Pembaruan SPONTAN';
    final body = message.notification?.body ??
        message.data['body']?.toString() ??
        'Ada pembaruan baru terkait sponsorship event Anda.';

    final rawType =
        (message.data['notifType'] ?? message.data['status'] ?? message.data['type'])
            ?.toString()
            .toLowerCase();

    final mappedType = _resolveNotificationType(rawType, title);

    NotificationRepository.instance.addNotification(
      title: title,
      message: body,
      type: mappedType,
    );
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
  }) async {
    if (!isSupportedPlatform) return;
    if (!_localNotificationsReady) {
      try {
        await _initLocalNotifications();
      } catch (_) {
        return;
      }
    }
    await _showHeadsUpNotification(
      RemoteMessage(
        notification: RemoteNotification(title: title, body: body),
        data: data,
      ),
    );
  }

  /// Menampilkan pop-up notifikasi sistem (heads-up) dari layar atas HP
  /// saat pesan FCM diterima di foreground.
  Future<void> _showHeadsUpNotification(RemoteMessage message) async {
    final title = message.notification?.title ??
        message.data['title']?.toString() ??
        'Pembaruan SPONTAN';
    final body = message.notification?.body ??
        message.data['body']?.toString() ??
        'Ada pembaruan baru terkait sponsorship event Anda.';

    final notificationId =
        message.messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch & 0x7fffffff;

    try {
      await _localNotifications.show(
        notificationId,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            androidChannelId,
            androidChannelName,
            channelDescription: androidChannelDescription,
            importance: Importance.max,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
            ticker: title,
            category: AndroidNotificationCategory.status,
            visibility: NotificationVisibility.public,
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
    final type = data['type']?.toString();
    final proposalId = data['proposalId']?.toString();

    if ((type == 'proposal_detail' ||
            type == 'proposal_status' ||
            (type == null && proposalId != null)) &&
        proposalId != null &&
        proposalId.isNotEmpty) {
      var proposal = await ProposalRepository.instance.getById(proposalId);
      if (proposal == null) {
        await ProposalRepository.instance.refreshProposalStatuses();
        proposal = await ProposalRepository.instance.getById(proposalId);
      }
      if (proposal != null) {
        navigatorKey.currentState?.pushNamed(
          AppRoutes.proposalDetail,
          arguments: proposal,
        );
        return;
      }
    }

    debugPrint('Notifikasi FCM tanpa rute proposal valid: $data');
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
