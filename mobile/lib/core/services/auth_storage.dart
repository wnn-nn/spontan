import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/user_model.dart';
import 'auth_runtime_stub.dart'
    if (dart.library.io) 'auth_runtime_io.dart'
    as runtime;

/// Penyimpanan kredensial & identitas sesi aktif (Phase 2 — Task P2.3).
///
/// - Pada perangkat Android nyata, JWT disimpan terenkripsi AES-256-GCM melalui
///   Android Keystore (`com.spontan.spontan/secure_auth_storage`) dan kunci plaintext
///   lama di `SharedPreferences` dihapus otomatis saat migrasi.
/// - Pada lingkungan widget/unit test (ketika native channel belum terpasang dan
///   melempar [MissingPluginException]) atau platform non-Android, otomatis
///   memakai fallback `SharedPreferences` agar seluruh suite test tetap kompatibel.
/// - Menyediakan [sessionEpoch] monotonik untuk menolak respons HTTP terlambat
///   setelah logout atau pergantian akun.
class AuthStorage {
  static const String _keyToken = 'spontan_auth_token';
  static const String _keyUser = 'spontan_auth_user';
  // A non-secret durable logout marker also blocks a native token whose delete
  // failed. Only a successfully persisted fresh login may lift this marker.
  static const String _keyTokenDisabled = 'spontan_auth_token_disabled';
  static const MethodChannel _secureChannel = MethodChannel(
    'com.spontan.spontan/secure_auth_storage',
  );

  static String? _cachedToken;
  static int _sessionEpoch = 0;
  static Future<void>? _storageQueue;

