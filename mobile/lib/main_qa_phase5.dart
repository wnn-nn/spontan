import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'core/constants/api_constants.dart';
import 'main.dart' as application;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final package = await const MethodChannel(
    'com.spontan.spontan/secure_auth_storage',
  ).invokeMethod<String>('applicationId');
  if (kReleaseMode || package != 'com.spontan.spontan.phase5qa') {
    throw StateError('Phase 5 QA requires its isolated debug applicationId.');
  }
  await ApiConstants.setBaseUrl('http://127.0.0.1:5059/api');
  await application.bootstrap(initializeMessaging: false);
}
