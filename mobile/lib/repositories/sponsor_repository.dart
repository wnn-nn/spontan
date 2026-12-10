import 'package:flutter/material.dart';

import '../models/sponsor_model.dart';
import '../models/sponsor_tersimpan_model.dart';
import '../core/services/api_service.dart';
import '../core/services/auth_storage.dart';
import '../core/services/event_cache_scope.dart';

/// Repository in-memory untuk master data [SponsorModel] dan bookmark [SponsorTersimpanModel] (PRD v1.1 §1.4 & §1.7, FR-M3-01).
class SponsorRepository extends ChangeNotifier {
  static final SponsorRepository _instance = SponsorRepository._internal();
  static SponsorRepository get instance => _instance;

  factory SponsorRepository() => _instance;

  SponsorRepository._internal() {
    _initDefaultSponsors();
  }

  final List<SponsorModel> _sponsors = [];
  final List<SponsorTersimpanModel> _savedSponsors = [];

  String? _activeUserId;
  int _sessionRevision = 0;
  bool _isSyncingBookmarks = false;

  /// Kontrak stub / adapter sumber bookmark eksternal untuk integrasi Modul 3 Wanda (Task P2.4 -> P5.3).
  Future<List<SponsorTersimpanModel>> Function(String userId)?
  remoteBookmarkFetcher;
  Future<SponsorTersimpanModel> Function(
    String eventId,
    String sponsorId,
    String catatan,
  )?
  remoteBookmarkCreator;
  Future<SponsorTersimpanModel> Function(String bookmarkId, String catatan)?
  remoteBookmarkNoteUpdater;
  Future<void> Function(String bookmarkId)? remoteBookmarkDeleter;

  bool get _hasAuthenticatedSession =>
      _activeUserId != null &&
      _activeUserId!.isNotEmpty &&
      (AuthStorage.cachedToken?.isNotEmpty ?? false);

  String? get activeUserId => _activeUserId;
  bool get isSyncingBookmarks => _isSyncingBookmarks;

  /// Bila ada sesi login aktif, isolasi bookmark per akun (`_activeUserId`);
  /// bila tidak ada sesi (unit test standalone Modul 3), gunakan scope `'demo'`.
  String get _effectiveOwnerId =>
      (_activeUserId != null && _activeUserId!.isNotEmpty)
      ? _activeUserId!
      : 'demo';

  int get currentSavedCount =>
      _savedSponsors.where((b) => b.idUser == _effectiveOwnerId).length;

  void reconcileEvents() {
    _sessionRevision++;
    _savedSponsors.removeWhere(
      (b) =>
          b.idUser == _effectiveOwnerId &&
          !EventCacheScope.isVisible(b.idEvent),
    );
    notifyListeners();
  }

  void setActiveUser(String? userId) {
    final normalized = (userId != null && userId.trim().isNotEmpty)
        ? userId.trim()
        : null;
    if (_activeUserId != normalized) {
      _sessionRevision++;
      _activeUserId = normalized;
      notifyListeners();
    }
  }

  Future<void> refreshSavedSponsors() async {
    final uid = _activeUserId;
    final fetcher = remoteBookmarkFetcher;
    if (uid == null || uid.isEmpty) return;
    if (fetcher == null && !_hasAuthenticatedSession) return;

    final rev = _sessionRevision;
    _isSyncingBookmarks = true;
    notifyListeners();
    try {
      final remoteItems = fetcher != null
          ? await fetcher(uid)
          : await ApiService.getSavedSponsors();
      if (rev != _sessionRevision || _activeUserId != uid) {
        _isSyncingBookmarks = false;
        return;
      }
      _savedSponsors
        ..removeWhere((b) => b.idUser == uid)
        ..addAll(
          remoteItems
              .where(
                (item) =>
                    (item.idUser.isEmpty || item.idUser == uid) &&
                    EventCacheScope.isVisible(item.idEvent),
              )
              .map(
                (item) => SponsorTersimpanModel(
                  id: item.id,
                  idUser: uid,
                  idEvent: item.idEvent,
                  idSponsor: item.idSponsor,
                  catatan: item.catatan,
                  createdAt: item.createdAt,
                ),
              ),
        );
    } catch (_) {
      // Pertahankan state bookmark akun saat ini jika stub/API gagal
    } finally {
      _isSyncingBookmarks = false;
      if (rev == _sessionRevision) {
        notifyListeners();
      }
    }
  }

