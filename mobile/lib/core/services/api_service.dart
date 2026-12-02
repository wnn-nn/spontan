import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../constants/api_constants.dart';
import '../../models/event_model.dart';
import '../../models/kebutuhan_model.dart';
import '../../models/proposal_model.dart';
import '../../models/reference_data_model.dart';
import '../../models/user_model.dart';
import 'auth_storage.dart';

class ApiService {
  static const Duration _timeout = Duration(seconds: 8);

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
      final encodedBody = body != null ? jsonEncode(body) : null;

      late http.Response response;
      switch (method) {
        case 'GET':
          response = await httpClient.get(url, headers: headers).timeout(_timeout);
          break;
        case 'POST':
          response = await httpClient
              .post(url, headers: headers, body: encodedBody)
              .timeout(_timeout);
          break;
        case 'PUT':
          response = await httpClient
              .put(url, headers: headers, body: encodedBody)
              .timeout(_timeout);
          break;
        case 'PATCH':
          response = await httpClient
              .patch(url, headers: headers, body: encodedBody)
              .timeout(_timeout);
          break;
        case 'DELETE':
          response =
              await httpClient.delete(url, headers: headers).timeout(_timeout);
          break;
        default:
          throw UnsupportedError('HTTP method $method tidak didukung.');
      }

      if (response.statusCode == 401) {
        throw Exception('Sesi login telah berakhir. Silakan login kembali.');
      }

