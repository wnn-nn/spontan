// Debug-only, isolated applicationId com.spontan.spontan.phase4probe.
// No Firebase project is initialized and no real server/account is contacted.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;

import 'core/services/auth_storage.dart';
import 'core/services/session_data.dart';
import 'core/services/local_database.dart';
import 'models/event_model.dart';
import 'models/user_model.dart';
import 'repositories/kebutuhan_repository.dart';
import 'repositories/proposal_repository.dart';
import 'repositories/notification_repository.dart';
import 'routes/route_generator.dart';
import 'services/event_notification_coordinator.dart';
import 'services/notification_service.dart';

late EventModel probeEvent;
late DateTime probeAnchor;
late DateTime realAnchor;
DateTime probeNow() =>
    probeAnchor.add(DateTime.now().toUtc().difference(realAnchor));

Future<void> main() async {
  if (kReleaseMode) throw StateError('Device probe is debug-only');
  await http.runWithClient(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      final appId = await const MethodChannel(
        'com.spontan.spontan/secure_auth_storage',
      ).invokeMethod<String>('applicationId');
      if (appId != 'com.spontan.spontan.phase4probe') {
        throw StateError(
          'Probe refused: build with the isolated phase4Probe applicationId.',
        );
      }
      await verifySqliteUpgrade();
      final prefs = await SharedPreferences.getInstance();
      final day = DateTime.now().toUtc().add(const Duration(days: 8));
      final json = prefs.getString('phase4_probe_event');
      probeEvent = json == null
          ? EventModel(
              idEvent: 74001,
              idPembuat: 94001,
              judul: 'Event Uji Phase Empat',
              deskripsi: 'Fixture perangkat terpisah untuk pengingat event.',
              tanggalMulai: day.toIso8601String().substring(0, 10),
              tanggalSelesai: day.toIso8601String().substring(0, 10),
              lokasi: 'Laboratorium Uji',
              kategori: 'Seminar',
              estimasiPeserta: 100,
              status: 'draft',
              targetAudiences: ['Mahasiswa'],
            )
          : EventModel.fromJson(jsonDecode(json));
      realAnchor =
          DateTime.tryParse(
            prefs.getString('phase4_probe_real_anchor') ?? '',
          ) ??
          DateTime.now().toUtc();
      probeAnchor =
          DateTime.tryParse(prefs.getString('phase4_probe_anchor') ?? '') ??
          EventReminderPlan.forEvent(probeEvent)!.dueAt
              .subtract(const Duration(seconds: 25));
      await AuthStorage.saveToken('isolated-device-probe');
      await AuthStorage.saveUser(
        UserModel.fromJson({
          'id_user': probeEvent.idPembuat,
          'nama': 'Fixture Phase 4',
          'email': 'phase4@example.invalid',
        }),
      );
      await KebutuhanRepository().initLocalStorage();
      await ProposalRepository.instance.initLocalStorage();
      await NotificationRepository.instance.initLocalStorage();
      await NotificationRepository.instance.saveOwnerId(
        '${probeEvent.idPembuat}',
      );
      await NotificationService.instance.initializeLocalDevice();
      NotificationService.instance.bindVerifiedSession(
        '${probeEvent.idPembuat}',
      );
      runApp(const MaterialAppRoot());
    },
    () => MockClient(
      (request) async => http.Response(
        jsonEncode({
          'success': true,
          'data': request.url.path.endsWith('/events/${probeEvent.idEvent}')
              ? probeEvent.toJson()
              : [],
        }),
        200,
      ),
    ),
  );
}