  void resetSession() {
    _sessionRevision++;
    _savedSponsors.removeWhere((b) => b.idUser != 'demo');
    _activeUserId = null;
    _isSyncingBookmarks = false;
    notifyListeners();
  }

  void _initDefaultSponsors() {
    _sponsors.addAll([
      const SponsorModel(
        idSponsor: 'SPON-001',
        namaBrand: 'PT Telkom Indonesia',
        industri: 'Teknologi & Telekomunikasi',
        deskripsi: 'Perusahaan BUMN telekomunikasi terkemuka di Indonesia yang aktif mendukung inovasi digital, literasi IT, dan kegiatan kemahasiswaan nasional.',
        preferensiKategori: ['Seminar', 'Kompetisi', 'PKM'],
        preferensiTargetAudience: ['Mahasiswa', 'Pelajar (SMA/SMK)'],
        preferensiJenisSponsorship: ['Dana', 'Media Partner'],
        kontakEmail: 'csr@telkom.co.id',
        customInitials: 'TI',
        customAvatarBg: Color(0xFFEFF6FF),
        customAvatarColor: Color(0xFF2563EB),
      ),
      const SponsorModel(
        idSponsor: 'SPON-002',
        namaBrand: 'Bank Nagari',
        industri: 'Perbankan & Keuangan Daerah',
        deskripsi: 'Bank Pembangunan Daerah Sumatera Barat yang berkomitmen memajukan pendidikan, kepemudaan, dan kewirausahaan mahasiswa Universitas Andalas.',
        preferensiKategori: ['Seminar', 'Kegiatan Organisasi', 'Lainnya'],
        preferensiTargetAudience: ['Mahasiswa', 'Masyarakat Umum'],
        preferensiJenisSponsorship: ['Dana'],
        kontakEmail: 'sponsorship@banknagari.co.id',
        customInitials: 'BN',
        customAvatarBg: Color(0xFFFFF1EB),
        customAvatarColor: Color(0xFFF97316),
      ),
      const SponsorModel(
        idSponsor: 'SPON-003',
        namaBrand: 'Indofood Sukses Makmur',
        industri: 'Fast-Moving Consumer Goods (FMCG)',
        deskripsi: 'Produsen makanan dan minuman terbesar yang rutin memberikan dukungan konsumsi, goodie bag, dan produk sponsorship untuk event kampus berskala besar.',
        preferensiKategori: [
          'Seminar',
          'Kompetisi',
          'Kegiatan Organisasi',
          'Lainnya',
        ],
        preferensiTargetAudience: [
          'Mahasiswa',
          'Pelajar (SMA/SMK)',
          'Masyarakat Umum',
        ],
        preferensiJenisSponsorship: ['Barang', 'Dana'],
        kontakEmail: 'community@indofood.co.id',
        customInitials: 'IF',
        customAvatarBg: Color(0xFFE6F9F0),
        customAvatarColor: Color(0xFF10B981),
      ),
      const SponsorModel(
        idSponsor: 'SPON-004',
        namaBrand: 'Gojek Indonesia',
        industri: 'Teknologi & Transportasi On-Demand',
        deskripsi: 'Platform on-demand terdepan yang mendukung mobilitas, voucher diskon perjalanan peserta, serta dana sponsorship untuk kegiatan teknologi dan kepemudaan.',
        preferensiKategori: ['Kompetisi', 'Seminar', 'Lainnya'],
        preferensiTargetAudience: ['Mahasiswa', 'Komunitas/Profesional'],
        preferensiJenisSponsorship: ['Dana', 'Media Partner'],
        kontakEmail: 'padang@go-jek.com',
        customInitials: 'GJ',
        customAvatarBg: Color(0xFFE0F2FE),
        customAvatarColor: Color(0xFF0284C7),
      ),
      const SponsorModel(
        idSponsor: 'SPON-005',
        namaBrand: 'Shopee Indonesia',
        industri: 'E-Commerce & Digital Services',
        deskripsi: 'Platform belanja daring terpopuler yang fokus pada pemberdayaan generasi muda, sponsorship kompetisi kreatif, dan kemitraan media partner kampus.',
        preferensiKategori: ['Kompetisi', 'Seminar'],
        preferensiTargetAudience: ['Mahasiswa', 'Pelajar (SMA/SMK)'],
        preferensiJenisSponsorship: ['Media Partner', 'Dana'],
        kontakEmail: 'campus.relations@shopee.co.id',
        customInitials: 'SH',
        customAvatarBg: Color(0xFFFEF2F2),
        customAvatarColor: Color(0xFFEF4444),
      ),
      const SponsorModel(
        idSponsor: 'SPON-006',
        namaBrand: 'Paragon Technology & Innovation',
        industri: 'Beauty & FMCG (Wardah, Emina, Kahf)',
        deskripsi: 'Perusahaan kosmetik nasional yang memiliki program Paragon Goes to Campus, mendukung seminar kepemimpinan, grooming, dan festival mahasiswa.',
        preferensiKategori: ['Seminar', 'Kegiatan Organisasi'],
        preferensiTargetAudience: ['Mahasiswa', 'Komunitas/Profesional'],
        preferensiJenisSponsorship: ['Barang', 'Dana'],
        kontakEmail: 'csr@paragon-tni.com',
        customInitials: 'PT',
        customAvatarBg: Color(0xFFFDF4FF),
        customAvatarColor: Color(0xFFA855F7),
      ),
      const SponsorModel(
        idSponsor: 'SPON-007',
        namaBrand: 'Ruangguru',
        industri: 'Pendidikan & Teknologi (EdTech)',
        deskripsi: 'Perusahaan teknologi pendidikan terbesar di Indonesia yang mendukung seminar akademik, beasiswa, dan pendampingan olimpiade/kompetisi pelajar-mahasiswa.',
        preferensiKategori: ['Seminar', 'Kompetisi', 'PKM'],
        preferensiTargetAudience: ['Pelajar (SMA/SMK)', 'Mahasiswa'],
        preferensiJenisSponsorship: ['Media Partner', 'Barang'],
        kontakEmail: 'partnership@ruangguru.com',
        customInitials: 'RG',
        customAvatarBg: Color(0xFFEFF6FF),
        customAvatarColor: Color(0xFF3B82F6),
      ),
      const SponsorModel(
        idSponsor: 'SPON-008',
        namaBrand: 'PT Semen Padang',
        industri: 'Manufaktur & Material Konstruksi',
        deskripsi: 'Pabrik semen tertua di Asia Tenggara yang aktif memberikan kontribusi CSR berkelanjutan untuk kegiatan akademik, PKM, dan riset mahasiswa Universitas Andalas.',
        preferensiKategori: ['Seminar', 'PKM', 'Kegiatan Organisasi'],
        preferensiTargetAudience: ['Mahasiswa', 'Masyarakat Umum'],
        preferensiJenisSponsorship: ['Dana'],
        kontakEmail: 'humas@semenpadang.co.id',
        customInitials: 'SP',
        customAvatarBg: Color(0xFFF1F5F9),
        customAvatarColor: Color(0xFF475569),
      ),
    ]);

    // Initial default saved sponsors khusus scope 'demo' (untuk unit test standalone tanpa login)
    _savedSponsors.addAll([
      SponsorTersimpanModel(
        id: 'BM-001',
        idUser: 'demo',
        idEvent: '1',
        idSponsor: 'SPON-001',
        createdAt: DateTime.now().subtract(const Duration(days: 2)),
      ),
      SponsorTersimpanModel(
        id: 'BM-002',
        idUser: 'demo',
        idEvent: '1',
        idSponsor: 'SPON-002',
        createdAt: DateTime.now().subtract(const Duration(days: 1)),
      ),
      SponsorTersimpanModel(
        id: 'BM-003',
        idUser: 'demo',
        idEvent: '2',
        idSponsor: 'SPON-003',
        createdAt: DateTime.now(),
      ),
    ]);
  }

