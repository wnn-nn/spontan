import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/user_model.dart';

class AuthStorage {
  static const String _keyToken = 'spontan_auth_token';
  static const String _keyUser = 'spontan_auth_user';
  static String? _cachedToken;
  static final expiredSession = ValueNotifier<String?>(null);

  static void reportExpired(String token) {
    if (_cachedToken == token) expiredSession.value = token;
  }

  /// Token autentikasi yang tersimpan di memori setelah [getToken] / [saveToken].
  static String? get cachedToken => _cachedToken;

  // Simpan Token
  static Future<void> saveToken(String token) async {
    _cachedToken = token;
    expiredSession.value = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyToken, token);
  }

  // Ambil Token
  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    _cachedToken = prefs.getString(_keyToken);
    return _cachedToken;
  }

  // Simpan Data Pengguna
  static Future<void> saveUser(UserModel user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUser, jsonEncode(user.toJson()));
  }

  // Ambil Data Pengguna
  static Future<UserModel?> getUser() async {
    final prefs = await SharedPreferences.getInstance();
    final userStr = prefs.getString(_keyUser);
    if (userStr == null) return null;
    try {
      final json = jsonDecode(userStr);
      return UserModel.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  // Hapus Sesi (Logout)
  static Future<void> clear() async {
    _cachedToken = null;
    expiredSession.value = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyToken);
    await prefs.remove(_keyUser);
  }
}
