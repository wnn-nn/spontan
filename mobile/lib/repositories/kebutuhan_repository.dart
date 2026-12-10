import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/services/api_service.dart';
import '../core/services/auth_storage.dart';
import '../core/services/local_database.dart';
import '../core/services/event_cache_scope.dart';
import '../models/kebutuhan_model.dart';

/// Repository in-memory untuk mengelola data [KebutuhanModel].
///
/// Seluruh data disimpan sementara menggunakan [List] di memori.
/// Kebutuhan dari satu event tidak akan tercampur dengan event lain
/// karena setiap operasi membaca/menulis berdasarkan [eventId].
///
/// Semua fungsi mengembalikan [Future] agar konsisten dengan pola
/// asynchronous project dan mudah digantikan implementasi backend di kemudian hari.
class KebutuhanRepository {
  /// Singleton instance agar satu List digunakan di seluruh aplikasi.
  static final KebutuhanRepository _instance = KebutuhanRepository._internal();

  factory KebutuhanRepository() => _instance;

  KebutuhanRepository._internal();

  static const String _storageKey = 'spontan_local_kebutuhan_v1';
  static const String _seededKey = 'spontan_local_kebutuhan_seeded_v1';

  /// Penyimpanan in-memory seluruh kebutuhan.
  final List<KebutuhanModel> _items = [];

  /// Menandai event yang sudah pernah di-seed data demo agar item yang dihapus tidak muncul kembali.
  final Set<String> _seededEventIds = {};

  int _sessionRevision = 0;
  SharedPreferences? _prefs;
  bool get hasLocalStorage => LocalDatabase.instance.isReady || _prefs != null;

  Future<void> reconcileEvents() async {
    _sessionRevision++;
    _items.removeWhere((k) => !EventCacheScope.isVisible(k.eventId));
    _seededEventIds.removeWhere((id) => !EventCacheScope.isVisible(id));
    await _persistToLocal();
  }

  /// Memuat data kebutuhan yang tersimpan secara lokal di SQLite (atau SharedPreferences fallback).
  Future<void> initLocalStorage({SharedPreferences? prefs}) async {
    try {
      _prefs =
          prefs ??
          await SharedPreferences.getInstance().timeout(
            const Duration(milliseconds: 400),
          );
    } catch (_) {
      // Abaikan jika SharedPreferences belum tersedia di lingkungan test
    }

    try {
      final useSqlite =
          prefs == null && await LocalDatabase.instance.ensureInitialized();
      if (useSqlite || LocalDatabase.instance.isReady) {
        final sqliteItems = await LocalDatabase.instance.loadKebutuhan();
        final sqliteSeeded = await LocalDatabase.instance.loadSeededEventIds();
        if (sqliteItems.isNotEmpty || sqliteSeeded.isNotEmpty) {
          _items
            ..clear()
            ..addAll(sqliteItems);
          _seededEventIds
            ..clear()
            ..addAll(sqliteSeeded);
          return;
        }
        // Migrasi satu kali dari SharedPreferences lama ke SQLite
        _loadFromPrefs();
        if (_items.isNotEmpty || _seededEventIds.isNotEmpty) {
          await LocalDatabase.instance.replaceKebutuhan(
            _items,
            _seededEventIds,
          );
        }
        return;
      }

      _loadFromPrefs();
    } catch (_) {}
  }

  void _loadFromPrefs() {
    final rawItems = _prefs?.getString(_storageKey);
    if (rawItems != null && rawItems.isNotEmpty) {
      final decoded = jsonDecode(rawItems) as List<dynamic>;
      _items
        ..clear()
        ..addAll(
          decoded.map(
            (e) => KebutuhanModel.fromJson(e as Map<String, dynamic>),
          ),
        );
    }
    final rawSeeded = _prefs?.getStringList(_seededKey);
    if (rawSeeded != null) {
      _seededEventIds
        ..clear()
        ..addAll(rawSeeded);
    }
  }

