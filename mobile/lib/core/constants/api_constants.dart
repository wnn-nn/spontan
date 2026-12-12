import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiConstants {
  static const String _keyBaseUrl = 'spontan_custom_base_url';

  // URL API produksi/staging yang disuntikkan saat build:
  // flutter build apk --release --dart-define=SPONTAN_API_BASE_URL=https://api.example.com/api
  static const String configuredBaseUrl = String.fromEnvironment(
    'SPONTAN_API_BASE_URL',
  );

  // IP Wi-Fi Komputer saat ini (khusus development/debug)
  static const String defaultLocalIp = '10.44.51.182';

  // Base URL aktif yang digunakan seluruh request API
  static String _activeBaseUrl = 'http://127.0.0.1:5000/api';

  static String get baseUrl => _activeBaseUrl;

  // Daftar opsi URL backend yang bisa dipilih (menyesuaikan mode release vs debug)
  static List<Map<String, String>> get candidatePresets => presetsFor();

  static List<Map<String, String>> presetsFor({
    bool isRelease = kReleaseMode,
    String configuredUrl = configuredBaseUrl,
  }) {
    final presets = <Map<String, String>>[];
    final trimmedConfigured = configuredUrl.trim();
    if (trimmedConfigured.isNotEmpty) {
      try {
        final validated = validateBaseUrl(
          trimmedConfigured,
          isRelease: isRelease,
        );
        presets.add({
          'label': 'Server Aplikasi (Terkonfigurasi)',
          'url': validated,
          'hint': 'URL bawaan hasil konfigurasi build (--dart-define)',
        });
      } catch (_) {}
    }

    if (!isRelease) {
      presets.addAll([
        {
          'label': 'HP via USB (adb reverse) / Desktop',
          'url': 'http://127.0.0.1:5000/api',
          'hint': 'Jalankan "adb reverse tcp:5000 tcp:5000"',
        },
        {
          'label': 'HP via Wi-Fi (Satu Jaringan)',
          'url': 'http://$defaultLocalIp:5000/api',
          'hint': 'Laptop & HP harus di Wi-Fi yang sama',
        },
        {
          'label': 'Android Emulator (AVD)',
          'url': 'http://10.0.2.2:5000/api',
          'hint': 'Khusus Android Studio Emulator',
        },
      ]);
    }
    return presets;
  }

  // Inisialisasi awal saat aplikasi dibuka
  static bool isLocalUrl(String candidateUrl) {
    try {
      final host = Uri.parse(candidateUrl.trim()).host.toLowerCase();
      return host == 'localhost' ||
          host == '127.0.0.1' ||
          host == '::1' ||
          host == '10.0.2.2' ||
          isPrivateLanIpv4(host);
    } catch (_) {
      return false;
    }
  }

  static bool isPrivateLanIpv4(String host) {
    if (RegExp(r'^10\.\d{1,3}\.\d{1,3}\.\d{1,3}$').hasMatch(host)) return true;
    if (RegExp(r'^192\.168\.\d{1,3}\.\d{1,3}$').hasMatch(host)) return true;
    final m172 = RegExp(r'^172\.(\d{1,3})\.\d{1,3}\.\d{1,3}$').firstMatch(host);
    if (m172 != null) {
      final second = int.tryParse(m172.group(1)!) ?? 0;
      return second >= 16 && second <= 31;
    }
    return false;
  }

  /// Memeriksa apakah host diizinkan memakai HTTP tanpa TLS sesuai kontrak lingkungan (Task P2.1).
  static bool isAllowedCleartextHost(String host, {bool isRelease = kReleaseMode}) {
    final clean = host.trim().toLowerCase().replaceAll(RegExp(r'^\[|\]$'), '');
    if (clean.isEmpty) return false;
    if (clean == 'localhost' ||
        clean == '127.0.0.1' ||
        clean == '::1' ||
        clean == '10.0.2.2') {
      return true;
    }
    if (!isRelease && isPrivateLanIpv4(clean)) {
      return true;
    }
    return false;
  }

  /// Memvalidasi dan menormalkan Base URL backend.
  /// Target nonlokal WAJIB menggunakan protokol HTTPS.
  static String validateBaseUrl(String candidateUrl, {bool isRelease = kReleaseMode}) {
    final cleanUrl = candidateUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(cleanUrl);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const FormatException('Format URL server backend tidak valid.');
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      throw const FormatException('URL server hanya mendukung protokol HTTP atau HTTPS.');
    }
    if (scheme == 'http' && !isAllowedCleartextHost(uri.host, isRelease: isRelease)) {
      throw const FormatException('Target server nonlokal wajib menggunakan protokol aman HTTPS.');
    }
    return cleanUrl;
  }

  static Future<void> init({
    bool isRelease = kReleaseMode,
    String configuredUrl = configuredBaseUrl,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_keyBaseUrl);
    if (saved != null && saved.isNotEmpty) {
      try {
        _activeBaseUrl = validateBaseUrl(saved, isRelease: isRelease);
        return;
      } catch (_) {
        await prefs.remove(_keyBaseUrl);
      }
    }

    final trimmedConfigured = configuredUrl.trim();
    if (trimmedConfigured.isNotEmpty) {
      _activeBaseUrl = validateBaseUrl(trimmedConfigured, isRelease: isRelease);
      return;
    }

    if (isRelease) {
      _activeBaseUrl = 'http://127.0.0.1:5000/api';
      return;
    }

    // Default untuk Web / Desktop Windows pada mode development
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      _activeBaseUrl = 'http://127.0.0.1:5000/api';
      return;
    }

    // Untuk Android debug, cari preset lokal yang merespons /health tercepat
    for (final preset in presetsFor(
      isRelease: false,
      configuredUrl: configuredUrl,
    )) {
      final url = preset['url']!;
      final isAlive = await checkHealth(url, timeoutMs: 700);
      if (isAlive) {
        _activeBaseUrl = url;
        return;
      }
    }

    // Jika belum ada yang merespons, default ke 127.0.0.1 (USB)
    _activeBaseUrl = 'http://127.0.0.1:5000/api';
  }

  // Fungsi tes endpoint /api/health
  static Future<bool> checkHealth(String candidateBaseUrl, {int timeoutMs = 5000}) async {
    try {
      final cleanUrl = validateBaseUrl(candidateBaseUrl);
      final uri = Uri.parse('$cleanUrl/health');
      final res = await http.get(uri).timeout(Duration(milliseconds: timeoutMs));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // Mengubah dan menyimpan base URL aktif
  static Future<void> setBaseUrl(String newUrl, {bool isRelease = kReleaseMode}) async {
    final validated = validateBaseUrl(newUrl, isRelease: isRelease);
    _activeBaseUrl = validated;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyBaseUrl, _activeBaseUrl);
  }

  // Reset ke deteksi otomatis
  static Future<void> resetToDefault() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyBaseUrl);
    await init();
  }

  // Endpoints API
  static String get register => '$baseUrl/auth/register';
  static String get login => '$baseUrl/auth/login';
  static String get me => '$baseUrl/auth/me';
  static String get referenceData => '$baseUrl/reference-data';
  static String get events => '$baseUrl/events';
  static String get kebutuhan => '$baseUrl/kebutuhan';
  static String get proposals => '$baseUrl/proposals';
  static String get savedSponsors => '$baseUrl/saved-sponsors';
  static String get notificationDeviceToken =>
      '$baseUrl/notifications/device-token';
}
