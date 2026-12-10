import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../models/kebutuhan_model.dart';
import '../../models/proposal_model.dart';

/// Penyimpanan lokal berbasis SQLite (`sqflite`) untuk data offline SPONTAN.
///
/// Aktif pada platform mobile/macOS yang didukung oleh `sqflite`, sementara
/// Web/Windows/unit-test tetap dapat memakai fallback `SharedPreferences`.
class LocalDatabase {
  LocalDatabase._internal();

  static final LocalDatabase instance = LocalDatabase._internal();

  static const String dbName = 'spontan_local.db';
  static const int dbVersion = 3;

  static const String tableKebutuhan = 'kebutuhan_local';
  static const String tableKebutuhanSeeded = 'kebutuhan_seeded_events';
  static const String tableProposals = 'proposals_local';
  static const String tableNotifications = 'notifications_local';
  static const String tableSessionMeta = 'session_meta';
  static const String metaOwnerUserId = 'owner_user_id';

  Database? _db;
  Completer<bool>? _initCompleter;

  bool get isSupportedPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  bool get isReady => _db != null && _db!.isOpen;

  @visibleForTesting
  void attachDatabaseForTesting(Database? database) {
    _db = database;
    _initCompleter = null;
  }

  Future<bool> ensureInitialized() async {
    if (isReady) return true;
    if (!isSupportedPlatform) return false;

    if (_initCompleter != null) {
      return _initCompleter!.future;
    }

    final completer = Completer<bool>();
    _initCompleter = completer;
    try {
      final dbDir = await getDatabasesPath();
      final dbPath = p.join(dbDir, dbName);
      _db = await openDatabase(
        dbPath,
        version: dbVersion,
        onCreate: _onCreate,
        onUpgrade: upgradeSchema,
      );
      completer.complete(true);
      return true;
    } catch (e) {
      debugPrint('Gagal membuka SQLite lokal, memakai fallback: $e');
      _initCompleter = null;
      completer.complete(false);
      return false;
    }
  }

