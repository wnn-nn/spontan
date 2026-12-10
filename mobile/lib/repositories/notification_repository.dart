import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/services/local_database.dart';
import '../core/services/auth_storage.dart';
import '../core/utils/notification_identity.dart';
import '../models/app_constants.dart';
import '../models/proposal_model.dart';
import '../services/notification_service.dart';

/// Penyimpanan notifikasi in-memory + cache lokal persisten untuk modul lintas fitur (FR-M2 & PRD §2.9).
class NotificationRepository {
  static const String _storageKey = 'spontan_local_notifications_v1';
  static const String _ownerKey = 'spontan_local_owner_user_id_v1';
  static final NotificationRepository _instance =
      NotificationRepository._internal();
  static NotificationRepository get instance => _instance;

  factory NotificationRepository() => _instance;

  NotificationRepository._internal();

  SharedPreferences? _prefs;
  String _owner = 'demo';
  int _revision = 0;
  int _sequence = 0;
  Future<void>? _persistence;
  final ValueNotifier<String?> persistenceError = ValueNotifier(null);
  String get ownerId => _owner;

  void bindOwner(String? owner) {
    _owner = owner ?? 'demo';
    notifications.value = List.unmodifiable(
      notifications.value.where((item) => item['owner_user_id'] == _owner),
    );
  }

  bool containsKey(String key) => notifications.value.any(
    (item) => item['business_key'] == key && item['owner_user_id'] == _owner,
  );
  bool get hasLocalStorage => LocalDatabase.instance.isReady || _prefs != null;

  Future<String?> getStoredOwnerIdAsync() async {
    if (LocalDatabase.instance.isReady) {
      final owner = await LocalDatabase.instance.getOwnerUserId();
      if (owner != null && owner.isNotEmpty) return owner;
    }
    return _prefs?.getString(_ownerKey);
  }

  Future<void> saveOwnerId(String userId) async {
    try {
      if (LocalDatabase.instance.isReady) {
        await LocalDatabase.instance.saveOwnerUserId(userId);
      }
      await _prefs?.setString(_ownerKey, userId);
      bindOwner(userId);
    } catch (_) {}
  }

  final ValueNotifier<List<Map<String, dynamic>>> notifications =
      ValueNotifier<List<Map<String, dynamic>>>(const []);

  Future<void> initLocalStorage({
    SharedPreferences? prefs,
    @visibleForTesting Future<bool> Function()? ensureSqliteInitialized,
  }) async {
    _revision++;
    try {
      _prefs =
          prefs ??
          await SharedPreferences.getInstance().timeout(
            const Duration(milliseconds: 400),
          );
    } catch (_) {}

    var useSqlite = false;
    try {
      if (ensureSqliteInitialized != null) {
        useSqlite = await ensureSqliteInitialized();
      } else if (prefs == null) {
        useSqlite = await LocalDatabase.instance.ensureInitialized();
      }
    } catch (_) {}

    final storedOwner = await getStoredOwnerIdAsync();
    final user = await AuthStorage.getUser();
    _owner = user != null && storedOwner == '${user.idUser}'
        ? storedOwner!
        : 'demo';

    try {
      if (useSqlite || LocalDatabase.instance.isReady) {
        final sqliteItems = await LocalDatabase.instance.loadNotifications();
        if (sqliteItems.isNotEmpty) {
          notifications.value = _normalize(sqliteItems, storedOwner);
          return;
        }
        // Migrasi satu kali dari SharedPreferences lama ke SQLite
        final migrated = _loadFromPrefs();
        if (migrated) {
          await LocalDatabase.instance.replaceNotifications(
            notifications.value,
          );
        }
        return;
      }

      _loadFromPrefs();
    } catch (_) {}
  }

