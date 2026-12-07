import '../core/services/api_service.dart';
import '../core/services/auth_storage.dart';
import '../models/kebutuhan_model.dart';

/// Repository in-memory untuk mengelola data [KebutuhanModel].
///
/// Seluruh data disimpan sementara menggunakan [List] di memori.
/// Kebutuhan dari satu event tidak akan tercampur dengan event lain
/// karena setiap operasi membaca/menulis berdasarkan [eventId].
///
/// Semua fungsi mengembalikan [Future] agar konsisten dengan pola
/// asynchronous project dan mudah digantikan implementasi backend di kemudian hari.
class KebutuhanRepository {
  /// Singleton instance agar satu List digunakan di seluruh aplikasi.
  static final KebutuhanRepository _instance = KebutuhanRepository._internal();

  factory KebutuhanRepository() => _instance;

  KebutuhanRepository._internal();

  /// Penyimpanan in-memory seluruh kebutuhan.
  final List<KebutuhanModel> _items = [];

  /// Menandai event yang sudah pernah di-seed data demo agar item yang dihapus tidak muncul kembali.
  final Set<String> _seededEventIds = {};

  int _sessionRevision = 0;

  void resetSession() {
    _sessionRevision++;
    _items.clear();
    _seededEventIds.clear();
  }


  /// Mengisi data awal demo satu kali untuk [eventId] jika belum pernah di-seed.
  Future<void> seedDemoIfNeeded(
    String eventId,
    List<KebutuhanModel> defaults,
  ) async {
    if (_seededEventIds.contains(eventId)) return;
    _seededEventIds.add(eventId);
    final existing = _items.where((k) => k.eventId == eventId).toList();
    if (existing.isEmpty) {
      _items.addAll(defaults);
    }
  }

  // ── Read ───────────────────────────────────────────────────────────────────

  /// Mengambil semua kebutuhan yang terkait dengan [eventId] tertentu.
  ///
  /// Jika [apiFetcher] disediakan atau user sudah login dan backend tersedia,
  /// mencoba sinkronisasi dari API dengan fallback aman ke memori lokal (NFR-06).
  Future<List<KebutuhanModel>> getByEvent(
    String eventId, {
    Future<List<KebutuhanModel>> Function(String eventId)? apiFetcher,
  }) async {
    final revision = _sessionRevision;
    final token = apiFetcher == null ? AuthStorage.cachedToken : 'injected';

    if (apiFetcher != null || (token != null && token.isNotEmpty)) {
      try {
        final remote = await (apiFetcher != null
            ? apiFetcher(eventId)
            : ApiService.getKebutuhanByEvent(eventId));
        if (revision != _sessionRevision) return [];
        _items.removeWhere((k) => k.eventId == eventId);
        _items.addAll(remote);
      } catch (_) {
        // Fallback aman ke penyimpanan lokal jika backend belum aktif
      }
    }

    return _items.where((k) => k.eventId == eventId).toList();
  }

  bool get _hasAuthToken {
    final token = AuthStorage.cachedToken;
    return token != null && token.isNotEmpty;
  }

  bool _isServerId(String id) => int.tryParse(id.trim()) != null;

  // ── Create ─────────────────────────────────────────────────────────────────

  /// Menambahkan [kebutuhan] baru ke repository dan menyinkronkannya ke API bila login.
  Future<void> add(KebutuhanModel kebutuhan) async {
    KebutuhanModel toStore = kebutuhan;
    if (_hasAuthToken && _isServerId(kebutuhan.eventId)) {
      try {
        toStore = await ApiService.createKebutuhan(kebutuhan);
      } catch (_) {
        // Fallback aman ke memori lokal bila backend offline
      }
    }
    _items.add(toStore);
  }

  // ── Update ─────────────────────────────────────────────────────────────────

  /// Memperbarui kebutuhan yang sudah ada berdasarkan [kebutuhan.id].
  ///
  /// Melempar [ArgumentError] jika kebutuhan dengan ID tersebut tidak ditemukan.
  Future<void> update(KebutuhanModel kebutuhan) async {
    final index = _items.indexWhere((k) => k.id == kebutuhan.id);
    if (index == -1) {
      throw ArgumentError('Kebutuhan dengan id "${kebutuhan.id}" tidak ditemukan.');
    }
    KebutuhanModel updated = kebutuhan;
    if (_hasAuthToken && _isServerId(kebutuhan.id)) {
      try {
        updated = await ApiService.updateKebutuhan(kebutuhan);
      } catch (_) {
        // Pertahankan pembaruan lokal bila backend offline
      }
    }
    _items[index] = updated;
  }

  // ── Delete ─────────────────────────────────────────────────────────────────

  /// Menghapus kebutuhan berdasarkan [id].
  ///
  /// Tidak melakukan apa-apa jika ID tidak ditemukan (idempotent).
  Future<void> delete(String id) async {
    if (_hasAuthToken && _isServerId(id)) {
      try {
        await ApiService.deleteKebutuhan(id);
      } catch (_) {
        // Tetap hapus dari cache lokal bila backend offline
      }
    }
    _items.removeWhere((k) => k.id == id);
  }
}
