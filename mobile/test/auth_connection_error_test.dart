import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spontan/core/constants/api_constants.dart';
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

  test(
    'isLocalUrl distinguishes local development hosts from hosted HTTPS APIs',
    () {
      expect(ApiConstants.isLocalUrl('http://127.0.0.1:5000/api'), isTrue);
      expect(ApiConstants.isLocalUrl('http://10.0.2.2:5000/api'), isTrue);
      expect(ApiConstants.isLocalUrl('http://192.168.1.15:5000/api'), isTrue);
      expect(
        ApiConstants.isLocalUrl(
          'https://spontan-backend-e7c57.containers.snapdeploy.app/api',
        ),
        isFalse,
      );
    },
  );

  test(
    'login and REST requests report friendly message on 503 container sleep HTML',
    () async {
      final wakeHtmlClient = MockClient(
        (_) async => http.Response(
          '<!DOCTYPE html><html><title>Waking up your container...</title></html>',
          503,
          headers: {
            'content-type': 'text/html; charset=utf-8',
            'x-wake-page': 'true',
          },
        ),
      );

      final loginResult = await http.runWithClient(
        () =>
            ApiService.login(email: 'user@example.test', password: 'test-pass'),
        () => wakeHtmlClient,
      );
      expect(loginResult['success'], isFalse);
      expect(loginResult['message'], contains('mode tidur (503)'));
      expect(loginResult['message'], isNot(contains('FormatException')));

      await expectLater(
        () => http.runWithClient(
          () => ApiService.getReferenceData(),
          () => wakeHtmlClient,
        ),
        throwsA(
          isA<ApiFailure>()
              .having((e) => e.statusCode, 'statusCode', 503)
              .having((e) => e.message, 'message', contains('mode tidur (503)')),
        ),
      );
    },
  );
}
