import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../constants/api_constants.dart';
import '../../models/event_model.dart';
import '../../models/kebutuhan_model.dart';
import '../../models/proposal_model.dart';
import '../../models/sponsor_tersimpan_model.dart';
import '../../models/reference_data_model.dart';
import '../../models/user_model.dart';
import 'auth_storage.dart';
import '../../services/notification_service.dart';
import 'event_cache_scope.dart';

class ApiFailure implements Exception {
  final String message;
  final int? statusCode;
  final bool isStaleSession;

  const ApiFailure(
    this.message, {
    this.statusCode,
    this.isStaleSession = false,
  });

  @override
  String toString() => message;
}

class ApiService {
  static Duration get _requestTimeout =>
      ApiConstants.isLocalUrl(ApiConstants.baseUrl)
          ? const Duration(seconds: 8)
          : const Duration(seconds: 30);

  static String get _serverSleepMessage {
    final baseRoot = ApiConstants.baseUrl.replaceFirst(RegExp(r'/api/?$'), '');
    return 'Server backend sedang mode tidur (503). Buka $baseRoot/api/health di browser atau tekan Start di hosting, tunggu 1-2 menit lalu coba lagi.';
  }

  static Map<String, dynamic> _decodeJsonObjectOrThrow(http.Response response) {
    final trimmed = response.body.trimLeft();
    final isWakeOrGatewayHtml =
        response.headers['x-wake-page'] == 'true' ||
        ((response.statusCode == 502 ||
                response.statusCode == 503 ||
                response.statusCode == 504) &&
            (trimmed.isEmpty || trimmed.startsWith('<')));
    if (isWakeOrGatewayHtml) {
      throw ApiFailure(_serverSleepMessage, statusCode: response.statusCode);
    }
    if (response.statusCode == 503) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> &&
            decoded['message'] is String &&
            (decoded['message'] as String).trim().isNotEmpty) {
          throw ApiFailure(
            (decoded['message'] as String).trim(),
            statusCode: 503,
          );
        }
      } on ApiFailure {
        rethrow;
      } catch (_) {}
      throw ApiFailure(_serverSleepMessage, statusCode: 503);
    }
    if (response.body.isEmpty) {
      return <String, dynamic>{};
    }
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    throw const FormatException('Response body is not a JSON object');
  }

  static Future<void> _persistAuth(String token, UserModel user) async {
    await AuthStorage.saveToken(token);
    final epoch = AuthStorage.sessionEpoch;
    if (!AuthStorage.isCurrentSession(epoch: epoch, token: token)) {
      throw StateError('Sesi telah berganti. Silakan masuk kembali.');
    }
    try {
      await AuthStorage.saveUser(user);
    } catch (_) {
      if (AuthStorage.isCurrentSession(epoch: epoch, token: token)) {
        await AuthStorage.clear();
      }
      rethrow;
    }
    if (!AuthStorage.isCurrentSession(epoch: epoch, token: token)) {
      throw StateError('Sesi telah berganti. Silakan masuk kembali.');
    }
  }

  // Helper Headers dengan Bearer Token
  static Future<Map<String, String>> _getHeaders({bool withAuth = true}) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (withAuth) {
      try {
        final token = await AuthStorage.getToken();
        if (token != null && token.isNotEmpty) {
          headers['Authorization'] = 'Bearer $token';
        }
      } catch (_) {
        // Abaikan jika SharedPreferences belum diinisialisasi di lingkungan test
      }
    }
    return headers;
  }

  /// Helper terpadu untuk request REST API Modul 2 (mengurangi duplikasi error handling).
  static Future<dynamic> _sendModul2Request({
    required String method,
    required String urlString,
    Map<String, dynamic>? body,
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;
    try {
      final url = Uri.parse(urlString);
      final headers = await _getHeaders(withAuth: true);
      final requestToken = AuthStorage.cachedToken;
      final requestEpoch = AuthStorage.sessionEpoch;
      final encodedBody = body != null ? jsonEncode(body) : null;

      late http.Response response;
      switch (method) {
        case 'GET':
          response = await httpClient
              .get(url, headers: headers)
              .timeout(_requestTimeout);
          break;
        case 'POST':
          response = await httpClient
              .post(url, headers: headers, body: encodedBody)
              .timeout(_requestTimeout);
          break;
        case 'PUT':
          response = await httpClient
              .put(url, headers: headers, body: encodedBody)
              .timeout(_requestTimeout);
          break;
        case 'PATCH':
          response = await httpClient
              .patch(url, headers: headers, body: encodedBody)
              .timeout(_requestTimeout);
          break;
        case 'DELETE':
          response = await httpClient
              .delete(url, headers: headers)
              .timeout(_requestTimeout);
          break;
        default:
          throw UnsupportedError('HTTP method $method tidak didukung.');
      }

      if (AuthStorage.sessionEpoch != requestEpoch ||
          AuthStorage.cachedToken != requestToken) {
        throw const ApiFailure(
          'Sesi telah berganti, respons lama diabaikan.',
          isStaleSession: true,
        );
      }

      if (response.statusCode == 401) {
        if (requestToken != null) {
          AuthStorage.reportExpired(requestToken, epoch: requestEpoch);
        }
        throw const ApiFailure(
          'Sesi telah berakhir. Silakan masuk kembali.',
          statusCode: 401,
        );
      }

      final decoded = _decodeJsonObjectOrThrow(response);

      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          decoded['success'] != false) {
        return decoded['data'];
      }
      throw ApiFailure(
        decoded['message']?.toString() ?? 'Permintaan ke server gagal.',
        statusCode: response.statusCode,
      );
    } on ApiFailure {
      rethrow;
    } on http.ClientException {
      throw const ApiFailure(
        'Server tidak dapat dihubungi. Periksa koneksi Anda.',
      );
    } on SocketException {
      throw const ApiFailure(
        'Server tidak dapat dihubungi. Periksa koneksi Anda.',
      );
    } on TimeoutException {
      throw const ApiFailure('Waktu koneksi habis. Silakan coba lagi.');
    } on FormatException {
      throw const ApiFailure('Respons server tidak valid.');
    } finally {
      if (shouldCloseClient) {
        httpClient.close();
      }
    }
  }

  /// Mengirim proposal dengan multipart file PDF bila file lokal tersedia, atau JSON biasa.
  static Future<ProposalModel> _sendProposalWithOptionalFile({
    required String method,
    required String urlString,
    required ProposalModel proposal,
    http.Client? client,
  }) async {
    final docPath = proposal.fileDokumen?.trim();
    final hasLocalPdf =
        client == null &&
        docPath != null &&
        docPath.toLowerCase().endsWith('.pdf') &&
        File(docPath).existsSync();

    if (!hasLocalPdf) {
      final data = await _sendModul2Request(
        method: method,
        urlString: urlString,
        body: proposal.toJson(),
        client: client,
      );
      return ProposalModel.fromJson(data as Map<String, dynamic>);
    }

    final httpClient = http.Client();
    try {
      final headers = await _getHeaders(withAuth: true);
      final requestToken = AuthStorage.cachedToken;
      final requestEpoch = AuthStorage.sessionEpoch;
      headers.remove('Content-Type');
      final request = http.MultipartRequest(method, Uri.parse(urlString))
        ..headers.addAll(headers)
        ..fields['event_id'] = proposal.eventId
        ..fields['sponsor_id'] = proposal.sponsorId
        ..fields['isi_proposal'] = proposal.isiProposal
        ..fields['status'] = proposal.status;
      if (proposal.sponsorName != null) {
        request.fields['sponsor_name'] = proposal.sponsorName!;
      }
      if (proposal.eventName != null) {
        request.fields['event_name'] = proposal.eventName!;
      }
      if (proposal.jenisKebutuhan != null) {
        request.fields['jenis_kebutuhan'] = proposal.jenisKebutuhan!;
      }
      request.files.add(
        await http.MultipartFile.fromPath('proposal_file', docPath),
      );

      final response = await http.Response.fromStream(
        await httpClient.send(request),
      ).timeout(const Duration(seconds: 60));

      if (AuthStorage.sessionEpoch != requestEpoch ||
          AuthStorage.cachedToken != requestToken) {
        throw const ApiFailure(
          'Sesi telah berganti, respons lama diabaikan.',
          isStaleSession: true,
        );
      }

      if (response.statusCode == 401) {
        if (requestToken != null) {
          AuthStorage.reportExpired(requestToken, epoch: requestEpoch);
        }
        throw const ApiFailure(
          'Sesi telah berakhir. Silakan masuk kembali.',
          statusCode: 401,
        );
      }

      final decoded = _decodeJsonObjectOrThrow(response);
      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          decoded['success'] == true) {
        return ProposalModel.fromJson(decoded['data'] as Map<String, dynamic>);
      }
      throw ApiFailure(
        decoded['message']?.toString() ?? 'Gagal mengunggah proposal.',
        statusCode: response.statusCode,
      );
    } on ApiFailure {
      rethrow;
    } on http.ClientException {
      throw const ApiFailure(
        'Server tidak dapat dihubungi. Periksa koneksi Anda.',
      );
    } on SocketException {
      throw const ApiFailure(
        'Server tidak dapat dihubungi. Periksa koneksi Anda.',
      );
    } on TimeoutException {
      throw const ApiFailure('Waktu koneksi habis. Silakan coba lagi.');
    } on FormatException {
      throw const ApiFailure('Respons server tidak valid.');
    } finally {
      httpClient.close();
    }
  }

  // 1. Auth: Register
  static Future<Map<String, dynamic>> register({
    required String nama,
    required String email,
    required String password,
    String? confirmPassword,
    String? nim,
    String? programStudi,
  }) async {
    final authEpoch = AuthStorage.sessionEpoch;
    try {
      final url = Uri.parse(ApiConstants.register);
      final headers = await _getHeaders(withAuth: false);
      final payload = <String, dynamic>{
        'nama': nama.trim(),
        'email': email.trim().toLowerCase(),
        'password': password,
      };
      if (confirmPassword != null) {
        payload['confirm_password'] = confirmPassword;
      }
      if (nim != null && nim.trim().isNotEmpty) {
        payload['nim'] = nim.trim();
      }
      if (programStudi != null && programStudi.trim().isNotEmpty) {
        payload['program_studi'] = programStudi.trim();
      }
      final body = jsonEncode(payload);

      final response = await http
          .post(url, headers: headers, body: body)
          .timeout(_requestTimeout);
      final data = _decodeJsonObjectOrThrow(response);

      if (response.statusCode == 201 && data['success'] == true) {
        if (authEpoch != AuthStorage.sessionEpoch) {
          return {
            'success': false,
            'message': 'Sesi telah berganti. Silakan masuk kembali.',
          };
        }
        final token = data['token'] as String;
        final user = UserModel.fromJson(data['user'] as Map<String, dynamic>);
        await _persistAuth(token, user);
        return {'success': true, 'user': user, 'token': token};
      } else {
        return {
          'success': false,
          'statusCode': response.statusCode,
          'message': data['message'] ?? 'Gagal mendaftar akun.',
        };
      }
    } on ApiFailure catch (e) {
      return {
        'success': false,
        'statusCode': e.statusCode,
        'message': e.message,
      };
    } on FormatException {
      return {
        'success': false,
        'message': 'Respons server tidak valid (${ApiConstants.baseUrl}).',
      };
    } on http.ClientException {
      return {
        'success': false,
        'message':
            'Tidak dapat terhubung ke server backend (${ApiConstants.baseUrl}). Pastikan backend aktif dan periksa Pengaturan Server.',
      };
    } on SocketException {
      return {
        'success': false,
        'message':
            'Tidak dapat terhubung ke server backend (${ApiConstants.baseUrl}). Pastikan backend aktif.',
      };
    } on TimeoutException {
      return {
        'success': false,
        'message':
            'Koneksi ke backend timeout (${ApiConstants.baseUrl}). Pastikan IP server benar.',
      };
    } catch (e) {
      return {'success': false, 'message': 'Terjadi kesalahan: $e'};
    }
  }

  // 2. Auth: Login
  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final authEpoch = AuthStorage.sessionEpoch;
    try {
      final url = Uri.parse(ApiConstants.login);
      final headers = await _getHeaders(withAuth: false);
      final body = jsonEncode({'email': email, 'password': password});

      final response = await http
          .post(url, headers: headers, body: body)
          .timeout(_requestTimeout);
      final data = _decodeJsonObjectOrThrow(response);

      if (response.statusCode == 200 && data['success'] == true) {
        if (authEpoch != AuthStorage.sessionEpoch) {
          return {
            'success': false,
            'message': 'Sesi telah berganti. Silakan masuk kembali.',
          };
        }
        final token = data['token'] as String;
        final user = UserModel.fromJson(data['user']);
        await _persistAuth(token, user);
        return {'success': true, 'user': user, 'token': token};
      } else {
        return {
          'success': false,
          'message': data['message'] ?? 'Email atau password salah.',
        };
      }
    } on ApiFailure catch (e) {
      return {'success': false, 'message': e.message};
    } on FormatException {
      return {
        'success': false,
        'message': 'Respons server tidak valid (${ApiConstants.baseUrl}).',
      };
    } on http.ClientException {
      return {
        'success': false,
        'message':
            'Tidak dapat terhubung ke server backend (${ApiConstants.baseUrl}). Pastikan backend aktif dan periksa Pengaturan Server.',
      };
    } on SocketException {
      return {
        'success': false,
        'message':
            'Tidak dapat terhubung ke server backend (${ApiConstants.baseUrl}). Pastikan backend aktif.',
      };
    } on TimeoutException {
      return {
        'success': false,
        'message':
            'Koneksi ke backend timeout (${ApiConstants.baseUrl}). Pastikan IP server benar.',
      };
    } catch (e) {
      return {'success': false, 'message': 'Terjadi kesalahan: $e'};
    }
  }

  static Future<Map<String, dynamic>> _send(
    Future<http.Response> Function(Map<String, String>) request, {
    bool withAuth = true,
    bool notifyOnUnauthorized = true,
    Duration? timeout,
  }) async {
    final headers = await _getHeaders(withAuth: withAuth);
    final requestToken = AuthStorage.cachedToken;
    final requestEpoch = AuthStorage.sessionEpoch;
    try {
      final response = await request(headers).timeout(timeout ?? _requestTimeout);
      if (withAuth &&
          (AuthStorage.sessionEpoch != requestEpoch ||
              AuthStorage.cachedToken != requestToken)) {
        throw const ApiFailure(
          'Sesi telah berganti, respons lama diabaikan.',
          isStaleSession: true,
        );
      }
      if (response.statusCode == 401) {
        if (withAuth && notifyOnUnauthorized && requestToken != null) {
          AuthStorage.reportExpired(requestToken, epoch: requestEpoch);
        }
        throw const ApiFailure(
          'Sesi telah berakhir. Silakan masuk kembali.',
          statusCode: 401,
        );
      }

      final decoded = _decodeJsonObjectOrThrow(response);
      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          decoded['success'] == true) {
        return decoded;
      }
      final message = decoded['message'];
      if (message is String) {
        throw ApiFailure(message, statusCode: response.statusCode);
      }
      throw ApiFailure(
        'Respons server tidak valid.',
        statusCode: response.statusCode,
      );
    } on ApiFailure {
      rethrow;
    } on TimeoutException {
      throw const ApiFailure('Waktu koneksi habis. Silakan coba lagi.');
    } on http.ClientException {
      throw const ApiFailure(
        'Server tidak dapat dihubungi. Periksa koneksi Anda.',
      );
    } on SocketException {
      throw const ApiFailure(
        'Server tidak dapat dihubungi. Periksa koneksi Anda.',
      );
    } on FormatException {
      throw const ApiFailure('Respons server tidak valid.');
    }
  }

  static Future<UserModel> getMe() async {
    final data = await _send(
      (headers) => http.get(Uri.parse(ApiConstants.me), headers: headers),
      notifyOnUnauthorized: false,
    );
    return UserModel.fromJson(data['user'] as Map<String, dynamic>);
  }

  static Future<ReferenceDataModel> getReferenceData() async {
    final result = await _send(
      (headers) =>
          http.get(Uri.parse(ApiConstants.referenceData), headers: headers),
      withAuth: false,
    );
    return ReferenceDataModel.fromJson(result['data'] as Map<String, dynamic>);
  }

  static Future<List<EventModel>> getMyEvents() async {
    final data = await _send(
      (headers) => http.get(Uri.parse(ApiConstants.events), headers: headers),
    );
    return [
      for (final item in data['data'] as List)
        EventModel.fromJson(item as Map<String, dynamic>),
    ];
  }

  static Future<EventModel> getEvent(int id) async {
    final data = await _send(
      (headers) =>
          http.get(Uri.parse('${ApiConstants.events}/$id'), headers: headers),
    );
    return EventModel.fromJson(data['data'] as Map<String, dynamic>);
  }

  static Future<EventModel> createEvent({
    required String judul,
    required String deskripsi,
    required String kategori,
    required List<String> targetAudiences,
    required String tanggalMulai,
    required String tanggalSelesai,
    required String lokasi,
    required int estimasiPeserta,
    String? posterEvent,
    ({Uint8List bytes, String name})? posterPhoto,
  }) async {
    final url = Uri.parse(ApiConstants.events);
    final fields = {
      'judul': judul,
      'deskripsi': deskripsi,
      'kategori': kategori,
      'tanggal_mulai': tanggalMulai,
      'tanggal_selesai': tanggalSelesai,
      'lokasi': lokasi,
    };
    if (posterPhoto == null) {
      final data = await _send(
        (headers) => http.post(
          url,
          headers: headers,
          body: jsonEncode({
            ...fields,
            'target_audiences': targetAudiences,
            'estimasi_peserta': estimasiPeserta,
            if (posterEvent != null && posterEvent.trim().isNotEmpty)
              'poster_event': posterEvent.trim(),
          }),
        ),
      );
      return _confirmedEvent(data['data'] as Map<String, dynamic>);
    }

    final client = http.Client();
    late final Map<String, dynamic> data;
    try {
      data = await _send((headers) async {
        headers.remove('Content-Type');
        final request = http.MultipartRequest('POST', url)
          ..headers.addAll(headers)
          ..fields.addAll(fields)
          ..fields['target_audiences'] = jsonEncode(targetAudiences)
          ..fields['estimasi_peserta'] = estimasiPeserta.toString()
          ..files.add(
            http.MultipartFile.fromBytes(
              'poster_file',
              posterPhoto.bytes,
              filename: posterPhoto.name,
            ),
          );
        return http.Response.fromStream(await client.send(request));
      }, timeout: const Duration(seconds: 60));
    } finally {
      client.close();
    }
    return _confirmedEvent(data['data'] as Map<String, dynamic>);
  }

  static Future<EventModel> updateEvent({
    required int idEvent,
    String? judul,
    String? deskripsi,
    String? kategori,
    List<String>? targetAudiences,
    String? tanggalMulai,
    String? tanggalSelesai,
    String? lokasi,
    int? estimasiPeserta,
    String? status,
    String? posterEvent,
    bool removePoster = false,
    ({Uint8List bytes, String name})? posterPhoto,
  }) async {
    if ((removePoster && (posterPhoto != null || posterEvent != null)) ||
        (posterPhoto != null && posterEvent != null)) {
      throw const ApiFailure('Pilih satu perubahan poster.');
    }
    final payload = <String, dynamic>{
      'judul': ?judul,
      'deskripsi': ?deskripsi,
      'kategori': ?kategori,
      'target_audiences': ?targetAudiences,
      'tanggal_mulai': ?tanggalMulai,
      'tanggal_selesai': ?tanggalSelesai,
      'lokasi': ?lokasi,
      'estimasi_peserta': ?estimasiPeserta,
      'status': ?status,
      if (removePoster) 'poster_event': null,
      if (posterEvent != null) 'poster_event': posterEvent.trim(),
    };
    if (posterPhoto != null) {
      final client = http.Client();
      try {
        final data = await _send((headers) async {
          headers.remove('Content-Type');
          final request = http.MultipartRequest(
            'PUT',
            Uri.parse('${ApiConstants.events}/$idEvent'),
          )..headers.addAll(headers);
          for (final entry in payload.entries) {
            request.fields[entry.key] = entry.value is List
                ? jsonEncode(entry.value)
                : entry.value.toString();
          }
          request.files.add(
            http.MultipartFile.fromBytes(
              'poster_file',
              posterPhoto.bytes,
              filename: posterPhoto.name,
            ),
          );
          return http.Response.fromStream(await client.send(request));
        }, timeout: const Duration(seconds: 60));
        return await _confirmedEvent(data['data'] as Map<String, dynamic>);
      } finally {
        client.close();
      }
    }
    final data = await _send(
      (headers) => http.put(
        Uri.parse('${ApiConstants.events}/$idEvent'),
        headers: headers,
        body: jsonEncode(payload),
      ),
    );
    return _confirmedEvent(data['data'] as Map<String, dynamic>);
  }

  static Future<EventModel> _confirmedEvent(Map<String, dynamic> data) async {
    final event = EventModel.fromJson(data);
    await NotificationService.instance.onEventsConfirmed([
      event,
    ], completeSnapshot: false);
    return event;
  }

  static Future<String> deleteEvent(int id) async {
    final response = await _send(
      (headers) => http.delete(
        Uri.parse('${ApiConstants.events}/$id'),
        headers: headers,
      ),
    );
    final data = response['data'];
    final disposition =
        data is Map<String, dynamic> &&
            data['disposition']?.toString() == 'archived'
        ? 'archived'
        : 'deleted';
    EventCacheScope.deleted('$id');
    await NotificationService.instance.onEventDeleted(id);
    return disposition;
  }

  // 7. Modul 2 - Kebutuhan Sponsorship: GET /api/kebutuhan?id_event=...
  static Future<List<KebutuhanModel>> getKebutuhanByEvent(
    String eventId, {
    http.Client? client,
  }) async {
    final data = await _sendModul2Request(
      method: 'GET',
      urlString: '${ApiConstants.kebutuhan}?id_event=$eventId',
      client: client,
    );
    if (data is List) {
      return data
          .map((item) => KebutuhanModel.fromJson(item as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  // 8. Modul 2 - Kebutuhan Sponsorship: POST /api/kebutuhan
  static Future<KebutuhanModel> createKebutuhan(
    KebutuhanModel kebutuhan, {
    http.Client? client,
  }) async {
    final data = await _sendModul2Request(
      method: 'POST',
      urlString: ApiConstants.kebutuhan,
      body: kebutuhan.toJson(),
      client: client,
    );
    return KebutuhanModel.fromJson(data as Map<String, dynamic>);
  }

  // 9. Modul 2 - Kebutuhan Sponsorship: PUT /api/kebutuhan/:id
  static Future<KebutuhanModel> updateKebutuhan(
    KebutuhanModel kebutuhan, {
    http.Client? client,
  }) async {
    final data = await _sendModul2Request(
      method: 'PUT',
      urlString: '${ApiConstants.kebutuhan}/${kebutuhan.id}',
      body: kebutuhan.toJson(),
      client: client,
    );
    return KebutuhanModel.fromJson(data as Map<String, dynamic>);
  }

  // 10. Modul 2 - Kebutuhan Sponsorship: DELETE /api/kebutuhan/:id
  static Future<void> deleteKebutuhan(String id, {http.Client? client}) async {
    await _sendModul2Request(
      method: 'DELETE',
      urlString: '${ApiConstants.kebutuhan}/$id',
      client: client,
    );
  }

  // 11. Modul 2 - Proposals: GET /api/proposals
  static Future<List<ProposalModel>> getProposals({http.Client? client}) async {
    final data = await _sendModul2Request(
      method: 'GET',
      urlString: ApiConstants.proposals,
      client: client,
    );
    if (data is List) {
      return data
          .map((item) => ProposalModel.fromJson(item as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  // 12. Modul 2 - Proposals: POST /api/proposals
  static Future<ProposalModel> createProposal(
    ProposalModel proposal, {
    http.Client? client,
  }) async {
    return _sendProposalWithOptionalFile(
      method: 'POST',
      urlString: ApiConstants.proposals,
      proposal: proposal,
      client: client,
    );
  }

  // 13. Modul 2 - Proposals: PUT /api/proposals/:id
  static Future<ProposalModel> updateProposal(
    ProposalModel proposal, {
    http.Client? client,
  }) async {
    return _sendProposalWithOptionalFile(
      method: 'PUT',
      urlString: '${ApiConstants.proposals}/${proposal.id}',
      proposal: proposal,
      client: client,
    );
  }

  // 14. Modul 2 - Proposals: PATCH /api/proposals/:id/submit
  static Future<ProposalModel> submitProposal(
    String id, {
    http.Client? client,
  }) async {
    final data = await _sendModul2Request(
      method: 'PATCH',
      urlString: '${ApiConstants.proposals}/$id/submit',
      client: client,
    );
    return ProposalModel.fromJson(data as Map<String, dynamic>);
  }

  // 15. Modul 2 & 3 - Proposals: PATCH /api/proposals/:id/cancel
  static Future<ProposalModel> cancelProposal(
    String id,
    String alasanPembatalan, {
    http.Client? client,
  }) async {
    final data = await _sendModul2Request(
      method: 'PATCH',
      urlString: '${ApiConstants.proposals}/$id/cancel',
      body: {'alasan_pembatalan': alasanPembatalan},
      client: client,
    );
    return ProposalModel.fromJson(data as Map<String, dynamic>);
  }

  // 16. Modul 2 - Proposals: DELETE /api/proposals/:id
  static Future<void> deleteProposal(String id, {http.Client? client}) async {
    await _sendModul2Request(
      method: 'DELETE',
      urlString: '${ApiConstants.proposals}/$id',
      client: client,
    );
  }

  // 16b. Modul 3 - Saved Sponsors (Bookmark): GET /api/saved-sponsors
  static Future<List<SponsorTersimpanModel>> getSavedSponsors({
    String? eventId,
    http.Client? client,
  }) async {
    final trimmedEventId = eventId?.trim();
    final url = (trimmedEventId != null && trimmedEventId.isNotEmpty)
        ? '${ApiConstants.savedSponsors}?id_event=${Uri.encodeQueryComponent(trimmedEventId)}'
        : ApiConstants.savedSponsors;
    final data = await _sendModul2Request(
      method: 'GET',
      urlString: url,
      client: client,
    );
    final list = (data as List<dynamic>? ?? const []);
    return list
        .map((item) => SponsorTersimpanModel.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  // 16c. Modul 3 - Saved Sponsors (Bookmark): POST /api/saved-sponsors
  static Future<SponsorTersimpanModel> createSavedSponsor({
    required String eventId,
    required String sponsorId,
    String? catatan,
    http.Client? client,
  }) async {
    final trimmedNote = catatan?.trim();
    final data = await _sendModul2Request(
      method: 'POST',
      urlString: ApiConstants.savedSponsors,
      body: {
        'id_event': eventId,
        'id_sponsor': sponsorId,
        'catatan': (trimmedNote == null || trimmedNote.isEmpty)
            ? null
            : trimmedNote,
      },
      client: client,
    );
    return SponsorTersimpanModel.fromJson(data as Map<String, dynamic>);
  }

  // 16d. Modul 3 - Saved Sponsors (Bookmark): PATCH /api/saved-sponsors/:id/note
  static Future<SponsorTersimpanModel> updateSavedSponsorNote(
    String id,
    String? catatan, {
    http.Client? client,
  }) async {
    final trimmedNote = catatan?.trim();
    final data = await _sendModul2Request(
      method: 'PATCH',
      urlString: '${ApiConstants.savedSponsors}/$id/note',
      body: {
        'catatan': (trimmedNote == null || trimmedNote.isEmpty)
            ? null
            : trimmedNote,
      },
      client: client,
    );
    return SponsorTersimpanModel.fromJson(data as Map<String, dynamic>);
  }

  // 16e. Modul 3 - Saved Sponsors (Bookmark): DELETE /api/saved-sponsors/:id
  static Future<void> deleteSavedSponsor(
    String id, {
    http.Client? client,
  }) async {
    await _sendModul2Request(
      method: 'DELETE',
      urlString: '${ApiConstants.savedSponsors}/$id',
      client: client,
    );
  }

  // 17. Notifikasi FCM - POST /api/notifications/device-token
  static Future<bool> registerDeviceToken(
    String fcmToken, {
    String platform = 'android',
    http.Client? client,
  }) async {
    final trimmed = fcmToken.trim();
    if (trimmed.isEmpty) return false;
    final token = AuthStorage.cachedToken;
    if (token == null || token.isEmpty) return false;
    final requestEpoch = AuthStorage.sessionEpoch;
    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;
    try {
      final response = await httpClient
          .post(
            Uri.parse(ApiConstants.notificationDeviceToken),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'fcm_token': trimmed, 'platform': platform}),
          )
          .timeout(_requestTimeout);
      if (requestEpoch != AuthStorage.sessionEpoch) return false;
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      if (shouldCloseClient) httpClient.close();
    }
  }

  // 18. Notifikasi FCM - DELETE /api/notifications/device-token (dipanggil saat logout)
  static Future<bool> unregisterDeviceToken({
    String? fcmToken,
    String? authToken,
    http.Client? client,
  }) async {
    final jwt = authToken ?? AuthStorage.cachedToken;
    if (jwt == null || jwt.isEmpty) return false;
    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;
    try {
      final request = http.Request(
        'DELETE',
        Uri.parse(ApiConstants.notificationDeviceToken),
      );
      request.headers.addAll({
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': 'Bearer $jwt',
      });
      if (fcmToken != null && fcmToken.trim().isNotEmpty) {
        request.body = jsonEncode({'fcm_token': fcmToken.trim()});
      }
      final streamed = await httpClient
          .send(request)
          .timeout(const Duration(seconds: 2));
      return streamed.statusCode >= 200 && streamed.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      if (shouldCloseClient) httpClient.close();
    }
  }
}
