import 'dart:async';

import 'package:flutter/material.dart';

import '../core/constants/app_colors.dart';
import '../core/services/event_store.dart';
import '../core/utils/matching_calculator.dart';
import '../core/widgets/event_list_feedback.dart';
import '../core/services/auth_storage.dart';
import '../models/app_constants.dart';
import '../models/event_model.dart';
import '../models/kebutuhan_model.dart';
import '../models/matching_score_model.dart';
import '../models/sponsor_model.dart';
import '../models/user_model.dart';
import '../repositories/proposal_repository.dart';
import '../repositories/sponsor_repository.dart';
import 'create_event_screen.dart';
import 'event_detail_screen.dart';
import 'sponsor_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  final Function(int tabIndex)? onNavigateToTab;

  final EventStore events;

  const HomeScreen({super.key, required this.events, this.onNavigateToTab});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  UserModel? _currentUser;
  String _selectedSponsorFilter = 'Semua';
  List<SponsorModel> _allSponsors = const [];

  @override
  void initState() {
    super.initState();
    _currentUser = AuthStorage.currentUser.value;
    AuthStorage.currentUser.addListener(_onAuthUserChanged);
    if (_currentUser == null) {
      _loadUser();
    }
    unawaited(_loadSponsors());
  }

  Future<void> _loadSponsors() async {
    final sponsors = await SponsorRepository.instance.getAll();
    if (mounted) {
      setState(() => _allSponsors = sponsors);
    }
  }

  @override
  void dispose() {
    AuthStorage.currentUser.removeListener(_onAuthUserChanged);
    super.dispose();
  }

  void _onAuthUserChanged() {
    if (mounted) {
      setState(() => _currentUser = AuthStorage.currentUser.value);
    }
  }

  Future<void> _loadUser() async {
    final user = await AuthStorage.getUser();
    if (mounted) setState(() => _currentUser = user);
  }

  Future<void> _handleHomeRefresh() async {
    final token = AuthStorage.cachedToken;
    await Future.wait([
      widget.events.refresh(),
      if (token != null && token.isNotEmpty)
        ProposalRepository.instance.refreshProposalStatuses(),
      SponsorRepository.instance.refreshSavedSponsors(),
    ]);
  }

  Future<void> _navigateToCreateEvent() async {
    final created = await Navigator.push<EventModel>(
      context,
      MaterialPageRoute(builder: (context) => const CreateEventScreen()),
    );
    if (created != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Event "${created.judul}" berhasil dibuat!'),
          backgroundColor: AppColors.success,
        ),
      );
      unawaited(widget.events.saved(created));
    }
  }

  @override
  Widget build(BuildContext context) {
    final userName = _currentUser?.nama.isNotEmpty == true
        ? _currentUser!.nama.split(' ').first
        : 'Mahasiswa';

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _handleHomeRefresh,
          color: const Color(0xFF2563EB),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. TOP BAR (Logo Squircle di kiri, Avatar Biru di kanan)
                _buildTopBar(),
                const SizedBox(height: 22),

                // 2. GREETING (Halo, Dhyva / Kelola sponsorship eventmu hari ini.)
                _buildGreeting(userName),
                const SizedBox(height: 20),

                // 3. PROPOSAL AKTIF CARD (Reaktif ke ProposalRepository akun aktif, tanpa angka dummy)
                ListenableBuilder(
                  listenable: ProposalRepository.instance,
                  builder: (context, _) => _buildProposalAktifCard(),
                ),
                const SizedBox(height: 26),

                // 4. EVENT SAYA (Header + "Lihat semua" + Kartu Horizontal)
                ListenableBuilder(
                  listenable: widget.events,
                  builder: (context, _) => _buildEventSayaSection(),
                ),
                const SizedBox(height: 26),

                // 5. REKOMENDASI SPONSOR (Reaktif ke EventStore + MatchingCalculator, tanpa skor dummy)
                ListenableBuilder(
                  listenable: widget.events,
                  builder: (context, _) => _buildRekomendasiSponsorSection(),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 1. Top Bar
  Widget _buildTopBar() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Logo Squircle
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.all(7),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.asset(
              'assets/images/logo.png',
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) => const Icon(
                Icons.bolt_rounded,
                color: Color(0xFF2563EB),
                size: 26,
              ),
            ),
          ),
        ),

        // Avatar Bulat Biru di kanan
        InkWell(
          onTap: () => widget.onNavigateToTab?.call(4),
          borderRadius: BorderRadius.circular(22),
          child: Container(
            width: 42,
            height: 42,
            decoration: const BoxDecoration(
              color: Color(0xFF2563EB),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.person_outline,
              color: Colors.white,
              size: 20,
            ),
          ),
        ),
      ],
    );
  }

  // 2. Greeting
  Widget _buildGreeting(String userName) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Halo, $userName',
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: Color(0xFF0F172A),
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Kelola sponsorship eventmu hari ini.',
          style: TextStyle(
            fontSize: 14,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );
  }

  // 3. Proposal Aktif Card (Reaktif ke ProposalRepository — Task P2.4)
  Widget _buildProposalAktifCard() {
    final repo = ProposalRepository.instance;
    final items = repo.currentItems;
    final isInitialLoading = repo.isSyncing && items.isEmpty;

    int countByStatus(String target) =>
        items.where((p) => p.status.toLowerCase() == target.toLowerCase()).length;

    final draftCount = countByStatus(AppConstants.statusProposalDraft);
    final pendingCount = countByStatus(AppConstants.statusProposalPending);
    final acceptedCount = countByStatus(AppConstants.statusProposalAccepted);
    final rejectedCount = countByStatus(AppConstants.statusProposalRejected);
    final activeCount = pendingCount + acceptedCount;

    String subtitleText;
    if (isInitialLoading) {
      subtitleText = 'Memuat ringkasan proposal akun...';
    } else if (items.isEmpty) {
      subtitleText = 'Belum ada pengajuan proposal';
    } else if (repo.lastSyncUsedFallback) {
      subtitleText = 'Total ${items.length} riwayat (data tersimpan terakhir)';
    } else {
      subtitleText = 'Total ${items.length} riwayat pengajuan';
    }

    return Container(
      key: const ValueKey('home-proposal-summary-card'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFF1F5F9), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => widget.onNavigateToTab?.call(2),
            borderRadius: BorderRadius.circular(16),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: isInitialLoading
                      ? const SizedBox(
                          key: ValueKey('home-proposal-syncing'),
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Color(0xFF2563EB),
                          ),
                        )
                      : Text(
                          '$activeCount',
                          key: const ValueKey('home-active-proposal-count'),
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF2563EB),
                            height: 1.0,
                          ),
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Proposal Aktif',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitleText,
                        key: const ValueKey('home-proposal-subtitle'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFF94A3B8),
                  size: 20,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
          const SizedBox(height: 18),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildMetricColumn(
                isInitialLoading ? '-' : '$draftCount',
                'Draft',
                const Color(0xFF0F172A),
                const Color(0xFF64748B),
              ),
              _buildMetricColumn(
                isInitialLoading ? '-' : '$pendingCount',
                'Pending',
                const Color(0xFFD97706),
                const Color(0xFFD97706),
              ),
              _buildMetricColumn(
                isInitialLoading ? '-' : '$acceptedCount',
                'Accepted',
                const Color(0xFF16A34A),
                const Color(0xFF16A34A),
              ),
              _buildMetricColumn(
                isInitialLoading ? '-' : '$rejectedCount',
                'Rejected',
                const Color(0xFFDC2626),
                const Color(0xFFDC2626),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricColumn(String count, String label, Color countColor, Color labelColor) {
    return InkWell(
      onTap: () => widget.onNavigateToTab?.call(2),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          children: [
            Text(
              count,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: countColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: labelColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 4. Event Saya
  Widget _buildEventSayaSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Event Saya',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            InkWell(
              onTap: () => widget.onNavigateToTab?.call(1),
              child: const Text(
                'Lihat semua',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF2563EB),
                  decoration: TextDecoration.underline,
                  decorationColor: Color(0xFF2563EB),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        EventListFeedback(events: widget.events),

        // Horizontal Event Cards
        SizedBox(
          height: 184,
          child: ListView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            children: [
              for (final event in widget.events.items)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: _buildEventCard(event),
                ),

              // Tombol Tambah Event
              InkWell(
                onTap: _navigateToCreateEvent,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  width: 120,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: Color(0xFFEFF6FF),
                        child: Icon(Icons.add, color: Color(0xFF2563EB), size: 20),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Buat Event',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  ({Color bg, Color fg}) _statusBadgeColors(String status) {
    return switch (status.toLowerCase()) {
      'aktif' => (bg: const Color(0xFFE6F4EA), fg: const Color(0xFF137333)),
      'selesai' => (bg: const Color(0xFFEFF6FF), fg: const Color(0xFF1D4ED8)),
      _ => (bg: const Color(0xFFFEF3C7), fg: const Color(0xFFB45309)),
    };
  }

  Widget _buildEventCard(EventModel event) {
    final title = event.judul;
    final dateRange = event.tanggalMulai == event.tanggalSelesai
        ? event.tanggalMulai
        : '${event.tanggalMulai} - ${event.tanggalSelesai}';
    final status = event.statusLabel;
    final statusColors = _statusBadgeColors(event.status);
    final proposalCount = '${event.estimasiPeserta} Peserta';
    const icon = Icons.event_available_rounded;
    return InkWell(
      key: ValueKey('home-event-${event.idEvent}'),
      onTap: () => Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => EventDetailScreen(
            eventId: event.idEvent,
            events: widget.events,
          ),
        ),
      ),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: 215,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Ikon Squircle
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: const Color(0xFF2563EB), size: 20),
            ),
            const SizedBox(height: 10),

            // Judul Event
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 2),

            // Tanggal
            Text(
              dateRange,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w400,
              ),
            ),
            const SizedBox(height: 10),

            // Baris Bawah: [● Status]  Jumlah Peserta
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  key: ValueKey('home-event-status-${event.idEvent}'),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: statusColors.bg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: statusColors.fg,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        status,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: statusColors.fg,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    proposalCount,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  EventModel? _selectReferenceEvent() {
    final items = widget.events.items;
    if (items.isEmpty) return null;
    for (final event in items) {
      if (event.status.toLowerCase() == 'aktif') return event;
    }
    return items.first;
  }

  bool _matchesSponsorFilter(SponsorModel sponsor) {
    if (_selectedSponsorFilter == 'Semua') return true;
    final target = _selectedSponsorFilter.toLowerCase();
    return sponsor.preferensiJenisSponsorship.any(
      (jenis) => jenis.trim().toLowerCase() == target,
    );
  }

  // 5. Rekomendasi Sponsor (Berbasis MatchingCalculator & katalog aktual tanpa skor dummy)
  Widget _buildRekomendasiSponsorSection() {
    final filters = ['Semua', 'Dana', 'Barang', 'Media Partner'];
    final referenceEvent = _selectReferenceEvent();

    final List<MatchingScoreModel> matchedRecommendations =
        referenceEvent == null
        ? const []
        : MatchingCalculator.calculateRecommendations(
                event: referenceEvent,
                allSponsors: _allSponsors,
                kebutuhanList: const <KebutuhanModel>[],
              )
              .where(
                (m) => m.sponsor != null && _matchesSponsorFilter(m.sponsor!),
              )
              .toList();

    final List<SponsorModel> catalogSponsors = referenceEvent != null
        ? const []
        : _allSponsors.where(_matchesSponsorFilter).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Rekomendasi Sponsor',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 4),
        if (referenceEvent != null)
          Text(
            'Berdasarkan event: ${referenceEvent.judul}',
            key: const ValueKey('home-sponsor-reference-event'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w500,
            ),
          )
        else
          Container(
            key: const ValueKey('home-sponsor-empty-event-notice'),
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFBFDBFE)),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: Color(0xFF2563EB),
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Buat event terlebih dahulu untuk melihat skor kecocokan sponsor.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFF1E40AF),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),

        // Filter Pills: Semua (Biru), Dana, Barang, Media Partner (Putih ber-border)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: filters.map((f) {
              final isSelected = _selectedSponsorFilter == f;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _selectedSponsorFilter = f;
                    });
                  },
                  borderRadius: BorderRadius.circular(22),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF2563EB)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFF2563EB)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Text(
                      f,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: isSelected
                            ? Colors.white
                            : const Color(0xFF334155),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 14),

        if (referenceEvent != null)
          if (matchedRecommendations.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Text(
                'Belum ada rekomendasi sponsor yang cocok untuk filter "$_selectedSponsorFilter".',
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF64748B),
                ),
              ),
            )
          else
            Column(
              children: matchedRecommendations
                  .map(
                    (match) => _buildSponsorRecommendationCard(
                      sponsor: match.sponsor!,
                      match: match,
                      referenceEvent: referenceEvent,
                    ),
                  )
                  .toList(),
            )
        else if (catalogSponsors.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Text(
              'Belum ada sponsor pada kategori ini.',
              style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
          )
        else
          Column(
            children: catalogSponsors
                .map(
                  (sponsor) => _buildSponsorRecommendationCard(
                    sponsor: sponsor,
                    match: null,
                    referenceEvent: null,
                  ),
                )
                .toList(),
          ),
      ],
    );
  }

  Widget _buildSponsorRecommendationCard({
    required SponsorModel sponsor,
    required MatchingScoreModel? match,
    required EventModel? referenceEvent,
  }) {
    final scorePercent = match != null ? (match.score / 100.0).clamp(0.0, 1.0) : 0.0;
    final subtitleText = match != null
        ? match.alasanMatching
        : 'Dukungan: ${sponsor.preferensiJenisSponsorship.join(', ')}';

    return InkWell(
      key: ValueKey('home-sponsor-card-${sponsor.idSponsor}'),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SponsorDetailScreen(
              sponsor: sponsor,
              score: match,
              event: referenceEvent,
            ),
          ),
        );
      },
      borderRadius: BorderRadius.circular(18),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: sponsor.avatarBg,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                sponsor.initials,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: sponsor.avatarColor,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sponsor.namaBrand,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    sponsor.industri,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitleText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF2563EB),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            if (match != null) ...[
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${match.score}%',
                    key: ValueKey('home-sponsor-score-${sponsor.idSponsor}'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF2563EB),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    width: 58,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(2),
                    ),
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: scorePercent,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF2563EB),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    match.label,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ] else
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF94A3B8),
                size: 20,
              ),
          ],
        ),
      ),
    );
  }
}
