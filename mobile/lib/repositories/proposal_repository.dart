import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/services/api_service.dart';
import '../core/services/auth_storage.dart';
import '../core/services/local_database.dart';
import '../core/services/event_cache_scope.dart';
import '../models/app_constants.dart';
import '../models/proposal_model.dart';
import 'notification_repository.dart';

class ProposalRepository extends ChangeNotifier {
  static final ProposalRepository _instance = ProposalRepository._internal();
  static ProposalRepository get instance => _instance;

  factory ProposalRepository() => _instance;

  ProposalRepository._internal() {
    _initDefaultProposals();
  }

  static const String _storageKey = 'spontan_local_proposals_v1';
  static const Set<String> _demoSeedIds = {
    'PROP-001',
    'PROP-002',
    'PROP-003',
    'PROP-004',
    'PROP-005',
    'PROP-006',
  };

  final List<ProposalModel> _items = [];

  final List<ProposalModel> lastStatusChanges = [];

  bool lastSyncUsedFallback = false;

  bool _hasPersistedAccountData = false;
  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;

  List<ProposalModel> get currentItems => List.unmodifiable(_items);

  int _sessionRevision = 0;
  Future<void> removeDeletedEvent(String eventId) async {
    _sessionRevision++;
    _items.removeWhere((p) => p.eventId == eventId);
    lastStatusChanges.removeWhere((p) => p.eventId == eventId);
    await _persistToLocal();
    notifyListeners();
  }

  Future<void> retainHistoricalOnEventArchive(String eventId) async {
    _sessionRevision++;
    bool isRetained(ProposalModel p) {
      final status = p.status.toLowerCase();
      return status == AppConstants.statusProposalRejected.toLowerCase() ||
          status == AppConstants.statusProposalCancelled.toLowerCase();
    }

    _items.removeWhere((p) => p.eventId == eventId && !isRetained(p));
    lastStatusChanges.removeWhere(
      (p) => p.eventId == eventId && !isRetained(p),
    );
    await _persistToLocal();
    notifyListeners();
  }

  SharedPreferences? _prefs;
  bool get hasLocalStorage => LocalDatabase.instance.isReady || _prefs != null;

  Future<void> initLocalStorage({SharedPreferences? prefs}) async {
    try {
      _prefs =
          prefs ??
          await SharedPreferences.getInstance().timeout(
            const Duration(milliseconds: 400),
          );
    } catch (_) {
    }

    try {
      final useSqlite =
          prefs == null && await LocalDatabase.instance.ensureInitialized();
      if (useSqlite || LocalDatabase.instance.isReady) {
        final sqliteItems = await LocalDatabase.instance.loadProposals();
        if (sqliteItems.isNotEmpty) {
          _items
            ..clear()
            ..addAll(sqliteItems);
          _hasPersistedAccountData = true;
          notifyListeners();
          return;
        }
        final migrated = _loadFromPrefs();
        if (migrated) {
          _hasPersistedAccountData = true;
          await LocalDatabase.instance.replaceProposals(_items);
          notifyListeners();
        }
        return;
      }

      if (_loadFromPrefs()) {
        _hasPersistedAccountData = true;
        notifyListeners();
      }
    } catch (_) {}
  }