Future<void> verifySqliteUpgrade() async {
  final path = p.join(await getDatabasesPath(), 'phase4_upgrade_fixture.db');
  await deleteDatabase(path); // Only this isolated probe's generated fixture.
  var db = await openDatabase(
    path,
    version: 1,
    onCreate: (db, _) async {
      await db.execute(
        'CREATE TABLE notifications_local(id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, message TEXT NOT NULL, time_label TEXT NOT NULL, type TEXT NOT NULL, is_unread INTEGER NOT NULL)',
      );
      await db.insert('notifications_local', {
        'title': 'Legacy fixture',
        'message': 'Kept',
        'time_label': 'Before upgrade',
        'type': 'accepted',
        'is_unread': 1,
      });
    },
  );
  await db.close();
  db = await openDatabase(
    path,
    version: LocalDatabase.dbVersion,
    onUpgrade: LocalDatabase.upgradeSchema,
  );
  // This entrypoint is an on-device test harness in an isolated package.
  // ignore: invalid_use_of_visible_for_testing_member
  LocalDatabase.instance.attachDatabaseForTesting(db);
  final legacy = await LocalDatabase.instance.loadNotifications();
  if (legacy.single['title'] != 'Legacy fixture' ||
      legacy.single['isUnread'] != true) {
    throw StateError('Legacy history lost');
  }
  await LocalDatabase.instance.replaceNotifications([
    ...legacy,
    {
      'title': 'Typed fixture',
      'message': 'Kept',
      'time': 'Now',
      'type': 'event_status',
      'isUnread': false,
      'business_key': 'sqlite-business-key',
      'owner_user_id': '94001',
      'payload': {
        'type': 'event_detail',
        'eventId': '74001',
        'ownerId': '94001',
      },
    },
  ]);
  final after = await LocalDatabase.instance.loadNotifications();
  if (after.length != 2 ||
      after.last['business_key'] != 'sqlite-business-key' ||
      after.last['isUnread'] != false) {
    throw StateError('Typed history metadata lost');
  }
  // ignore: invalid_use_of_visible_for_testing_member
  LocalDatabase.instance.attachDatabaseForTesting(null);
  await db.close();
  await deleteDatabase(path);
  debugPrint(
    'PHASE4_PROBE sqlite_upgrade_v1_v3=passed metadata_read_state=passed',
  );
}

class ProbeDevice implements EventNotificationDevice {
  final service = NotificationService.instance;
  @override
  Future<bool> notificationsEnabled() => service.notificationsEnabled();
  @override
  Future<Map<int, Map<String, dynamic>>> pendingEventNotifications() =>
      service.pendingEventNotifications();
  @override
  Future<Set<int>> displayedNotificationIds() =>
      service.displayedNotificationIds();
  @override
  Future<void> scheduleEvent(
    int id,
    DateTime due,
    Map<String, dynamic> payload, {
    String? title,
    String? body,
  }) => service.scheduleEvent(
    id,
    DateTime.now().toUtc().add(due.difference(probeNow())),
    payload,
    title: title,
    body: body,
    debugLabel: 'Uji Phase 4 SPONTAN',
  );
  @override
  Future<bool> presentEvent(
    int id,
    Map<String, dynamic> payload, {
    String? title,
    String? body,
  }) => service.presentEvent(id, payload, title: title, body: body);
  @override
  Future<void> cancelEvent(int id) => service.cancelEvent(id);
}

