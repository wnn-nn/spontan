import 'dart:async';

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
  static const int dbVersion = 1;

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
        is_unread INTEGER NOT NULL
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
    await db.insert(
      tableSessionMeta,
      {'meta_key': metaOwnerUserId, 'meta_value': userId},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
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
        await txn.insert(
          tableKebutuhanSeeded,
          {'event_id': eventId},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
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
            'title': row['title']?.toString() ?? '',
            'message': row['message']?.toString() ?? '',
            'time': row['time_label']?.toString() ?? 'Baru saja',
            'type': row['type']?.toString() ?? 'matching',
            'isUnread': (row['is_unread'] as int? ?? 0) == 1,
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
        });
      }
    });
  }

  Future<void> clearNotifications() async {
    final db = _db;
    if (db == null) return;
    await db.delete(tableNotifications);
  }
}