  static Future<void> upgradeSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE $tableNotifications ADD COLUMN event_id TEXT',
      );
      await db.execute(
        'ALTER TABLE $tableNotifications ADD COLUMN event_unavailable INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (oldVersion < 3) {
      await db.execute(
        'ALTER TABLE $tableNotifications ADD COLUMN metadata_json TEXT',
      );
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $tableKebutuhan (
        id_kebutuhan TEXT PRIMARY KEY,
        event_id TEXT NOT NULL,
        jenis_kebutuhan TEXT NOT NULL,
        deskripsi TEXT NOT NULL,
        nilai_estimasi REAL NOT NULL,
        satuan_keterangan TEXT,
        status TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE $tableKebutuhanSeeded (
        event_id TEXT PRIMARY KEY
      )
    ''');
    await db.execute('''
      CREATE TABLE $tableProposals (
        id_proposal TEXT PRIMARY KEY,
        event_id TEXT NOT NULL,
        sponsor_id TEXT NOT NULL,
        isi_proposal TEXT NOT NULL,
        file_dokumen TEXT,
        status TEXT NOT NULL,
        tanggal_kirim TEXT,
        catatan_sponsor TEXT,
        alasan_pembatalan TEXT,
        status_diperbarui_pada TEXT,
        sponsor_name TEXT,
        event_name TEXT,
        jenis_kebutuhan TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE $tableNotifications (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        message TEXT NOT NULL,
        time_label TEXT NOT NULL,
        type TEXT NOT NULL,
        is_unread INTEGER NOT NULL,
        event_id TEXT,
        event_unavailable INTEGER NOT NULL DEFAULT 0,
        metadata_json TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE $tableSessionMeta (
        meta_key TEXT PRIMARY KEY,
        meta_value TEXT
      )
    ''');
  }

  // ── Session Meta ────────────────────────────────────────────────────────────

  Future<String?> getOwnerUserId() async {
    final db = _db;
    if (db == null) return null;
    final rows = await db.query(
      tableSessionMeta,
      columns: ['meta_value'],
      where: 'meta_key = ?',
      whereArgs: [metaOwnerUserId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['meta_value']?.toString();
  }

  Future<void> saveOwnerUserId(String userId) async {
    final db = _db;
    if (db == null) return;
    await db.insert(tableSessionMeta, {
      'meta_key': metaOwnerUserId,
      'meta_value': userId,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clearOwnerUserId() async {
    final db = _db;
    if (db == null) return;
    await db.delete(
      tableSessionMeta,
      where: 'meta_key = ?',
      whereArgs: [metaOwnerUserId],
    );
  }

  // ── Kebutuhan ───────────────────────────────────────────────────────────────

  Future<List<KebutuhanModel>> loadKebutuhan() async {
    final db = _db;
    if (db == null) return [];
    final rows = await db.query(tableKebutuhan);
    return rows.map((row) => KebutuhanModel.fromJson(row)).toList();
  }

  Future<Set<String>> loadSeededEventIds() async {
    final db = _db;
    if (db == null) return {};
    final rows = await db.query(tableKebutuhanSeeded);
    return rows
        .map((row) => row['event_id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet();
  }

  Future<void> replaceKebutuhan(
    List<KebutuhanModel> items,
    Set<String> seededEventIds,
  ) async {
    final db = _db;
    if (db == null) return;
    await db.transaction((txn) async {
      await txn.delete(tableKebutuhan);
      for (final item in items) {
        await txn.insert(
          tableKebutuhan,
          item.toJson(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await txn.delete(tableKebutuhanSeeded);
      for (final eventId in seededEventIds) {
        await txn.insert(tableKebutuhanSeeded, {
          'event_id': eventId,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<void> clearKebutuhan() async {
    final db = _db;
    if (db == null) return;
    await db.transaction((txn) async {
      await txn.delete(tableKebutuhan);
      await txn.delete(tableKebutuhanSeeded);
    });
  }

  // ── Proposals ───────────────────────────────────────────────────────────────

  Future<List<ProposalModel>> loadProposals() async {
    final db = _db;
    if (db == null) return [];
    final rows = await db.query(tableProposals);
    return rows.map((row) => ProposalModel.fromJson(row)).toList();
  }

  Future<void> replaceProposals(List<ProposalModel> items) async {
    final db = _db;
    if (db == null) return;
    await db.transaction((txn) async {
      await txn.delete(tableProposals);
      for (final item in items) {
        await txn.insert(
          tableProposals,
          item.toJson(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> clearProposals() async {
    final db = _db;
    if (db == null) return;
    await db.delete(tableProposals);
  }

  // ── Notifications ───────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> loadNotifications() async {
    final db = _db;
    if (db == null) return [];
    final rows = await db.query(tableNotifications, orderBy: 'id ASC');
    return rows
        .map(
          (row) => <String, dynamic>{
            ..._notificationMetadata(row['metadata_json']),
            'title': row['title']?.toString() ?? '',
            'message': row['message']?.toString() ?? '',
            'time': row['time_label']?.toString() ?? 'Baru saja',
            'type': row['type']?.toString() ?? 'matching',
            'isUnread': (row['is_unread'] as int? ?? 0) == 1,
            'event_id': row['event_id']?.toString(),
            'event_unavailable': (row['event_unavailable'] as int? ?? 0) == 1,
          },
        )
        .toList();
  }

  Future<void> replaceNotifications(List<Map<String, dynamic>> items) async {
    final db = _db;
    if (db == null) return;
    await db.transaction((txn) async {
      await txn.delete(tableNotifications);
      for (final item in items) {
        await txn.insert(tableNotifications, {
          'title': item['title']?.toString() ?? '',
          'message': item['message']?.toString() ?? '',
          'time_label': item['time']?.toString() ?? 'Baru saja',
          'type': item['type']?.toString() ?? 'matching',
          'is_unread': (item['isUnread'] as bool? ?? false) ? 1 : 0,
          'event_id': (item['event_id'] ?? item['eventId'])?.toString(),
          'event_unavailable': item['event_unavailable'] == true ? 1 : 0,
          'metadata_json': jsonEncode(item),
        });
      }
    });
  }

  Future<void> clearNotifications() async {
    final db = _db;
    if (db == null) return;
    await db.delete(tableNotifications);
  }

  Future<String?> loadEventNotificationState() async {
    final rows = await _db?.query(
      tableSessionMeta,
      where: 'meta_key = ?',
      whereArgs: ['event_notification_state'],
      limit: 1,
    );
    return rows == null || rows.isEmpty
        ? null
        : rows.first['meta_value']?.toString();
  }

  Future<void> saveEventNotificationState(String? raw) async {
    if (raw == null) {
      await _db?.delete(
        tableSessionMeta,
        where: 'meta_key = ?',
        whereArgs: ['event_notification_state'],
      );
    } else {
      await _db?.insert(tableSessionMeta, {
        'meta_key': 'event_notification_state',
        'meta_value': raw,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<void> queueNotificationHint(Map<String, dynamic> payload) async {
    final owner = payload['ownerId']?.toString();
    if (owner == null || owner != await getOwnerUserId()) return;
    final key =
        'notification_inbox:$owner:${payload['type']}:${payload['eventId'] ?? payload['proposalId']}';
    await _db?.insert(tableSessionMeta, {
      'meta_key': key,
      'meta_value': jsonEncode(payload),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, dynamic>>> notificationHints(String owner) async {
    final rows = await _db?.query(
      tableSessionMeta,
      where: 'meta_key LIKE ?',
      whereArgs: ['notification_inbox:$owner:%'],
    );
    return [
      for (final row in rows ?? <Map<String, Object?>>[])
        _notificationMetadata(row['meta_value']),
    ];
  }

  Future<void> clearNotificationHints() async {
    await _db?.delete(
      tableSessionMeta,
      where: 'meta_key LIKE ?',
      whereArgs: ['notification_inbox:%'],
    );
  }

  static Map<String, dynamic> _notificationMetadata(Object? value) {
    if (value is! String) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(value) as Map);
    } catch (_) {
      return {};
    }
  }
}