  bool _loadFromPrefs() {
    final raw = _prefs?.getString(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw) as List<dynamic>;
      notifications.value = _normalize(
        decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList(),
        _prefs?.getString(_ownerKey),
      );
      return true;
    }
    return false;
  }

  List<Map<String, dynamic>> _normalize(
    List<Map<String, dynamic>> items,
    String? storedOwner,
  ) {
    var index = 0;
    return [
      for (final item in items)
        if ((item['owner_user_id'] ?? storedOwner ?? 'demo') == _owner)
          {
            ...item,
            'id': item['id'] ?? 'legacy:${storedOwner ?? 'demo'}:${index++}',
            'owner_user_id': item['owner_user_id'] ?? storedOwner ?? 'demo',
          },
    ];
  }

  Future<void> _persistToLocal() {
    final revision = _revision;
    final snapshot = notifications.value
        .map((e) => Map<String, dynamic>.of(e))
        .toList();
    late final Future<void> work;
    work = (_persistence ?? Future<void>.value())
        .catchError((Object _) {})
        .then((_) async {
          if (revision != _revision) return;
          try {
            await _writeSnapshot(snapshot);
            persistenceError.value = null;
          } catch (_) {
            persistenceError.value =
                'Riwayat notifikasi belum dapat disimpan. Coba muat ulang.';
            rethrow;
          } finally {
            if (identical(_persistence, work)) _persistence = null;
          }
        });
    _persistence = work;
    return work;
  }

  Future<void> _writeSnapshot(List<Map<String, dynamic>> snapshot) async {
    if (LocalDatabase.instance.isReady) {
      try {
        await LocalDatabase.instance.replaceNotifications(snapshot);
        return;
      } catch (_) {}
    }

    final prefs = _prefs;
    if (prefs == null) {
      return; // Standalone demo/test repositories have no persistence.
    }
    if (!await prefs.setString(_storageKey, jsonEncode(snapshot))) {
      throw StateError('Storage failed');
    }
  }

  void resetSession({bool clearStorage = true}) {
    _revision++;
    _owner = 'demo';
    notifications.value = const [];
    if (clearStorage) {
      unawaited(clearLocalStorage());
    }
  }

  Future<void> clearLocalStorage() async {
    final prefs = _prefs;
    await _persistence?.catchError((Object _) {});
    try {
      if (LocalDatabase.instance.isReady) {
        await LocalDatabase.instance.clearNotifications();
        await LocalDatabase.instance.clearOwnerUserId();
      }
      if (prefs != null) {
        await prefs.remove(_storageKey);
        await prefs.remove(_ownerKey);
      }
    } catch (_) {}
  }

  Future<void> markEventUnavailable(String eventId) async {
    notifications.value = [
      for (final item in notifications.value)
        if ((item['event_id'] ?? item['eventId'])?.toString() == eventId)
          {...item, 'event_unavailable': true}
        else
          item,
    ];
    await _persistToLocal();
  }

  void addNotification({
    required String title,
    required String message,
    required String type,
    String time = 'Baru saja',
    String? eventId,
    String? proposalId,
    String? businessKey,
    DateTime? occurredAt,
    Map<String, dynamic>? payload,
    bool presented = false,
  }) {
    final key =
        businessKey ??
        'legacy:$_owner:${DateTime.now().microsecondsSinceEpoch}:${_sequence++}';
    if (containsKey(key)) return;
    notifications.value = [
      {
        'id': key,
        'business_key': key,
        'owner_user_id': _owner,
        'title': title,
        'message': message,
        'time': time,
        'type': type,
        'isUnread': true,
        'event_id': ?eventId,
        'proposal_id': ?proposalId,
        'occurred_at': (occurredAt ?? DateTime.now()).toUtc().toIso8601String(),
        'payload': ?payload,
        'presented': presented,
      },
      ...notifications.value,
    ];
    unawaited(_persistToLocal().catchError((Object _) {}));
  }

  Future<void> flush() => _persistToLocal();

  Future<void> markRead(String id) async {
    notifications.value = [
      for (final item in notifications.value)
        if (item['id'] == id && item['owner_user_id'] == _owner)
          {
            ...item,
            'isUnread': false,
            'read_at': DateTime.now().toUtc().toIso8601String(),
          }
        else
          item,
    ];
    await _persistToLocal();
  }

  Future<void> markAllRead() async {
    notifications.value = [
      for (final item in notifications.value)
        if (item['owner_user_id'] == _owner)
          {...item, 'isUnread': false}
        else
          item,
    ];
    await _persistToLocal();
  }

  bool wasPresented(String key) => notifications.value.any(
    (e) => e['business_key'] == key && e['presented'] == true,
  );

  Future<void> markPresented(String key) async {
    notifications.value = [
      for (final item in notifications.value)
        if (item['business_key'] == key)
          {...item, 'presented': true, 'presentation_state': 'presented'}
        else
          item,
    ];
    await _persistToLocal();
  }

  Future<bool> claimPresentation(String key) async {
    if (wasPresented(key)) return false;
    notifications.value = [
      for (final item in notifications.value)
        if (item['business_key'] == key)
          {...item, 'presented': true, 'presentation_state': 'claimed'}
        else
          item,
    ];
    try {
      await _persistToLocal();
    } catch (_) {
      await releasePresentation(key);
      rethrow;
    }
    return true;
  }

  Future<void> releasePresentation(String key) async {
    notifications.value = [
      for (final item in notifications.value)
        if (item['business_key'] == key)
          {...item, 'presented': false, 'presentation_state': 'not_shown'}
        else
          item,
    ];
    await _persistToLocal();
  }

  void notifyProposalSubmitted(ProposalModel proposal) {
    final key = 'proposal:$_owner:${proposal.id}:pending';
    if (containsKey(key)) return;
    final sponsor = proposal.sponsorName ?? 'sponsor mitra';
    final event = proposal.eventName ?? 'event Anda';
    const title = 'Proposal Terkirim';
    final message =
        'Proposal untuk "$event" berhasil dikirim ke $sponsor (Status: Pending).';
    addNotification(
      title: title,
      message: message,
      type: 'submitted',
      eventId: proposal.eventId,
      proposalId: proposal.id,
      businessKey: key,
      payload: {
        'type': 'proposal_detail',
        'proposalId': proposal.id,
        'ownerId': _owner,
        'businessKey': key,
      },
    );
    unawaited(
      NotificationService.instance.showSystemPopup(
        title: title,
        body: message,
        notificationId: notificationDeviceId(key),
        data: {
          'type': 'proposal_detail',
          'proposalId': proposal.id,
          'ownerId': _owner,
          'businessKey': key,
        },
      ),
    );
  }

  void notifyProposalStatusChanged(ProposalModel proposal) {
    final key =
        'proposal:$_owner:${proposal.id}:${proposal.status.toLowerCase()}';
    if (containsKey(key)) return;
    final sponsor = proposal.sponsorName ?? 'Sponsor mitra';
    final event = proposal.eventName ?? 'event Anda';
    final isAccepted = proposal.status == AppConstants.statusProposalAccepted;
    final title = isAccepted ? 'Proposal Diterima!' : 'Proposal Ditolak';
    final message = isAccepted
        ? '$sponsor menyetujui proposal untuk event "$event".'
        : '$sponsor belum dapat mendukung proposal untuk event "$event".';
    addNotification(
      title: title,
      message: message,
      type: isAccepted ? 'accepted' : 'rejected',
      eventId: proposal.eventId,
      proposalId: proposal.id,
      businessKey: key,
      payload: {
        'type': 'proposal_detail',
        'proposalId': proposal.id,
        'ownerId': _owner,
        'businessKey': key,
      },
    );
    unawaited(
      NotificationService.instance.showSystemPopup(
        title: title,
        body: message,
        notificationId: notificationDeviceId(key),
        data: {
          'type': 'proposal_detail',
          'proposalId': proposal.id,
          'ownerId': _owner,
          'businessKey': key,
        },
      ),
    );
  }
}
