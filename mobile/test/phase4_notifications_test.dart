import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:spontan/core/services/auth_storage.dart';
import 'package:spontan/core/services/api_service.dart';
import 'package:spontan/core/services/event_store.dart';
import 'package:spontan/core/services/local_database.dart';
import 'package:spontan/core/services/session_data.dart';
import 'package:spontan/models/event_model.dart';
import 'package:spontan/models/notification_payload.dart';
import 'package:spontan/models/user_model.dart';
import 'package:spontan/repositories/notification_repository.dart';
import 'package:spontan/routes/app_routes.dart';
import 'package:spontan/routes/route_generator.dart';
import 'package:spontan/screens/event_detail_screen.dart';
import 'package:spontan/screens/notification_screen.dart';
import 'package:spontan/services/event_notification_coordinator.dart';
import 'package:spontan/services/notification_service.dart';

EventModel fixture({
  int owner = 1,
  int id = 7,
  String start = '2026-12-20',
  String status = 'draft',
  int schedule = 1,
  int version = 0,
}) => EventModel.fromJson({
  'id_event': id,
  'id_pembuat': owner,
  'judul': 'Seminar Teknologi Kampus',
  'deskripsi': 'Seminar teknologi untuk mahasiswa dan masyarakat.',
  'tanggal_mulai': start,
  'tanggal_selesai': start,
  'status': status,
  'kategori': 'Seminar',
  'target_audiences': ['Mahasiswa'],
  'lokasi': 'Kampus',
  'estimasi_peserta': 100,
  'schedule_version': schedule,
  'status_version': version,
  'status_changed_at': version > 0 ? '2026-12-09T03:00:00Z' : null,
});

class FakeDevice implements EventNotificationDevice {
  bool enabled = true;
  final pending = <int, Map<String, dynamic>>{};
  final scheduledTimes = <DateTime>[];
  final shown = <int>[];
  final cancelled = <int>[];
  final displayed = <int>{};
  String? lastScheduledTitle;
  String? lastScheduledBody;
  String? lastPresentedTitle;
  String? lastPresentedBody;
  Completer<void>? schedulingGate;
  bool throwAfterPresentation = false;
  @override
  Future<bool> notificationsEnabled() async => enabled;
  @override
  Future<Map<int, Map<String, dynamic>>> pendingEventNotifications() async =>
      Map.of(pending);
  @override
  Future<Set<int>> displayedNotificationIds() async => Set.of(displayed);
  @override
  Future<void> scheduleEvent(
    int id,
    DateTime due,
    Map<String, dynamic> payload, {
    String? title,
    String? body,
  }) async {
    await schedulingGate?.future;
    pending[id] = Map.of(payload);
    scheduledTimes.add(due);
    lastScheduledTitle = title;
    lastScheduledBody = body;
  }

  @override
  Future<bool> presentEvent(
    int id,
    Map<String, dynamic> payload, {
    String? title,
    String? body,
  }) async {
    if (!enabled) return false;
    shown.add(id);
    displayed.add(id);
    lastPresentedTitle = title;
    lastPresentedBody = body;
    if (throwAfterPresentation) throw StateError('Acknowledgement lost');
    return true;
  }