class MaterialAppRoot extends StatelessWidget {
  const MaterialAppRoot({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: NotificationService.instance.navigatorKey,
    onGenerateRoute: RouteGenerator.onGenerateRoute,
    home: const ProbeScreen(),
  );
}

class ProbeScreen extends StatefulWidget {
  const ProbeScreen({super.key});
  @override
  State<ProbeScreen> createState() => _ProbeScreenState();
}

class _ProbeScreenState extends State<ProbeScreen> with WidgetsBindingObserver {
  late final coordinator = EventNotificationCoordinator(
    device: ProbeDevice(),
    clock: probeNow,
    isCurrentOwner: (owner) =>
        NotificationRepository.instance.ownerId == owner &&
        AuthStorage.cachedToken != null,
  );
  String report = 'Ready';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NotificationService.instance.configureDebugCoordinator(coordinator);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await coordinator.resume('${probeEvent.idPembuat}');
      await NotificationService.instance.processPendingNavigation();
      await inspect('startup');
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(
        coordinator
            .resume('${probeEvent.idPembuat}')
            .then((_) => inspect('resume')),
      );
    }
  }

  Future<void> inspect(String action) async {
    final device = ProbeDevice();
    final info = {
      'action': action,
      'pending': (await device.pendingEventNotifications()).keys.toList(),
      'displayed': (await device.displayedNotificationIds()).toList(),
      'history': NotificationRepository.instance.notifications.value.length,
      'unread': NotificationRepository.instance.notifications.value
          .where((e) => e['isUnread'] == true)
          .length,
      'enabled': await device.notificationsEnabled(),
      'owner': NotificationRepository.instance.ownerId,
    };
    debugPrint('PHASE4_PROBE ${jsonEncode(info)}');
    if (mounted) {
      setState(() => report = const JsonEncoder.withIndent('  ').convert(info));
    }
  }

  Future<void> schedule({bool edit = false, int delay = 25}) async {
    final model = probeEvent.toJson();
    if (edit) {
      model['tanggal_mulai'] = DateTime.parse(probeEvent.tanggalMulai)
          .add(const Duration(days: 1))
          .toIso8601String()
          .substring(0, 10);
      model['tanggal_selesai'] = model['tanggal_mulai'];
      model['schedule_version'] = probeEvent.scheduleVersion + 1;
    }
    model['status'] = 'draft';
    probeEvent = EventModel.fromJson(model);
    realAnchor = DateTime.now().toUtc();
    probeAnchor = EventReminderPlan.forEvent(probeEvent)!.dueAt
        .subtract(Duration(seconds: delay));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'phase4_probe_event',
      jsonEncode(probeEvent.toJson()),
    );
    await prefs.setString(
      'phase4_probe_real_anchor',
      realAnchor.toIso8601String(),
    );
    await prefs.setString('phase4_probe_anchor', probeAnchor.toIso8601String());
    await coordinator.sync('${probeEvent.idPembuat}', [probeEvent]);
    await inspect(edit ? 'edited' : 'scheduled');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Phase 4 Device Probe')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(report, key: const ValueKey('report')),
        FilledButton(
          onPressed: () async {
            NotificationService.instance.bindVerifiedSession(null);
            await NotificationService.instance.requestDevicePermission();
            NotificationService.instance.bindVerifiedSession(
              '${probeEvent.idPembuat}',
            );
            await inspect('permission');
          },
          child: const Text('Request permission'),
        ),
        FilledButton(
          onPressed: schedule,
          child: const Text('Schedule 25 seconds'),
        ),
        FilledButton(
          onPressed: () => schedule(edit: true, delay: 90),
          child: const Text('Edit schedule 90 seconds'),
        ),
        FilledButton(
          onPressed: () => schedule(edit: true, delay: 180),
          child: const Text('Reboot schedule 180 seconds'),
        ),
        FilledButton(
          onPressed: () async {
            await coordinator.sync('${probeEvent.idPembuat}', [probeEvent]);
            await inspect('reconciled');
          },
          child: const Text('Reconcile history'),
        ),
        FilledButton(
          onPressed: () async {
            await NotificationRepository.instance.markAllRead();
            await inspect('read');
          },
          child: const Text('Mark all read'),
        ),
        FilledButton(
          onPressed: () async {
            await coordinator.remove(
              '${probeEvent.idPembuat}',
              '${probeEvent.idEvent}',
            );
            await inspect('deleted');
          },
          child: const Text('Delete event'),
        ),
        FilledButton(
          onPressed: () async {
            await coordinator.clearSession();
            await SessionData.signOut();
            await inspect('logout');
          },
          child: const Text('Logout and cancel'),
        ),
        FilledButton(
          onPressed: () => inspect('inspect'),
          child: const Text('Inspect device'),
        ),
      ],
    ),
  );
}
