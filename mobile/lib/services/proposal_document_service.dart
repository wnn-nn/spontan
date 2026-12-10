import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/constants/api_constants.dart';
import '../core/services/auth_storage.dart';

/// Only the managed document endpoint on this API receives the session token.
class ProposalDocumentService {
  static Future<Uint8List> download(Uri uri, {http.Client? client}) async {
    final base = Uri.parse(ApiConstants.baseUrl);
    final managed =
        uri.origin == base.origin &&
        uri.path.startsWith('${base.path}/proposal-documents/');
    final token = managed ? await AuthStorage.getToken() : null;
    final epoch = AuthStorage.sessionEpoch;
    if (managed && (token == null || token.isEmpty)) {
      throw Exception('Silakan masuk kembali untuk membaca dokumen proposal.');
    }
    final transport = client ?? http.Client();
    try {
      final request = http.Request('GET', uri);
      if (managed) {
        request.followRedirects = false;
        request.headers['Authorization'] = 'Bearer $token';
      }
      final response = await http.Response.fromStream(
        await transport.send(request).timeout(const Duration(seconds: 20)),
      ).timeout(const Duration(seconds: 20));
      if (managed &&
          !AuthStorage.isCurrentSession(epoch: epoch, token: token)) {
        throw Exception(
          'Sesi berubah. Buka dokumen dari akun yang sedang aktif.',
        );
      }
      if (managed && response.statusCode == 401) {
        AuthStorage.reportExpired(token!, epoch: epoch);
      }
      if (response.statusCode != 200) {
        throw Exception(
          'Gagal mengunduh PDF dari server (HTTP ${response.statusCode}).',
        );
      }
      return response.bodyBytes;
    } finally {
      if (client == null) transport.close();
    }
  }
}