  // ── Read Master Data ───────────────────────────────────────────────────────

  /// Mengambil seluruh data sponsor yang tersedia di sistem.
  Future<List<SponsorModel>> getAll() async {
    return List.unmodifiable(_sponsors);
  }

  /// Mencari sponsor berdasarkan [idSponsor].
  Future<SponsorModel?> getById(String idSponsor) async {
    return getSponsorById(idSponsor);
  }

  /// Mencari sponsor berdasarkan [idSponsor] secara langsung (sinkron).
  SponsorModel? getSponsorById(String idSponsor) {
    try {
      return _sponsors.firstWhere((s) => s.idSponsor == idSponsor);
    } catch (_) {
      return null;
    }
  }

  // ── Bookmark / Sponsor Sasaran (FR-M3-01) ──────────────────────────────────

  /// Memeriksa apakah sponsor tertentu sudah disimpan di event tersebut oleh akun aktif.
  Future<bool> isSponsorSaved(String eventId, String sponsorId) async {
    final owner = _effectiveOwnerId;
    return _savedSponsors.any(
      (b) =>
          b.idUser == owner && b.idEvent == eventId && b.idSponsor == sponsorId,
    );
  }

  /// Mengambil data bookmark spesifik untuk [eventId] dan [sponsorId] milik akun aktif.
  Future<SponsorTersimpanModel?> getSavedBookmark(
    String eventId,
    String sponsorId,
  ) async {
    final owner = _effectiveOwnerId;
    try {
      return _savedSponsors.firstWhere(
        (b) =>
            b.idUser == owner &&
            b.idEvent == eventId &&
            b.idSponsor == sponsorId,
      );
    } catch (_) {
      return null;
    }
  }