  Future<void> _persistToLocal() async {
    if (LocalDatabase.instance.isReady) {
      try {
        await LocalDatabase.instance.replaceKebutuhan(_items, _seededEventIds);
        return;
      } catch (_) {}
    }

    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await prefs.setString(
        _storageKey,
        jsonEncode(_items.map((e) => e.toJson()).toList()),
      );
      await prefs.setStringList(_seededKey, _seededEventIds.toList());
    } catch (_) {
      // Abaikan kegagalan persistence di lingkungan unit test tanpa channel
    }
  }

  void resetSession({bool clearStorage = true}) {
    _sessionRevision++;
    _items.clear();
    _seededEventIds.clear();
    if (clearStorage) {
      unawaited(clearLocalStorage());
    }
  }

  Future<void> clearLocalStorage() async {
    try {
      if (LocalDatabase.instance.isReady) {
        await LocalDatabase.instance.clearKebutuhan();
      }
      final prefs = _prefs;
      if (prefs != null) {
        await prefs.remove(_storageKey);
        await prefs.remove(_seededKey);
      }
    } catch (_) {}
  }

  /// Mengisi data awal demo satu kali untuk [eventId] jika belum pernah di-seed.
  Future<void> seedDemoIfNeeded(
    String eventId,
    List<KebutuhanModel> defaults,
  ) async {
    if (_seededEventIds.contains(eventId)) return;
    _seededEventIds.add(eventId);
    final existing = _items.where((k) => k.eventId == eventId).toList();
    if (existing.isEmpty) {
      _items.addAll(defaults);
    }
    await _persistToLocal();
  }

  // ── Read ───────────────────────────────────────────────────────────────────

  /// Mengambil semua kebutuhan yang terkait dengan [eventId] tertentu.
  ///
  /// Jika [apiFetcher] disediakan atau user sudah login dan backend tersedia,
  /// mencoba sinkronisasi dari API dengan fallback aman ke memori lokal (NFR-06).
  Future<List<KebutuhanModel>> getByEvent(
    String eventId, {
    Future<List<KebutuhanModel>> Function(String eventId)? apiFetcher,
  }) async {
    final revision = _sessionRevision;
    if (!EventCacheScope.isVisible(eventId)) return [];
    final token = apiFetcher == null ? AuthStorage.cachedToken : 'injected';

    if (apiFetcher != null || (token != null && token.isNotEmpty)) {
      try {
        final remote = await (apiFetcher != null
            ? apiFetcher(eventId)
            : ApiService.getKebutuhanByEvent(eventId));
        if (revision != _sessionRevision) return [];
        _items.removeWhere((k) => k.eventId == eventId);
        _items.addAll(remote);
        await _persistToLocal();
      } on ApiFailure catch (e) {
        if (e.statusCode == 401 || e.isStaleSession) rethrow;
      } catch (_) {
        // Fallback aman ke penyimpanan lokal jika backend belum aktif
      }
    }

    return _items.where((k) => k.eventId == eventId).toList();
  }

  bool get _hasAuthToken {
    final token = AuthStorage.cachedToken;
    return token != null && token.isNotEmpty;
  }

  bool _isServerId(String id) => int.tryParse(id.trim()) != null;

  // ── Create ─────────────────────────────────────────────────────────────────

  /// Menambahkan [kebutuhan] baru ke repository, menyimpan ke cache lokal perangkat,
  /// dan menyinkronkannya ke API bila login.
  Future<KebutuhanModel> add(KebutuhanModel kebutuhan) async {
    final revision = _sessionRevision;
    KebutuhanModel toStore = kebutuhan;
    if (_hasAuthToken && _isServerId(kebutuhan.eventId)) {
      toStore = await ApiService.createKebutuhan(kebutuhan);
    }
    if (revision != _sessionRevision) {
      throw const ApiFailure(
        'Data telah berubah. Muat ulang sebelum mencoba lagi.',
        isStaleSession: true,
      );
    }
    _items.add(toStore);
    await _persistToLocal();
    return toStore;
  }

  // ── Update ─────────────────────────────────────────────────────────────────

  /// Memperbarui kebutuhan yang sudah ada berdasarkan [kebutuhan.id].
  ///
  /// Melempar [ArgumentError] jika kebutuhan dengan ID tersebut tidak ditemukan.
  Future<KebutuhanModel> update(KebutuhanModel kebutuhan) async {
    final revision = _sessionRevision;
    final index = _items.indexWhere((k) => k.id == kebutuhan.id);
    if (index == -1) {
      throw ArgumentError(
        'Kebutuhan dengan id "${kebutuhan.id}" tidak ditemukan.',
      );
    }
    KebutuhanModel updated = kebutuhan;
    if (_hasAuthToken && _isServerId(kebutuhan.id)) {
      updated = await ApiService.updateKebutuhan(kebutuhan);
    }
    if (revision != _sessionRevision) {
      throw const ApiFailure(
        'Data telah berubah. Muat ulang sebelum mencoba lagi.',
        isStaleSession: true,
      );
    }
    _items[index] = updated;
    await _persistToLocal();
    return updated;
  }

  // ── Delete ─────────────────────────────────────────────────────────────────

  /// Menghapus kebutuhan berdasarkan [id].
  ///
  /// Tidak melakukan apa-apa jika ID tidak ditemukan (idempotent).
  Future<void> delete(String id) async {
    final revision = _sessionRevision;
    if (_hasAuthToken && _isServerId(id)) {
      await ApiService.deleteKebutuhan(id);
    }
    if (revision != _sessionRevision) {
      throw const ApiFailure(
        'Data telah berubah. Muat ulang sebelum mencoba lagi.',
        isStaleSession: true,
      );
    }
    _items.removeWhere((k) => k.id == id);
    await _persistToLocal();
  }
}
