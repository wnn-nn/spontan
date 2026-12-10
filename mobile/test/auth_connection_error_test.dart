import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spontan/core/services/api_service.dart';
import 'package:spontan/core/services/auth_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.spontan.spontan/secure_auth_storage'),
          (_) async => throw MissingPluginException(),
        );
    SharedPreferences.setMockInitialValues({});
    await AuthStorage.clear();
  });

  test(
    'login handles browser fetch failure with an actionable message',
    () async {
      final client = MockClient((request) async {
        throw http.ClientException('Failed to fetch', request.url);
      });
      final result = await http.runWithClient(
        () =>
            ApiService.login(email: 'user@example.test', password: 'test-pass'),
        () => client,
      );
      expect(result['success'], isFalse);
      expect(result['message'], contains('Pastikan backend aktif'));
      expect(result['message'], contains('Pengaturan Server'));
      expect(result['message'], isNot(contains('ClientException')));
      expect(await AuthStorage.getToken(), isNull);
    },
  );

  test(
    'registration handles browser fetch failure without saving a session',
    () async {
      final client = MockClient((request) async {
        throw http.ClientException('Failed to fetch', request.url);
      });
      final result = await http.runWithClient(
        () => ApiService.register(
          nama: 'Akun Uji',
          email: 'user@example.test',
          password: 'test-pass',
        ),
        () => client,
      );
      expect(result['success'], isFalse);
      expect(result['message'], contains('Pengaturan Server'));
      expect(result['message'], isNot(contains('Failed to fetch')));
      expect(await AuthStorage.getToken(), isNull);
    },
  );

  test(
    'incorrect credentials preserve the server validation message',
    () async {
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode({
            'success': false,
            'message': 'Email atau password salah.',
          }),
          401,
          headers: {'content-type': 'application/json'},
        ),
      );
      final result = await http.runWithClient(
        () =>
            ApiService.login(email: 'user@example.test', password: 'test-pass'),
        () => client,
      );
      expect(result, {
        'success': false,
        'message': 'Email atau password salah.',
      });
      expect(await AuthStorage.getToken(), isNull);
    },
  );
}