  /// Mengambil catatan khusus yang tersimpan pada sponsor sasaran (bookmark).
  /// Mengembalikan string kosong jika belum ada catatan.
  Future<String> getSponsorNote(String eventId, String sponsorId) async {
    final bookmark = await getSavedBookmark(eventId, sponsorId);
    return bookmark?.catatan ?? '';
  }

  /// Memperbarui atau menambahkan catatan untuk sponsor sasaran.
  /// Jika sponsor belum di-bookmark, akan otomatis disimpan ke daftar sasaran.
  Future<void> updateSponsorNote(
    String eventId,
    String sponsorId,
    String note,
  ) async {
    if (!EventCacheScope.isVisible(eventId)) {
      throw StateError('Event sudah tidak tersedia.');
    }
    final owner = _effectiveOwnerId;
    final rev = _sessionRevision;
    final index = _savedSponsors.indexWhere(
      (b) =>
          b.idUser == owner && b.idEvent == eventId && b.idSponsor == sponsorId,
    );

    final useRemoteUpdate =
        remoteBookmarkNoteUpdater != null || _hasAuthenticatedSession;
    final useRemoteCreate =
        remoteBookmarkCreator != null || _hasAuthenticatedSession;

    if (index >= 0) {
      final existing = _savedSponsors[index];
      if (useRemoteUpdate && !existing.id.startsWith('BM-')) {
        final updated = remoteBookmarkNoteUpdater != null
            ? await remoteBookmarkNoteUpdater!(existing.id, note)
            : await ApiService.updateSavedSponsorNote(existing.id, note);
        if (rev != _sessionRevision || _effectiveOwnerId != owner) return;
        final freshIndex = _savedSponsors.indexWhere(
          (b) =>
              b.idUser == owner &&
              b.idEvent == eventId &&
              b.idSponsor == sponsorId,
        );
        if (freshIndex >= 0) {
          _savedSponsors[freshIndex] = updated.copyWith(idUser: owner);
        }
      } else {
        _savedSponsors[index] = existing.copyWith(catatan: note);
      }
    } else {
      if (useRemoteCreate) {
        final created = remoteBookmarkCreator != null
            ? await remoteBookmarkCreator!(eventId, sponsorId, note)
            : await ApiService.createSavedSponsor(
                eventId: eventId,
                sponsorId: sponsorId,
                catatan: note,
              );
        if (rev != _sessionRevision || _effectiveOwnerId != owner) return;
        _savedSponsors.add(created.copyWith(idUser: owner));
      } else {
        _savedSponsors.add(
          SponsorTersimpanModel(
            id: 'BM-${DateTime.now().millisecondsSinceEpoch}',
            idUser: owner,
            idEvent: eventId,
            idSponsor: sponsorId,
            catatan: note,
            createdAt: DateTime.now(),
          ),
        );
      }
    }
    notifyListeners();
  }