      final decoded = response.body.isNotEmpty
          ? jsonDecode(response.body) as Map<String, dynamic>
          : <String, dynamic>{};

      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          decoded['success'] != false) {
        return decoded['data'];
      }
      throw Exception(decoded['message'] ?? 'Permintaan ke server gagal.');
    } on SocketException {
      throw Exception(
        'Server backend tidak dapat dihubungi (${ApiConstants.baseUrl}).',
      );
    } on TimeoutException {
      throw Exception(
        'Koneksi timeout ke server backend (${ApiConstants.baseUrl}).',
      );
    } catch (e) {
      throw Exception(e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (shouldCloseClient) {
        httpClient.close();
      }
    }
  }

  // 1. Auth: Register
  static Future<Map<String, dynamic>> register({
    required String nama,
    required String email,
    required String password,
  }) async {
    try {
      final url = Uri.parse(ApiConstants.register);
      final headers = await _getHeaders(withAuth: false);
      final body = jsonEncode({
        'nama': nama,
        'email': email,
        'password': password,
      });

      final response = await http.post(url, headers: headers, body: body).timeout(_timeout);
      final data = jsonDecode(response.body);

      if (response.statusCode == 201 && data['success'] == true) {
        final token = data['token'] as String;
        final user = UserModel.fromJson(data['user']);
        await AuthStorage.saveToken(token);
        await AuthStorage.saveUser(user);
        return {'success': true, 'user': user, 'token': token};
      } else {
        return {
          'success': false,
          'message': data['message'] ?? 'Gagal mendaftar akun.',
        };
      }
    } on SocketException {
      return {
        'success': false,
        'message': 'Tidak dapat terhubung ke server backend (${ApiConstants.baseUrl}). Pastikan backend aktif.'
      };
    } on TimeoutException {
      return {
        'success': false,
        'message': 'Koneksi ke backend timeout (${ApiConstants.baseUrl}). Pastikan IP server benar.'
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
    try {
      final url = Uri.parse(ApiConstants.login);
      final headers = await _getHeaders(withAuth: false);
      final body = jsonEncode({
        'email': email,
        'password': password,
      });

      final response = await http.post(url, headers: headers, body: body).timeout(_timeout);
      final data = jsonDecode(response.body);

      if (response.statusCode == 200 && data['success'] == true) {
        final token = data['token'] as String;
        final user = UserModel.fromJson(data['user']);
        await AuthStorage.saveToken(token);
        await AuthStorage.saveUser(user);
        return {'success': true, 'user': user, 'token': token};
      } else {
        return {
          'success': false,
          'message': data['message'] ?? 'Email atau password salah.',
        };
      }
    } on SocketException {
      return {
        'success': false,
        'message': 'Tidak dapat terhubung ke server backend (${ApiConstants.baseUrl}). Pastikan backend aktif.'
      };
    } on TimeoutException {
      return {
        'success': false,
        'message': 'Koneksi ke backend timeout (${ApiConstants.baseUrl}). Pastikan IP server benar.'
      };
    } catch (e) {
      return {'success': false, 'message': 'Terjadi kesalahan: $e'};
    }
  }

  // 3. Reference Data: GET /api/reference-data
  static Future<ReferenceDataModel> getReferenceData() async {
    try {
      final url = Uri.parse(ApiConstants.referenceData);
      final headers = await _getHeaders(withAuth: false);

      final response = await http.get(url, headers: headers).timeout(_timeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true && data['data'] != null) {
          return ReferenceDataModel.fromJson(data['data']);
        }
      }
      throw Exception('Format data referensi dari server tidak valid.');
    } on SocketException {
      throw Exception('Gagal terhubung ke server backend (${ApiConstants.baseUrl}).');
    } on TimeoutException {
      throw Exception('Koneksi timeout ke server backend (${ApiConstants.baseUrl}).');
    } catch (e) {
      throw Exception('Gagal memuat data referensi: $e');
    }
  }

  // 4. Events: GET /api/events (My Events)
  static Future<List<EventModel>> getMyEvents() async {
    try {
      final url = Uri.parse(ApiConstants.events);
      final headers = await _getHeaders(withAuth: true);

      final response = await http.get(url, headers: headers).timeout(_timeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true && data['data'] is List) {
          return (data['data'] as List)
              .map((e) => EventModel.fromJson(e))
              .toList();
        }
      } else if (response.statusCode == 401) {
        throw Exception('Sesi login telah berakhir. Silakan login kembali.');
      }
      final data = jsonDecode(response.body);
      throw Exception(data['message'] ?? 'Gagal mengambil daftar event.');
    } on SocketException {
      throw Exception('Koneksi terputus: Server backend tidak dapat dihubungi (${ApiConstants.baseUrl}).');
    } on TimeoutException {
      throw Exception('Koneksi timeout ke server backend (${ApiConstants.baseUrl}).');
    } catch (e) {
      throw Exception(e.toString().replaceAll('Exception: ', ''));
    }
  }

  // 5. Events: POST /api/events (Create Event)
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
  }) async {
    try {
      final url = Uri.parse(ApiConstants.events);
      final headers = await _getHeaders(withAuth: true);
      final payload = <String, dynamic>{
        'judul': judul,
        'deskripsi': deskripsi,
        'kategori': kategori,
        'target_audiences': targetAudiences,
        'tanggal_mulai': tanggalMulai,
        'tanggal_selesai': tanggalSelesai,
        'lokasi': lokasi,
        'estimasi_peserta': estimasiPeserta,
      };

      if (posterEvent != null && posterEvent.trim().isNotEmpty) {
        payload['poster_event'] = posterEvent.trim();
      }

      final body = jsonEncode(payload);

      final response = await http.post(url, headers: headers, body: body).timeout(_timeout);
      final data = jsonDecode(response.body);

      if (response.statusCode == 201 && data['success'] == true) {
        return EventModel.fromJson(data['data']);
      } else {
        throw Exception(data['message'] ?? 'Gagal menyimpan event ke backend.');
      }
    } on SocketException {
      throw Exception('Gagal mengirim data: Server backend tidak dapat dijangkau (${ApiConstants.baseUrl}).');
    } on TimeoutException {
      throw Exception('Koneksi timeout ke server backend (${ApiConstants.baseUrl}).');
    } catch (e) {
      throw Exception(e.toString().replaceAll('Exception: ', ''));
    }
  }

  // 6. Events: PUT /api/events/:id (Update Event - FR-M1-03)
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
  }) async {
    try {
      final url = Uri.parse('${ApiConstants.events}/$idEvent');
      final headers = await _getHeaders(withAuth: true);
      final payload = <String, dynamic>{};
      if (judul != null) payload['judul'] = judul;
      if (deskripsi != null) payload['deskripsi'] = deskripsi;
      if (kategori != null) payload['kategori'] = kategori;
      if (targetAudiences != null) payload['target_audiences'] = targetAudiences;
      if (tanggalMulai != null) payload['tanggal_mulai'] = tanggalMulai;
      if (tanggalSelesai != null) payload['tanggal_selesai'] = tanggalSelesai;
      if (lokasi != null) payload['lokasi'] = lokasi;
      if (estimasiPeserta != null) payload['estimasi_peserta'] = estimasiPeserta;
      if (status != null) payload['status'] = status;

      final body = jsonEncode(payload);
      final response = await http.put(url, headers: headers, body: body).timeout(_timeout);
      final data = jsonDecode(response.body);

      if (response.statusCode == 200 && data['success'] == true) {
        return EventModel.fromJson(data['data']);
      } else {
        throw Exception(data['message'] ?? 'Gagal memperbarui event.');
      }
    } on SocketException {
      throw Exception('Gagal mengirim data: Server backend tidak dapat dijangkau (${ApiConstants.baseUrl}).');
    } on TimeoutException {
      throw Exception('Koneksi timeout ke server backend (${ApiConstants.baseUrl}).');
    } catch (e) {
      throw Exception(e.toString().replaceAll('Exception: ', ''));
    }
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
  static Future<void> deleteKebutuhan(
    String id, {
    http.Client? client,
  }) async {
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
    final data = await _sendModul2Request(
      method: 'POST',
      urlString: ApiConstants.proposals,
      body: proposal.toJson(),
      client: client,
    );
    return ProposalModel.fromJson(data as Map<String, dynamic>);
  }

  // 13. Modul 2 - Proposals: PUT /api/proposals/:id
  static Future<ProposalModel> updateProposal(
    ProposalModel proposal, {
    http.Client? client,
  }) async {
    final data = await _sendModul2Request(
      method: 'PUT',
      urlString: '${ApiConstants.proposals}/${proposal.id}',
      body: proposal.toJson(),
      client: client,
    );
    return ProposalModel.fromJson(data as Map<String, dynamic>);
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
  static Future<void> deleteProposal(
    String id, {
    http.Client? client,
  }) async {
    await _sendModul2Request(
      method: 'DELETE',
      urlString: '${ApiConstants.proposals}/$id',
      client: client,
    );
  }
}