  bool _loadFromPrefs() {
    final raw = _prefs?.getString(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw) as List<dynamic>;
      _items
        ..clear()
        ..addAll(
          decoded.map((e) => ProposalModel.fromJson(e as Map<String, dynamic>)),
        );
      return true;
    }
    return false;
  }

  Future<void> _persistToLocal() async {
    if (LocalDatabase.instance.isReady) {
      try {
        await LocalDatabase.instance.replaceProposals(_items);
        return;
      } catch (_) {}
    }

    final prefs = _prefs;
    if (prefs == null) return;
    try {
      await prefs.setString(
        _storageKey,
        jsonEncode(_items.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  void clearUnownedDemoProposals() {
    if (_hasPersistedAccountData) return;
    if (_items.isNotEmpty && _items.every((p) => _demoSeedIds.contains(p.id))) {
      _items.clear();
      notifyListeners();
    }
  }

  void resetSession({bool clearStorage = true}) {
    _sessionRevision++;
    _items.clear();
    lastStatusChanges.clear();
    lastSyncUsedFallback = false;
    _hasPersistedAccountData = false;
    _isSyncing = false;
    if (clearStorage) {
      unawaited(clearLocalStorage());
    }
    notifyListeners();
  }

  Future<void> clearLocalStorage() async {
    try {
      if (LocalDatabase.instance.isReady) {
        await LocalDatabase.instance.clearProposals();
      }
      final prefs = _prefs;
      if (prefs != null) {
        await prefs.remove(_storageKey);
      }
    } catch (_) {}
  }

  String? _tryGetToken() => AuthStorage.cachedToken;

  bool get _hasAuthToken {
    final token = _tryGetToken();
    return token != null && token.isNotEmpty;
  }

  bool _isServerId(String id) => int.tryParse(id.trim()) != null;

  void _initDefaultProposals() {
    _items.addAll([
      ProposalModel(
        id: 'PROP-001',
        eventId: '1',
        sponsorId: 'SPON-001',
        sponsorName: 'PT Telkom Indonesia',
        eventName: 'Seminar Teknologi Kampus',
        jenisKebutuhan: 'Dana & Media Partner',
        isiProposal: 'Kami dari panitia Seminar Teknologi Kampus Universitas Andalas bermaksud mengajukan kerja sama sponsorship dalam bentuk dana operasional dan publikasi digital.',
        status: AppConstants.statusProposalAccepted,
        tanggalKirim: DateTime(2026, 10, 14, 10, 30),
        catatanSponsor:
            'Disetujui. Dana sponsorship sebesar Rp 5.000.000 akan ditransfer.',
        statusDiperbaruiPada: DateTime(2026, 10, 16, 14, 00),
      ),
      ProposalModel(
        id: 'PROP-002',
        eventId: '1',
        sponsorId: 'SPON-002',
        sponsorName: 'Bank Nagari',
        eventName: 'Seminar Teknologi Kampus',
        jenisKebutuhan: 'Dana',
        isiProposal: 'Pengajuan sponsorship paket Silver untuk mendukung kelancaran kegiatan seminar nasional kewirausahaan dan teknologi mahasiswa.',
        status: AppConstants.statusProposalAccepted,
        tanggalKirim: DateTime(2026, 10, 12, 9, 15),
        catatanSponsor: 'Disetujui paket Silver Sponsorship Rp 3.000.000.',
        statusDiperbaruiPada: DateTime(2026, 10, 15, 11, 20),
      ),
      ProposalModel(
        id: 'PROP-003',
        eventId: '2',
        sponsorId: 'SPON-003',
        sponsorName: 'Indofood Sukses Makmur',
        eventName: 'Festival Budaya Nusantara',
        jenisKebutuhan: 'Barang (Konsumsi 300 paket)',
        isiProposal: 'Permohonan bantuan konsumsi snack box dan produk minuman kemasan untuk 300 peserta Festival Budaya Nusantara.',
        status: AppConstants.statusProposalPending,
        tanggalKirim: DateTime(2026, 10, 15, 14, 00),
        catatanSponsor: 'Sedang direview oleh divisi CSR & Humas PT Indofood.',
        statusDiperbaruiPada: DateTime(2026, 10, 15, 14, 00),
      ),
      ProposalModel(
        id: 'PROP-004',
        eventId: '2',
        sponsorId: 'SPON-005',
        sponsorName: 'Shopee Indonesia',
        eventName: 'Festival Budaya Nusantara',
        jenisKebutuhan: 'Media Partner',
        isiProposal: 'Draft permohonan publikasi event pada kanal media sosial dan voucher diskon belanja bagi pemenang lomba.',
        status: AppConstants.statusProposalDraft,
        tanggalKirim: null,
        catatanSponsor: null,
      ),
      ProposalModel(
        id: 'PROP-005',
        eventId: '3',
        sponsorId: 'SPON-004',
        sponsorName: 'Gojek Padang',
        eventName: 'Lomba Mobile Apps Unand',
        jenisKebutuhan: 'Dana',
        isiProposal: 'Pengajuan dana hadiah utama dan sertifikat kompetisi aplikasi mobile se-Sumatera Barat.',
        status: AppConstants.statusProposalRejected,
        tanggalKirim: DateTime(2026, 10, 10, 8, 30),
        catatanSponsor: 'Slot sponsorship kuartal IV sudah terpenuhi.',
        statusDiperbaruiPada: DateTime(2026, 10, 12, 16, 45),
      ),
      ProposalModel(
        id: 'PROP-006',
        eventId: '1',
        sponsorId: 'SPON-006',
        sponsorName: 'Paragon Technology & Innovation',
        eventName: 'Seminar Teknologi Kampus',
        jenisKebutuhan: 'Barang & Goodie Bag',
        isiProposal: 'Pengajuan permohonan 100 paket seminar kit / produk perawatan untuk pemateri dan peserta.',
        status: AppConstants.statusProposalCancelled,
        tanggalKirim: DateTime(2026, 10, 11, 13, 00),
        alasanPembatalan: 'Telah mendapatkan sponsor barang alternatif dengan kuota lebih besar.',
        statusDiperbaruiPada: DateTime(2026, 10, 13, 10, 15),
      ),
    ]);
  }

  Future<List<ProposalModel>> getAll() async {
    return List.unmodifiable(_items);
  }

  Future<ProposalModel?> getById(String id) async {
    try {
      return _items.firstWhere((p) => p.id == id);
    } catch (_) {
      return null;
    }
  }

  Future<List<ProposalModel>> getByEvent(String eventId) async {
    return _items.where((p) => p.eventId == eventId).toList();
  }

  Future<List<ProposalModel>> getByStatus(String status) async {
    if (status == 'Semua') return List.unmodifiable(_items);
    return _items
        .where((p) => p.status.toLowerCase() == status.toLowerCase())
        .toList();
  }

  Future<ProposalModel> add(ProposalModel proposal) async {
    final revision = _sessionRevision;
    final duplicate = await findActiveOrDraftForSponsor(
      eventId: proposal.eventId,
      sponsorId: proposal.sponsorId,
      excludeProposalId: proposal.id,
    );
    if (duplicate != null) {
      throw StateError(
        'Proposal untuk sponsor ini pada event yang sama sudah ada (Status: ${duplicate.status}).',
      );
    }

    ProposalModel toStore = proposal;
    if (_hasAuthToken && _isServerId(proposal.eventId)) {
      toStore = await ApiService.createProposal(proposal);
    }
    if (revision != _sessionRevision) {
      throw const ApiFailure(
        'Data telah berubah. Muat ulang sebelum mencoba lagi.',
        isStaleSession: true,
      );
    }
    _items.add(toStore);
    _hasPersistedAccountData = true;
    await _persistToLocal();
    notifyListeners();
    if (toStore.status == AppConstants.statusProposalPending) {
      NotificationRepository.instance.notifyProposalSubmitted(toStore);
    }
    return toStore;
  }

  Future<void> update(ProposalModel proposal) async {
    final revision = _sessionRevision;
    final index = _items.indexWhere((p) => p.id == proposal.id);
    if (index == -1) {
      throw ArgumentError(
        'Proposal dengan id "${proposal.id}" tidak ditemukan.',
      );
    }
    ProposalModel updated = proposal;
    if (_hasAuthToken && _isServerId(proposal.id)) {
      updated = await ApiService.updateProposal(proposal);
    }
    if (revision != _sessionRevision) {
      throw const ApiFailure(
        'Data telah berubah. Muat ulang sebelum mencoba lagi.',
        isStaleSession: true,
      );
    }
    _items[index] = updated;
    _hasPersistedAccountData = true;
    await _persistToLocal();
    notifyListeners();
  }

  Future<void> delete(String id) async {
    final revision = _sessionRevision;
    if (_hasAuthToken && _isServerId(id)) {
      await ApiService.deleteProposal(id);
    }
    if (revision != _sessionRevision) {
      throw const ApiFailure(
        'Data telah berubah. Muat ulang sebelum mencoba lagi.',
        isStaleSession: true,
      );
    }
    _items.removeWhere((p) => p.id == id);
    _hasPersistedAccountData = true;
    await _persistToLocal();
    notifyListeners();
  }

  Future<void> submit(String id) async {
    final revision = _sessionRevision;
    final index = _items.indexWhere((p) => p.id == id);
    if (index == -1) {
      throw ArgumentError('Proposal dengan id "$id" tidak ditemukan.');
    }

    final proposal = _items[index];
    if (proposal.status != AppConstants.statusProposalDraft) {
      throw ArgumentError(
        'Proposal tidak dapat dikirim karena statusnya bukan '
        '"${AppConstants.statusProposalDraft}". Status saat ini: "${proposal.status}".',
      );
    }

    final duplicate = await findActiveOrDraftForSponsor(
      eventId: proposal.eventId,
      sponsorId: proposal.sponsorId,
      excludeProposalId: proposal.id,
      activeOnly: true,
    );
    if (duplicate != null) {
      throw StateError(
        'Proposal aktif untuk sponsor ini pada event yang sama sudah ada (Status: ${duplicate.status}).',
      );
    }

    ProposalModel submitted = proposal.copyWith(
      status: AppConstants.statusProposalPending,
      tanggalKirim: DateTime.now(),
      statusDiperbaruiPada: DateTime.now(),
    );

    if (_hasAuthToken && _isServerId(id)) {
      submitted = await ApiService.submitProposal(id);
    }

    if (revision != _sessionRevision) {
      throw const ApiFailure(
        'Data telah berubah. Muat ulang sebelum mencoba lagi.',
        isStaleSession: true,
      );
    }
    _items[index] = submitted;
    _hasPersistedAccountData = true;
    await _persistToLocal();
    notifyListeners();
    NotificationRepository.instance.notifyProposalSubmitted(submitted);
  }

  Future<ProposalModel> cancelProposal(
    String id,
    String alasanPembatalan,
  ) async {
    final revision = _sessionRevision;
    final trimmedAlasan = alasanPembatalan.trim();
    if (trimmedAlasan.length < 5) {
      throw ArgumentError('Alasan pembatalan minimal 5 karakter.');
    }

    final index = _items.indexWhere((p) => p.id == id);
    if (index == -1) {
      throw ArgumentError('Proposal dengan id "$id" tidak ditemukan.');
    }

    final proposal = _items[index];
    if (proposal.status != AppConstants.statusProposalPending) {
      throw StateError(
        'Hanya proposal dengan status "${AppConstants.statusProposalPending}" yang dapat dibatalkan. '
        'Status saat ini: "${proposal.status}".',
      );
    }

    ProposalModel updated = proposal.copyWith(
      status: AppConstants.statusProposalCancelled,
      alasanPembatalan: trimmedAlasan,
      statusDiperbaruiPada: DateTime.now(),
    );

    if (_hasAuthToken && _isServerId(id)) {
      updated = await ApiService.cancelProposal(id, trimmedAlasan);
    }

    if (revision != _sessionRevision) {
      throw const ApiFailure(
        'Data telah berubah. Muat ulang sebelum mencoba lagi.',
        isStaleSession: true,
      );
    }
    _items[index] = updated;
    _hasPersistedAccountData = true;
    await _persistToLocal();
    notifyListeners();
    NotificationRepository.instance.notifyProposalStatusChanged(updated);
    return updated;
  }

  Future<bool> hasActiveProposal(String eventId) async {
    return _items.any(
      (p) =>
          p.eventId == eventId &&
          (p.status == AppConstants.statusProposalPending ||
              p.status == AppConstants.statusProposalAccepted),
    );
  }

  Future<ProposalModel?> findActiveOrDraftForSponsor({
    required String eventId,
    required String sponsorId,
    String? excludeProposalId,
    bool activeOnly = false,
  }) async {
    for (final p in _items) {
      if (excludeProposalId != null && p.id == excludeProposalId) continue;
      if (p.eventId != eventId || p.sponsorId != sponsorId) continue;
      final isBlocking =
          p.status == AppConstants.statusProposalPending ||
          p.status == AppConstants.statusProposalAccepted ||
          (!activeOnly && p.status == AppConstants.statusProposalDraft);
      if (isBlocking) return p;
    }
    return null;
  }

  Future<List<ProposalModel>> refreshProposalStatuses({
    Future<List<ProposalModel>> Function()? apiFetcher,
    void Function(ProposalModel updated)? onStatusChanged,
  }) async {
    final revision = _sessionRevision;
    lastStatusChanges.clear();
    final token = apiFetcher == null ? _tryGetToken() : 'injected';

    if (token == null || token.isEmpty) {
      lastSyncUsedFallback = false;
      await Future.delayed(const Duration(milliseconds: 600));
      return List.unmodifiable(_items);
    }

    _isSyncing = true;
    notifyListeners();

    try {
      final remoteList = await (apiFetcher != null
          ? apiFetcher()
          : ApiService.getProposals());
      if (revision != _sessionRevision) {
        _isSyncing = false;
        return [];
      }
      final previousById = {for (final item in _items) item.id: item};

      for (final remote in remoteList) {
        final prev = previousById[remote.id];
        final wasPending =
            prev != null && prev.status == AppConstants.statusProposalPending;
        final isFinalResponse =
            remote.status == AppConstants.statusProposalAccepted ||
            remote.status == AppConstants.statusProposalRejected;

        if (wasPending && isFinalResponse) {
          lastStatusChanges.add(remote);
          NotificationRepository.instance.notifyProposalStatusChanged(remote);
          onStatusChanged?.call(remote);
        }
      }

      _items
        ..clear()
        ..addAll(
          remoteList.where((p) => !EventCacheScope.isDeleted(p.eventId)),
        );
      _hasPersistedAccountData = true;
      lastSyncUsedFallback = false;
      _isSyncing = false;
      await _persistToLocal();
      notifyListeners();
    } on ApiFailure catch (e) {
      _isSyncing = false;
      if (e.isStaleSession || revision != _sessionRevision) {
        return [];
      }
      if (e.statusCode == 401) rethrow;
      lastSyncUsedFallback = true;
      notifyListeners();
    } catch (_) {
      _isSyncing = false;
      if (revision != _sessionRevision) return [];
      lastSyncUsedFallback = true;
      notifyListeners();
    }

    return List.unmodifiable(_items);
  }

  Future<void> simulateStatus(
    String id,
    String newStatus, {
    String? catatan,
  }) async {
    if (AuthStorage.cachedToken != null) {
      throw StateError(
        'Simulasi lokal hanya tersedia untuk data demo tanpa sesi akun.',
      );
    }
    final index = _items.indexWhere((p) => p.id == id);
    if (index == -1) {
      throw ArgumentError('Proposal dengan id "$id" tidak ditemukan.');
    }

    final proposal = _items[index];
    _items[index] = proposal.copyWith(
      status: newStatus,
      catatanSponsor: catatan ?? proposal.catatanSponsor,
      statusDiperbaruiPada: DateTime.now(),
    );
    notifyListeners();
  }
}
