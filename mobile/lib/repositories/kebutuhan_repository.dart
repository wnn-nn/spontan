import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/services/api_service.dart';
import '../core/services/auth_storage.dart';
import '../core/services/local_database.dart';
import '../core/services/event_cache_scope.dart';
import '../models/kebutuhan_model.dart';

class KebutuhanRepository {
  static final KebutuhanRepository _instance = KebutuhanRepository._internal();

  factory KebutuhanRepository() => _instance;

  KebutuhanRepository._internal();

  static const String _storageKey = 'spontan_local_kebutuhan_v1';
  static const String _seededKey = 'spontan_local_kebutuhan_seeded_v1';

  final List<KebutuhanModel> _items = [];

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

  Future<void> initLocalStorage({SharedPreferences? prefs}) async {
    try {
      _prefs =
          prefs ??
          await SharedPreferences.getInstance().timeout(
            const Duration(milliseconds: 400),
          );
    } catch (_) {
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
      }
    }

    return _items.where((k) => k.eventId == eventId).toList();
  }

  bool get _hasAuthToken {
    final token = AuthStorage.cachedToken;
    return token != null && token.isNotEmpty;
  }

  bool _isServerId(String id) => int.tryParse(id.trim()) != null;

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