  static Future<T> _serialize<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    late final Future<void> next;
    next = (_storageQueue ?? Future<void>.value()).then((_) async {
      try {
        final result = await action();
        if (identical(_storageQueue, next)) _storageQueue = null;
        completer.complete(result);
      } catch (error, stack) {
        if (identical(_storageQueue, next)) _storageQueue = null;
        completer.completeError(error, stack);
      }
    });
    _storageQueue = next;
    return completer.future;
  }

  static bool get _allowMissingPluginFallback =>
      !runtime.isAndroidRuntime && !kReleaseMode;

  static Future<void> _setTokenDisabled(
    SharedPreferences prefs,
    bool value,
  ) async {
    if (!await prefs.setBool(_keyTokenDisabled, value)) {
      throw StateError('Status sesi aman belum dapat disimpan. Coba lagi.');
    }
  }

  /// Invalidate responses immediately, before slower notification/cache cleanup.
  static void invalidateSession() {
    _sessionEpoch++;
    _cachedToken = null;
    currentUser.value = null;
    expiredSession.value = null;
  }

  static Future<void> _blockSecureFailure(SharedPreferences prefs) async {
    final oldToken = _cachedToken;
    invalidateSession();
    await _setTokenDisabled(prefs, true);
    await prefs.remove(_keyToken);
    await prefs.remove(_keyUser);
    if (oldToken != null) expiredSession.value = oldToken;
  }

  /// Notifier token sesi yang terdeteksi kedaluwarsa (401).
  static final ValueNotifier<String?> expiredSession = ValueNotifier<String?>(
    null,
  );

  /// Notifier identitas pengguna sesi aktif agar Beranda & Profil selalu sinkron.
  static final ValueNotifier<UserModel?> currentUser =
      ValueNotifier<UserModel?>(null);

  /// Nomor generasi sesi monotonik; bertambah setiap token berganti atau logout.
  static int get sessionEpoch => _sessionEpoch;

  /// Token autentikasi yang tersimpan di memori setelah [getToken] / [saveToken].
  static String? get cachedToken => _cachedToken;

  static bool get _useAndroidSecureChannel =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Memeriksa apakah pasangan [epoch] dan [token] masih mewakili sesi yang aktif saat ini.
  static bool isCurrentSession({required int epoch, required String? token}) {
    if (token == null || token.isEmpty) return false;
    return _sessionEpoch == epoch && _cachedToken == token;
  }

  /// Melaporkan bahwa [token] ditolak 401 oleh server, hanya bila sesi belum berganti.
  static void reportExpired(String token, {int? epoch}) {
    if (token.isEmpty) return;
    if (_cachedToken == token && (epoch == null || _sessionEpoch == epoch)) {
      if (expiredSession.value != token) {
        expiredSession.value = token;
      }
    }
  }

  // Simpan Token
  static Future<void> saveToken(String token) {
    final epoch = ++_sessionEpoch;
    _cachedToken = null;
    expiredSession.value = null;
    return _serialize(() async {
      final prefs = await SharedPreferences.getInstance();
      if (epoch != _sessionEpoch) throw StateError('Sesi telah berganti.');
      await _setTokenDisabled(prefs, true);
      try {
        var storedSecurely = false;
        if (_useAndroidSecureChannel) {
          try {
            storedSecurely =
                await _secureChannel.invokeMethod<bool>('writeToken', {
                  'token': token,
                }) ==
                true;
            if (!storedSecurely) {
              throw StateError('Secure storage did not acknowledge write.');
            }
          } on MissingPluginException {
            if (!_allowMissingPluginFallback) rethrow;
          }
        }
        if (storedSecurely) {
          await prefs.remove(_keyToken);
        } else if (!await prefs.setString(_keyToken, token)) {
          throw StateError('Token tidak tersimpan.');
        }
        if (epoch != _sessionEpoch) throw StateError('Sesi telah berganti.');
        await _setTokenDisabled(prefs, false);
        if (epoch != _sessionEpoch) throw StateError('Sesi telah berganti.');
        _cachedToken = token;
      } catch (_) {
        await _setTokenDisabled(prefs, true);
        await prefs.remove(_keyToken);
        throw StateError(
          'Sesi aman belum dapat disimpan. Silakan masuk kembali.',
        );
      }
    });
  }

  // Ambil Token
  static Future<String?> getToken() => _serialize(() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_keyTokenDisabled) == true) return null;
    final epoch = _sessionEpoch;
    String? resolved;

    if (_useAndroidSecureChannel) {
      try {
        resolved = await _secureChannel.invokeMethod<String>('readToken');
        if (epoch != _sessionEpoch) return _cachedToken;
        if (resolved == null || resolved.isEmpty) {
          // Migrasi satu kali dari token plaintext lama bila ada
          final legacy = prefs.getString(_keyToken);
          if (legacy != null && legacy.isNotEmpty) {
            if (await _secureChannel.invokeMethod<bool>('writeToken', {
                  'token': legacy,
                }) !=
                true) {
              throw PlatformException(code: 'SECURE_WRITE_FAILED');
            }
            if (epoch != _sessionEpoch) return _cachedToken;
            await prefs.remove(_keyToken);
            resolved = legacy;
          }
        }
        if (_cachedToken != null && resolved != _cachedToken) {
          _sessionEpoch++;
        }
        _cachedToken = (resolved != null && resolved.isNotEmpty)
            ? resolved
            : null;
        return _cachedToken;
      } on MissingPluginException {
        if (!_allowMissingPluginFallback) {
          if (epoch != _sessionEpoch) return _cachedToken;
          await _blockSecureFailure(prefs);
          return null;
        }
      } on PlatformException {
        if (epoch != _sessionEpoch) return _cachedToken;
        await _blockSecureFailure(prefs);
        return null;
      }
    }

    if (epoch != _sessionEpoch) return _cachedToken;
    resolved = prefs.getString(_keyToken);
    if (_cachedToken != null && resolved != _cachedToken) {
      _sessionEpoch++;
    }
    _cachedToken = (resolved != null && resolved.isNotEmpty) ? resolved : null;
    return _cachedToken;
  });

  // Simpan Data Pengguna
  static Future<void> saveUser(UserModel user) {
    final epoch = _sessionEpoch;
    return _serialize(() async {
      final prefs = await SharedPreferences.getInstance();
      if (epoch != _sessionEpoch) return;
      if (!await prefs.setString(_keyUser, jsonEncode(user.toJson()))) {
        throw StateError('Identitas sesi belum dapat disimpan.');
      }
      if (epoch == _sessionEpoch) currentUser.value = user;
    });
  }

  // Ambil Data Pengguna
  static Future<UserModel?> getUser() => _serialize(() async {
    final epoch = _sessionEpoch;
    final prefs = await SharedPreferences.getInstance();
    if (epoch != _sessionEpoch) return currentUser.value;
    if (prefs.getBool(_keyTokenDisabled) == true) {
      currentUser.value = null;
      return null;
    }
    final userStr = prefs.getString(_keyUser);
    if (userStr == null || userStr.isEmpty) {
      currentUser.value = null;
      return null;
    }
    try {
      final json = jsonDecode(userStr) as Map<String, dynamic>;
      final parsed = UserModel.fromJson(json);
      currentUser.value = parsed;
      return parsed;
    } catch (_) {
      currentUser.value = null;
      return null;
    }
  });

  // Hapus Sesi (Logout di perangkat)
  static Future<void> clear() {
    invalidateSession();
    return _serialize(() async {
      final prefs = await SharedPreferences.getInstance();
      await _setTokenDisabled(prefs, true);
      if (_useAndroidSecureChannel) {
        try {
          await _secureChannel.invokeMethod<bool>('deleteToken');
        } on MissingPluginException {
          // The persisted marker remains authoritative even without a channel.
        } on PlatformException {
          // Do not restore a token if native deletion failed and later recovers.
        }
      }
      await prefs.remove(_keyToken);
      await prefs.remove(_keyUser);
    });
  }
}
