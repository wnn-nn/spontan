import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spontan/core/services/auth_storage.dart';
import 'package:spontan/core/services/api_service.dart';
import 'package:spontan/core/services/session_data.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.spontan.spontan/secure_auth_storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw MissingPluginException(),
    );
    await SessionData.signOut();
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'P2.3 Keystore write failure never publishes or stores plaintext token',
    () async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'SECURE_STORAGE_ERROR'),
      );
      await expectLater(
        AuthStorage.saveToken('synthetic-private-token'),
        throwsStateError,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('spontan_auth_token'), isNull);
      expect(prefs.getBool('spontan_auth_token_disabled'), true);
      expect(AuthStorage.cachedToken, isNull);
    },
  );
  test(
    'P2.3 Keystore read failure does not downgrade to legacy plaintext',
    () async {
      SharedPreferences.setMockInitialValues({
        'spontan_auth_token': 'synthetic-legacy',
      });
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'SECURE_STORAGE_ERROR'),
      );
      expect(await AuthStorage.getToken(), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('spontan_auth_token'), isNull);
      expect(AuthStorage.cachedToken, isNull);
    },
  );
  test(
    'P2.3 failed native delete cannot resurrect token after storage recovers',
    () async {
      String? nativeToken;
      var deleteFails = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'writeToken':
            nativeToken = (call.arguments as Map)['token'] as String;
            return true;
          case 'readToken':
            return nativeToken;
          case 'deleteToken':
            if (deleteFails) {
              throw PlatformException(code: 'SECURE_STORAGE_ERROR');
            }
            nativeToken = null;
            return true;
        }
        return null;
      });
      await AuthStorage.saveToken('synthetic-a');
      deleteFails = true;
      await SessionData.signOut();
      expect(nativeToken, 'synthetic-a');
      deleteFails = false;
      expect(await AuthStorage.getToken(), isNull);
      await AuthStorage.saveToken('synthetic-b');
      expect(await AuthStorage.getToken(), 'synthetic-b');
    },
  );
  test('P2.3 logout wins against an in-flight native token write', () async {
    final entered = Completer<void>();
    final gate = Completer<void>();
    String? nativeToken;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'writeToken') {
        entered.complete();
        await gate.future;
        nativeToken = (call.arguments as Map)['token'] as String;
        return true;
      }
      if (call.method == 'deleteToken') {
        nativeToken = null;
        return true;
      }
      if (call.method == 'readToken') return nativeToken;
      return null;
    });
    final saving = AuthStorage.saveToken('synthetic-a');
    await entered.future;
    final failedSave = expectLater(saving, throwsStateError);
    final clearing = AuthStorage.clear();
    gate.complete();
    await failedSave;
    await clearing;
    expect(await AuthStorage.getToken(), isNull);
    expect(nativeToken, isNull);
  });
  test(
    'P2.3 late login response after logout cannot recreate a session',
    () async {
      final entered = Completer<void>();
      final gate = Completer<http.Response>();
      final client = MockClient((_) {
        entered.complete();
        return gate.future;
      });
      await http.runWithClient(() async {
        final login = ApiService.login(
          email: 'qa@test.invalid',
          password: 'synthetic',
        );
        await entered.future;
        await SessionData.signOut();
        gate.complete(
          http.Response(
            jsonEncode({
              'success': true,
              'token': 'synthetic-late',
              'user': {'id_user': 1, 'nama': 'Synthetic'},
            }),
            200,
          ),
        );
        expect((await login)['success'], false);
        expect(AuthStorage.cachedToken, isNull);
        expect(AuthStorage.currentUser.value, isNull);
      }, () => client);
    },
  );
}