  @override
  Future<void> cancelEvent(int id) async {
    pending.remove(id);
    displayed.remove(id);
    cancelled.add(id);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final repo = NotificationRepository.instance;
  late SharedPreferences prefs;
  late FakeDevice device;
  late DateTime now;
  String? owner;
  late EventNotificationCoordinator coordinator;

  EventNotificationCoordinator engine() => EventNotificationCoordinator(
    device: device,
    repository: repo,
    clock: () => now,
    isCurrentOwner: (value) => owner == value,
  );

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.spontan.spontan/secure_auth_storage'),
          (_) async => throw MissingPluginException(),
        );
    SharedPreferences.setMockInitialValues({});
    await SessionData.signOut();
    prefs = await SharedPreferences.getInstance();
    await AuthStorage.saveToken('phase4-account-a');
    await AuthStorage.saveUser(
      UserModel.fromJson({
        'id_user': 1,
        'nama': 'Akun A',
        'email': 'a@test.invalid',
      }),
    );
    await repo.initLocalStorage(prefs: prefs);
    await repo.saveOwnerId('1');
    owner = '1';
    device = FakeDevice();
    now = DateTime.parse('2026-12-09T03:00:00Z');
    coordinator = engine();
  });

  test('T4.1 Jakarta H-7 09:00, including calendar year/leap boundaries', () {
    expect(
      EventReminderPlan.forEvent(fixture())!.dueAt,
      DateTime.parse('2026-12-13T02:00:00Z'),
    );
    expect(
      EventReminderPlan.forEvent(fixture(start: '2027-01-03'))!.dueAt,
      DateTime.parse('2026-12-27T02:00:00Z'),
    );
    expect(
      EventReminderPlan.forEvent(fixture(start: '2028-03-02'))!.dueAt,
      DateTime.parse('2028-02-24T02:00:00Z'),
    );
    expect(EventReminderPlan.forEvent(fixture(start: '2026-02-30')), isNull);
    expect(EventReminderPlan.forEvent(fixture(status: 'selesai')), isNull);
  });

  test(
    'T4.3 refresh/retry/process restart keeps one stable OS schedule',
    () async {
      await coordinator.sync('1', [fixture()]);
      final id = device.pending.keys.single;
      await coordinator.sync('1', [fixture()]);
      await engine().sync('1', [fixture()]);
      expect(device.pending.keys, [id]);
      expect(device.scheduledTimes, hasLength(1));
      expect(repo.notifications.value, isEmpty);
      expect(device.pending[id]!['ownerId'], '1');
      expect(device.pending[id]!.keys, isNot(contains('title')));
    },
  );

  test(
    'T4.4 editing dates replaces old schedule with same owner/event OS ID',
    () async {
      await coordinator.sync('1', [fixture()]);
      final id = device.pending.keys.single;
      await coordinator.sync('1', [fixture(start: '2026-12-25', schedule: 2)]);
      expect(device.pending.keys, [id]);
      expect(device.cancelled, contains(id));
      expect(
        device.scheduledTimes.last,
        DateTime.parse('2026-12-18T02:00:00Z'),
      );
    },
  );

  test('T4.3 app reopen re-registers stable alarm despite stale plugin pending JSON', () async {
    await coordinator.sync('1', [fixture()]);
    final id = device.pending.keys.single;
    final restarted = engine();
    await restarted.resume('1');
    expect(device.pending.keys, [id]);
    expect(device.scheduledTimes, hasLength(2));
    await restarted.resume('1');
    expect(device.scheduledTimes, hasLength(2));
  });

  test(
    'T4.3 catch-up once per version before start, then stop at Jakarta start',
    () async {
      now = DateTime.parse('2026-12-18T03:00:00Z');
      await coordinator.sync('1', [fixture()]);
      await engine().sync('1', [fixture()]);
      expect(repo.notifications.value, hasLength(1));
      expect(device.shown, hasLength(1));
      await coordinator.sync('1', [fixture(start: '2026-12-21', schedule: 2)]);
      expect(repo.notifications.value, hasLength(2));
      now = DateTime.parse('2026-12-20T17:00:00Z');
      await coordinator.sync('1', [fixture(start: '2026-12-21', schedule: 2)]);
      expect(device.pending, isEmpty);
      expect(device.shown, hasLength(2));
    },
  );

  test('T4.3 scheduled delivery reconciliation adds history without a second popup', () async {
    await coordinator.sync('1', [fixture()]);
    final id = device.pending.keys.single;
    device.pending.clear();
    device.displayed.add(id);
    now = DateTime.parse('2026-12-13T02:02:00Z');
    await engine().sync('1', [fixture()]);
    await engine().sync('1', [fixture()]);
    expect(repo.notifications.value, hasLength(1));
    expect(device.shown, isEmpty);
    expect(repo.notifications.value.single['presented'], true);
  });

  test(
    'T4.3 denied permission retains history and catch-up on grant',
    () async {
      device.enabled = false;
      now = DateTime.parse('2026-12-18T03:00:00Z');
      await coordinator.sync('1', [fixture()]);
      expect(repo.notifications.value, hasLength(1));
      expect(device.shown, isEmpty);
      device.enabled = true;
      await coordinator.resume('1');
      expect(device.shown, hasLength(1));
      expect(repo.notifications.value, hasLength(1));
    },
  );

  test('T4.3 clock moving backwards cannot schedule an already-presented version again', () async {
    now = DateTime.parse('2026-12-18T03:00:00Z');
    await coordinator.sync('1', [fixture()]);
    now = DateTime.parse('2026-12-09T03:00:00Z');
    await engine().sync('1', [fixture()]);
    expect(device.pending, isEmpty);
    now = DateTime.parse('2026-12-18T03:00:00Z');
    await engine().sync('1', [fixture()]);
    expect(device.shown, hasLength(1));
  });

  test('T4.5 uncertain OS post acknowledgement does not start a second presentation', () async {
    device.throwAfterPresentation = true;
    await expectLater(
      coordinator.sync('1', [fixture(status: 'aktif', version: 1)]),
      throwsStateError,
    );
    expect(repo.notifications.value.single['presentation_state'], 'claimed');
    device.throwAfterPresentation = false;
    await engine().sync('1', [fixture(status: 'aktif', version: 1)]);
    expect(device.shown, hasLength(1));
  });

  test(
    'T4.4 delete, missing server ID and finished event cancel reminders',
    () async {
      await coordinator.sync('1', [fixture(), fixture(id: 8)]);
      await coordinator.remove('1', '7');
      expect(device.pending, hasLength(1));
      await coordinator.sync('1', []);
      expect(device.pending, isEmpty);
      await coordinator.sync('1', [fixture(id: 9)]);
      await coordinator.sync('1', [
        fixture(id: 9, status: 'selesai', version: 2),
      ]);
      expect(device.pending, isEmpty);
    },
  );

  test(
    'T4.4 logout while platform scheduling is in-flight cancels late schedule',
    () async {
      device.schedulingGate = Completer<void>();
      final syncing = coordinator.sync('1', [fixture()]);
      await Future<void>.delayed(Duration.zero);
      owner = null;
      final clearing = coordinator.clearSession();
      device.schedulingGate!.complete();
      await syncing;
      await clearing;
      expect(device.pending, isEmpty);
      expect(prefs.getString(EventNotificationCoordinator.storageKey), isNull);
    },
  );

  test(
    'T4.5 status version emits once across REST retries and cold start',
    () async {
      await coordinator.sync('1', [fixture()]);
      await coordinator.sync('1', [fixture(status: 'aktif', version: 1)]);
      await engine().sync('1', [fixture(status: 'aktif', version: 1)]);
      expect(
        repo.notifications.value.where((e) => e['type'] == 'event_status'),
        hasLength(1),
      );
      expect(device.shown, hasLength(1));
      await coordinator.sync('1', [fixture(status: 'selesai', version: 2)]);
      expect(
        repo.notifications.value.where((e) => e['type'] == 'event_status'),
        hasLength(2),
      );
      expect(device.pending, isEmpty);
    },
  );

  test('T4.5 metadata-only snapshots and initial legacy status create no false transition', () async {
    await coordinator.sync('1', [fixture(status: 'aktif')]);
    await coordinator.sync('1', [fixture(status: 'aktif')]);
    expect(repo.notifications.value, isEmpty);
    expect(device.shown, isEmpty);
  });

  test('T4.5 rejected PUT/DELETE do not create status history or remove schedule state', () async {
    final service = NotificationService.instance;
    service.bindVerifiedSession('1');
    await service.onEventsConfirmed([fixture()]);
    final before = prefs.getString(EventNotificationCoordinator.storageKey);
    final client = MockClient(
      (request) async => http.Response(
        '{"success":false,"message":"Denied"}',
        request.method == 'DELETE' ? 403 : 500,
      ),
    );
    await http.runWithClient(() async {
      await expectLater(
        ApiService.updateEvent(idEvent: 7, status: 'aktif'),
        throwsA(isA<ApiFailure>()),
      );
      await expectLater(ApiService.deleteEvent(7), throwsA(isA<ApiFailure>()));
    }, () => client);
    expect(prefs.getString(EventNotificationCoordinator.storageKey), before);
    expect(repo.notifications.value, isEmpty);
  });

  test('T4.5 cold-start status receipt is idempotent even without a previous local snapshot', () async {
    await coordinator.sync('1', [fixture(status: 'aktif', version: 1)]);
    await engine().sync('1', [fixture(status: 'aktif', version: 1)]);
    expect(repo.notifications.value, hasLength(1));
    expect(device.shown, hasLength(1));
  });

  test('T4.2 read/dedup survive restart and two delivery sources', () async {
    now = DateTime.parse('2026-12-18T03:00:00Z');
    await coordinator.sync('1', [fixture()]);
    final item = repo.notifications.value.single;
    await repo.markRead(item['id']);
    repo.addNotification(
      title: 'Duplicate source',
      message: 'ignored',
      type: 'deadline_event',
      businessKey: item['business_key'],
    );
    await repo.flush();
    repo.resetSession(clearStorage: false);
    await repo.initLocalStorage(prefs: prefs);
    expect(repo.notifications.value, hasLength(1));
    expect(repo.notifications.value.single['isUnread'], false);
    await engine().sync('1', [fixture()]);
    expect(repo.notifications.value.single['isUnread'], false);
  });

  test(
    'T4.6 owner B never receives owner A titles, payloads or schedules',
    () async {
      await coordinator.sync('1', [fixture()]);
      await coordinator.clearSession();
      repo.resetSession(clearStorage: false);
      await repo.clearLocalStorage();
      await AuthStorage.saveUser(
        UserModel.fromJson({
          'id_user': 2,
          'nama': 'B',
          'email': 'b@test.invalid',
        }),
      );
      await repo.saveOwnerId('2');
      owner = '2';
      await engine().sync('2', [fixture()]);
      expect(device.pending, isEmpty);
      expect(repo.notifications.value, isEmpty);
      expect(
        NotificationPayload.parse({
          'v': 99,
          'type': 'event_detail',
          'ownerId': '1',
          'eventId': '7',
        }),
        isNull,
      );
      expect(
        NotificationPayload.parse({'type': 'event_detail', 'eventId': '7'}),
        isNull,
      );
      expect(
        NotificationPayload.parse({
          'type': 'proposal_detail',
          'proposalId': 'legacy-proposal',
        }),
        isNotNull,
      );
    },
  );

  testWidgets(
    'T4.2 notification UI supports tap/read/all-read and empty state',
    (tester) async {
      repo.addNotification(
        title: 'Legacy message',
        message: 'History retained',
        type: 'submitted',
      );
      await tester.pumpWidget(const MaterialApp(home: NotificationScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Legacy message'));
      await tester.pumpAndSettle();
      expect(repo.notifications.value.single['isUnread'], false);
      repo.addNotification(
        title: 'Another message',
        message: 'Second item',
        type: 'event_status',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tandai semua dibaca'));
      await tester.pumpAndSettle();
      expect(
        repo.notifications.value.every((e) => e['isUnread'] == false),
        true,
      );
    },
  );

  testWidgets(
    'T4.6 verified event tap opens RouteGenerator event ID and rejects foreign/stale response',
    (tester) async {
      final routes = <RouteSettings>[];
      final service = NotificationService.instance;
      service.bindVerifiedSession('1');
      final pending = Completer<http.Response>();
      var delayed = false;
      final client = MockClient(
        (_) async => delayed
            ? pending.future
            : http.Response(
                jsonEncode({'success': true, 'data': fixture().toJson()}),
                200,
              ),
      );
      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: service.navigatorKey,
            home: const Scaffold(body: Text('home')),
            onGenerateRoute: (settings) {
              routes.add(settings);
              return MaterialPageRoute(
                builder: (_) => const Scaffold(body: Text('event detail')),
              );
            },
          ),
        );
        await service.handleDataNavigation({
          'v': 2,
          'type': 'event_detail',
          'ownerId': '2',
          'eventId': '7',
        });
        expect(routes, isEmpty);
        await service.handleDataNavigation({
          'v': 2,
          'type': 'event_detail',
          'ownerId': '1',
          'eventId': '7',
        });
        await tester.pumpAndSettle();
        expect(routes.single.name, AppRoutes.eventDetail);
        expect(routes.single.arguments, 7);
        delayed = true;
        final opening = service.handleDataNavigation({
          'type': 'event_detail',
          'ownerId': '1',
          'eventId': '7',
        });
        await tester.pump();
        await AuthStorage.saveToken('account-b');
        service.bindVerifiedSession('2');
        pending.complete(
          http.Response(
            jsonEncode({'success': true, 'data': fixture().toJson()}),
            200,
          ),
        );
        await opening;
        await tester.pumpAndSettle();
        expect(routes, hasLength(1));
      }, () => client);
    },
  );

  test(
    'T-NEW-07a NotificationRepository.initLocalStorage membuka SQLite sebelum membaca owner',
    () async {
      final fakeDb = _FakeReadOnlyNotificationDb(
        ownerUserId: '1',
        notificationRows: [
          {
            'id': 1,
            'title': 'Pengingat event',
            'message': 'Event akan dimulai pada 2026-12-20.',
            'time_label': 'Baru saja',
            'type': 'deadline_event',
            'is_unread': 1,
            'event_id': '7',
            'event_unavailable': 0,
            'metadata_json': jsonEncode({
              'id': 'deadline_event:1:7:1:2026-12-20',
              'business_key': 'deadline_event:1:7:1:2026-12-20',
              'owner_user_id': '1',
            }),
          },
        ],
      );

      LocalDatabase.instance.attachDatabaseForTesting(null);
      addTearDown(() => LocalDatabase.instance.attachDatabaseForTesting(null));

      final callOrder = <String>[];
      await NotificationRepository.instance.initLocalStorage(
        ensureSqliteInitialized: () async {
          callOrder.add('ensureInitialized');
          LocalDatabase.instance.attachDatabaseForTesting(fakeDb);
          return true;
        },
      );

      expect(callOrder, equals(['ensureInitialized']));
      expect(fakeDb.queriedSessionMeta, isTrue);
      expect(NotificationRepository.instance.ownerId, equals('1'));
      expect(NotificationRepository.instance.notifications.value, hasLength(1));
      expect(
        NotificationRepository.instance.notifications.value.single['title'],
        equals('Pengingat event'),
      );
    },
  );

  testWidgets(
    'T-NEW-07b RouteGenerator AppRoutes.eventDetail meneruskan EventStore aktif dan dibersihkan saat signOut',
    (tester) async {
      final event = fixture(id: 7);
      final store = EventStore(
        fetchEvents: () async => [event],
        reconcileEvents: (_) async {},
      );
      addTearDown(() {
        EventStore.unbindActiveInstance(store);
        store.dispose();
      });
      EventStore.bindActiveInstance(store);
      await store.refresh();

      final route =
          RouteGenerator.onGenerateRoute(
                const RouteSettings(name: AppRoutes.eventDetail, arguments: 7),
              )
              as MaterialPageRoute<dynamic>;

      final client = MockClient((request) async {
        if (request.url.path.endsWith('/events/7') &&
            request.method == 'GET') {
          return http.Response(
            jsonEncode({'success': true, 'data': event.toJson()}),
            200,
          );
        }
        return http.Response(jsonEncode({'success': true, 'data': []}), 200);
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(builder: (context) => route.builder(context)),
          ),
        );
        await tester.pumpAndSettle();

        final detail = tester.widget<EventDetailScreen>(
          find.byType(EventDetailScreen),
        );
        expect(identical(detail.events, store), isTrue);

        // Mutasi melalui store yang sama langsung memperbarui item aktif
        await store.saved(fixture(id: 7, status: 'aktif', version: 1));
        expect(store.items.single.status, equals('aktif'));

        await SessionData.signOut();
        expect(EventStore.activeInstance, isNull);
      }, () => client);
    },
  );

  testWidgets(
    'T-NEW-07c NotificationScreen menampilkan penanda Event tidak tersedia untuk item event_unavailable',
    (tester) async {
      final repo = NotificationRepository.instance;
      repo.bindOwner('1');
      repo.addNotification(
        title: 'Event Dihapus',
        message: 'Pengingat event lama.',
        type: 'deadline_event',
        eventId: '7',
        businessKey: 'deadline_event:1:7:1:2026-12-20',
      );
      repo.addNotification(
        title: 'Event Aktif',
        message: 'Pengingat event masih aktif.',
        type: 'deadline_event',
        eventId: '8',
        businessKey: 'deadline_event:1:8:1:2026-12-25',
      );
      await repo.markEventUnavailable('7');

      await tester.pumpWidget(const MaterialApp(home: NotificationScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Event tidak tersedia'), findsOneWidget);
      expect(
        find.byKey(
          const ValueKey('notification-unavailable-deadline_event:1:7:1:2026-12-20'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey('notification-unavailable-deadline_event:1:8:1:2026-12-25'),
        ),
        findsNothing,
      );
    },
  );

  test(
    'T-NOTIF-FL-01 koordinator mengirim judul & isi event relevan ke scheduleEvent dan presentEvent',
    () async {
      await coordinator.sync('1', [fixture(status: 'draft', version: 0)]);
      expect(device.lastScheduledTitle, equals('Pengingat Event H-7'));
      expect(device.lastScheduledBody, contains('Seminar Teknologi Kampus'));
      expect(device.lastScheduledBody, contains('2026-12-20'));

      await coordinator.sync('1', [fixture(status: 'aktif', version: 1)]);
      expect(device.lastPresentedTitle, equals('Status event diperbarui'));
      expect(device.lastPresentedBody, contains('Seminar Teknologi Kampus'));
      expect(device.lastPresentedBody, contains('Aktif'));
    },
  );

  test(
    'T-NOTIF-FL-02 NotificationRepository.unreadCount selalu sinkron dan mengurutkan occurred_at terbaru dulu',
    () async {
      expect(repo.unreadCount.value, equals(0));
      repo.addNotification(
        title: 'Lama',
        message: 'Item pertama',
        type: 'event_status',
        businessKey: 'k-old',
        occurredAt: DateTime.parse('2026-12-08T01:00:00Z'),
      );
      repo.addNotification(
        title: 'Baru',
        message: 'Item kedua',
        type: 'event_status',
        businessKey: 'k-new',
        occurredAt: DateTime.parse('2026-12-09T05:00:00Z'),
      );
      expect(repo.unreadCount.value, equals(2));

      await repo.markRead('k-old');
      expect(repo.unreadCount.value, equals(1));

      await repo.markAllRead();
      expect(repo.unreadCount.value, equals(0));

      await repo.initLocalStorage(prefs: prefs);
      expect(repo.notifications.value.first['id'], equals('k-new'));
      expect(repo.unreadCount.value, equals(0));
    },
  );

  testWidgets(
    'T-NOTIF-FL-03 NotificationScreen menampilkan banner ramah izin/channel dan memformat waktu dinamis dari occurred_at',
    (tester) async {
      final service = NotificationService.instance;
      addTearDown(() {
        service.deviceStatus.value = null;
        service.authorizationStatus.value = null;
      });

      final nowRef = DateTime.parse('2026-12-10T10:00:00Z');
      expect(
        NotificationScreen.formatNotificationTime({
          'occurred_at': '2026-12-10T09:55:00Z',
        }, now: nowRef),
        equals('5 menit lalu'),
      );
      expect(
        NotificationScreen.formatNotificationTime({
          'occurred_at': '2026-12-10T07:00:00Z',
        }, now: nowRef),
        equals('3 jam lalu'),
      );

      service.deviceStatus.value = const NotificationDeviceStatus(
        appEnabled: false,
        channelExists: true,
        channelBlocked: true,
        channelImportance: 0,
        canHeadsUp: false,
      );

      await tester.pumpWidget(const MaterialApp(home: NotificationScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Notifikasi perangkat belum aktif'), findsOneWidget);
      expect(find.text('Aktifkan Notifikasi'), findsOneWidget);

      service.deviceStatus.value = const NotificationDeviceStatus(
        appEnabled: true,
        channelExists: true,
        channelBlocked: false,
        channelImportance: 2,
        canHeadsUp: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('Pop-up notifikasi dibatasi perangkat'), findsOneWidget);
      expect(find.text('Buka Setelan Notifikasi'), findsOneWidget);

      service.deviceStatus.value = const NotificationDeviceStatus(
        appEnabled: true,
        channelExists: true,
        channelBlocked: false,
        channelImportance: 5,
        canHeadsUp: true,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('notification-permission-banner')),
        findsNothing,
      );
    },
  );

  test(
    'T-NOTIF-FL-04 NotificationPayload mendukung sponsor_matching dan RouteGenerator aman untuk proposalDetail non-model',
    () {
      final parsed = NotificationPayload.parse({
        'v': 2,
        'type': 'sponsor_matching',
        'ownerId': '1',
        'eventId': '7',
        'businessKey': 'matching:1:7',
      });
      expect(parsed, isNotNull);
      expect(parsed!.isSponsorMatching, isTrue);
      expect(parsed.eventId, equals('7'));

      final route = RouteGenerator.onGenerateRoute(
        const RouteSettings(
          name: AppRoutes.proposalDetail,
          arguments: 'bukan-proposal-model',
        ),
      );
      expect(route, isA<MaterialPageRoute<dynamic>>());
    },
  );

  test(
    'T-NOTIF-FL-05 ApiService.registerDeviceToken dan SessionData.signOut mencabut token perangkat dengan aman',
    () async {
      final requests = <String>[];
      final client = MockClient((req) async {
        requests.add('${req.method} ${req.url.path}');
        return http.Response(jsonEncode({'success': true}), 200);
      });

      await http.runWithClient(() async {
        const deviceToken = 'fcm-flutter-token-spontan-2411521001';
        NotificationService.instance.fcmToken.value = deviceToken;
        final ok = await ApiService.registerDeviceToken(deviceToken);
        expect(ok, isTrue);
        await SessionData.signOut();
      }, () => client);

      expect(
        requests,
        containsAll([
          'POST /api/notifications/device-token',
          'DELETE /api/notifications/device-token',
        ]),
      );
    },
  );

  testWidgets(
    'T-NOTIF-CONSOLE-01 push Firebase Console interaktif dan tombol Status Perangkat FCM selalu tersedia',
    (tester) async {
      final routes = <RouteSettings>[];
      final service = NotificationService.instance;
      addTearDown(() {
        service.bindVerifiedSession(null);
        service.consumeRequestedTab();
        service.navigationNotice.value = null;
        repo.resetSession(clearStorage: false);
      });

      await AuthStorage.saveToken('console-token');
      await AuthStorage.saveUser(
        UserModel.fromJson({
          'id_user': 1,
          'nama': 'Dhyva',
          'email': 'dhyva@student.unand.ac.id',
        }),
      );
      repo.resetSession(clearStorage: false);
      service.bindVerifiedSession('1');

      service.recordRemoteMessage(
        const RemoteMessage(
          messageId: 'console-empty-1',
          notification: RemoteNotification(
            title: 'Pengumuman Dosen',
            body: 'Silakan cek pembaruan proposal Anda.',
          ),
        ),
      );
      expect(repo.notifications.value, hasLength(1));
      expect(repo.notifications.value.first['title'], 'Pengumuman Dosen');
      expect(
        repo.notifications.value.first['payload'],
        equals({'target': 'notifications'}),
      );

      service.recordRemoteMessage(
        const RemoteMessage(
          messageId: 'console-foreign-1',
          notification: RemoteNotification(title: 'Asing', body: 'Abaikan'),
          data: {'ownerId': '2'},
        ),
      );
      expect(repo.notifications.value, hasLength(1));

      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({'success': true, 'data': fixture().toJson()}),
          200,
        ),
      );

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: service.navigatorKey,
            home: const Scaffold(body: NotificationScreen()),
            onGenerateRoute: (settings) {
              routes.add(settings);
              return MaterialPageRoute(
                builder: (_) => Scaffold(body: Text('${settings.name}')),
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('Status Perangkat FCM'), findsOneWidget);

        await service.handleDataNavigation({});
        expect(service.consumeRequestedTab(), 3);

        await service.handleDataNavigation({'target': 'proposals'});
        expect(service.consumeRequestedTab(), 2);

        await service.handleDataNavigation({'route': '/sponsors/saved'});
        await tester.pumpAndSettle();
        expect(routes.last.name, AppRoutes.savedSponsors);

        await service.handleDataNavigation({
          'type': 'event_detail',
          'eventId': '7',
        });
        await tester.pumpAndSettle();
        expect(routes.last.name, AppRoutes.eventDetail);
        expect(routes.last.arguments, 7);

        await service.handleDataNavigation({'v': 99, 'target': 'proposals'});
        expect(service.consumeRequestedTab(), isNull);
        expect(
          service.navigationNotice.value,
          'Notifikasi ini tidak tersedia untuk akun aktif.',
        );
      }, () => client);
    },
  );

  testWidgets(
    'T-NOTIF-FCM-ERROR-01 lastError pengingat tidak menutupi status atau pesan FCM di Status Perangkat FCM',
    (tester) async {
      final service = NotificationService.instance;
      addTearDown(() {
        service.lastError.value = null;
        service.fcmError.value = null;
        service.fcmToken.value = null;
      });

      service.lastError.value =
          'Pengingat belum tersinkron. Muat ulang saat aplikasi aktif.';
      service.fcmError.value = null;
      service.fcmToken.value = null;

      await tester.pumpWidget(const MaterialApp(home: NotificationScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Status Perangkat FCM'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Pengingat belum tersinkron'),
        findsNothing,
      );
      expect(find.text('Muat Ulang Token FCM'), findsOneWidget);
    },
  );
}

class _FakeReadOnlyNotificationDb implements Database {
  _FakeReadOnlyNotificationDb({
    required this.ownerUserId,
    required this.notificationRows,
  });

  final String ownerUserId;
  final List<Map<String, Object?>> notificationRows;
  bool queriedSessionMeta = false;

  @override
  bool get isOpen => true;

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    if (table == LocalDatabase.tableSessionMeta) {
      queriedSessionMeta = true;
      return [
        {'meta_value': ownerUserId},
      ];
    }
    if (table == LocalDatabase.tableNotifications) {
      return notificationRows;
    }
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