  /// Menyimpan atau menghapus sponsor dari "Daftar Sponsor Sasaran" (Bookmark).
  ///
  /// Mengembalikan `true` jika status berubah menjadi disimpan (saved),
  /// atau `false` jika status berubah menjadi dihapus (un-saved).
  Future<bool> toggleSaveSponsor(
    String eventId,
    String sponsorId, {
    String catatan = '',
  }) async {
    if (!EventCacheScope.isVisible(eventId)) {
      throw StateError('Event sudah tidak tersedia.');
    }
    final owner = _effectiveOwnerId;
    final rev = _sessionRevision;
    final index = _savedSponsors.indexWhere(
      (b) =>
          b.idUser == owner && b.idEvent == eventId && b.idSponsor == sponsorId,
    );

    final useRemoteDelete =
        remoteBookmarkDeleter != null || _hasAuthenticatedSession;
    final useRemoteCreate =
        remoteBookmarkCreator != null || _hasAuthenticatedSession;

    if (index >= 0) {
      final existing = _savedSponsors[index];
      if (useRemoteDelete && !existing.id.startsWith('BM-')) {
        if (remoteBookmarkDeleter != null) {
          await remoteBookmarkDeleter!(existing.id);
        } else {
          await ApiService.deleteSavedSponsor(existing.id);
        }
        if (rev != _sessionRevision || _effectiveOwnerId != owner) {
          return false;
        }
      }
      _savedSponsors.removeWhere(
        (b) =>
            b.idUser == owner &&
            b.idEvent == eventId &&
            b.idSponsor == sponsorId,
      );
      notifyListeners();
      return false;
    } else {
      if (useRemoteCreate) {
        final created = remoteBookmarkCreator != null
            ? await remoteBookmarkCreator!(eventId, sponsorId, catatan)
            : await ApiService.createSavedSponsor(
                eventId: eventId,
                sponsorId: sponsorId,
                catatan: catatan,
              );
        if (rev != _sessionRevision || _effectiveOwnerId != owner) {
          return true;
        }
        _savedSponsors.add(created.copyWith(idUser: owner));
      } else {
        _savedSponsors.add(
          SponsorTersimpanModel(
            id: 'BM-${DateTime.now().millisecondsSinceEpoch}',
            idUser: owner,
            idEvent: eventId,
            idSponsor: sponsorId,
            catatan: catatan,
            createdAt: DateTime.now(),
          ),
        );
      }
      notifyListeners();
      return true;
    }
  }

  /// Mengambil daftar sponsor yang disimpan untuk [eventId] tertentu milik akun aktif.
  Future<List<SponsorModel>> getSavedSponsorsByEvent(String eventId) async {
    final owner = _effectiveOwnerId;
    final sponsorIds = _savedSponsors
        .where((b) => b.idUser == owner && b.idEvent == eventId)
        .map((b) => b.idSponsor)
        .toSet();
    return _sponsors.where((s) => sponsorIds.contains(s.idSponsor)).toList();
  }

  /// Mengambil seluruh sponsor sasaran yang tersimpan beserta info bookmark untuk akun aktif.
  Future<List<Map<String, dynamic>>> getAllSavedSponsors() async {
    final owner = _effectiveOwnerId;
    final List<Map<String, dynamic>> results = [];
    for (final bookmark in _savedSponsors.where((b) => b.idUser == owner)) {
      final sponsor = await getById(bookmark.idSponsor);
      if (sponsor != null) {
        results.add({'bookmark': bookmark, 'sponsor': sponsor});
      }
    }
    return results;
  }
}
