import 'dart:async';

import 'package:flutter/material.dart';

import '../core/constants/app_colors.dart';
import '../core/services/api_service.dart';
import '../core/services/event_store.dart';
import '../core/services/event_reconciler.dart';
import '../core/services/event_cache_scope.dart';
import '../core/widgets/event_poster.dart';
import '../core/utils/matching_calculator.dart';
import '../models/app_constants.dart';
import '../models/event_model.dart';
import '../models/kebutuhan_model.dart';
import '../models/proposal_model.dart';
import '../models/sponsor_model.dart';
import '../repositories/kebutuhan_repository.dart';
import '../repositories/notification_repository.dart';
import '../repositories/proposal_repository.dart';
import '../repositories/sponsor_repository.dart';
import 'daftar_kebutuhan_screen.dart';
import 'edit_event_screen.dart';
import 'edit_kebutuhan_screen.dart';
import 'form_kebutuhan_screen.dart';
import 'form_proposal_screen.dart';
import 'proposal_detail_screen.dart';
import 'sponsor_detail_screen.dart';

class EventDetailScreen extends StatefulWidget {
  final int eventId;
  final EventStore? events;

  const EventDetailScreen({super.key, required this.eventId, this.events});

  @override
  State<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen> {
  String _activeTab = 'Info';

  List<KebutuhanModel> _kebutuhanList = [];
  EventModel? _event;
  String? _loadError;
  bool _deleting = false;

  List<SponsorModel> _allSponsors = [];
  List<ProposalModel> _eventProposals = [];
  final Map<String, bool> _savedSponsorsMap = {};
  bool _isLoadingModul3 = true;

  EventModel get _effectiveEvent => _event!;

  @override
  void initState() {
    super.initState();
    widget.events?.addListener(_onEventsChanged);
    unawaited(_loadEvent());
  }

  @override
  void dispose() {
    widget.events?.removeListener(_onEventsChanged);
    super.dispose();
  }

  void _onEventsChanged() {
    if (!mounted) return;
    final events = widget.events!;
    for (final item in events.items) {
      if (item.idEvent == widget.eventId) {
        setState(() => _event = item);
        return;
      }
    }
    if (_event != null && !events.loading && events.error == null) {
      setState(() {
        _event = null;
        _loadError = 'Event sudah tidak tersedia. Muat ulang daftar event.';
      });
    }
  }

  Future<void> _loadEvent() async {
    setState(() => _loadError = null);
    try {
      final event = await ApiService.getEvent(widget.eventId);
      if (!mounted) return;
      if (!EventCacheScope.canApplySave(widget.eventId.toString())) {
        setState(
          () => _loadError =
              'Event sudah tidak tersedia. Muat ulang daftar event.',
        );
        return;
      }
      setState(() => _event = event);
      unawaited(_loadKebutuhanData());
      unawaited(_loadModul3Data());
    } catch (e) {
      if (mounted) setState(() => _loadError = e.toString());
    }
  }

  Future<void> _editEvent() async {
    final updated = await Navigator.push<EventModel>(
      context,
      MaterialPageRoute(
        builder: (_) => EditEventScreen(event: _effectiveEvent),
      ),
    );
    if (!mounted ||
        updated == null ||
        !EventCacheScope.canApplySave(widget.eventId.toString())) {
      return;
    }
    setState(() => _event = updated);
    unawaited(widget.events?.saved(updated));
    unawaited(_loadModul3Data());
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Event berhasil diperbarui.')));
  }

  Future<void> _deleteEvent() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus event?'),
        content: Text(
          'Hapus "${_effectiveEvent.judul}" dari daftar event Anda?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _deleting = true);
    try {
      final disposition = await ApiService.deleteEvent(widget.eventId);
      // Reconcile after server confirmation even if the detail route was closed.
      if (widget.events != null) {
        await widget.events!.deleted(
          widget.eventId,
          disposition: disposition,
        );
      } else {
        await EventReconciler.deleted(
          widget.eventId,
          disposition: disposition,
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            disposition == 'archived'
                ? 'Event diarsipkan untuk menjaga histori proposal.'
                : 'Event berhasil dihapus.',
          ),
        ),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _loadKebutuhanData() async {
    try {
      final items = await KebutuhanRepository().getByEvent(
        widget.eventId.toString(),
      );
      if (mounted) {
        setState(() => _kebutuhanList = items);
        _notifySponsorMatching();
      }
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _loadError = e.toString());
    }
  }

  Future<void> _loadModul3Data() async {
    final sponsors = await SponsorRepository.instance.getAll();
    final eventId = widget.eventId.toString();
    final proposals = await ProposalRepository.instance.getByEvent(eventId);

    final Map<String, bool> savedMap = {};
    for (final s in sponsors) {
      savedMap[s.idSponsor] = await SponsorRepository.instance.isSponsorSaved(
        eventId,
        s.idSponsor,
      );
    }

    if (mounted) {
      setState(() {
        _allSponsors = sponsors;
        _eventProposals = proposals;
        _savedSponsorsMap.addAll(savedMap);
        _isLoadingModul3 = false;
      });
      _notifySponsorMatching();
    }
  }

  void _notifySponsorMatching() {
    if (_allSponsors.isEmpty) return;
    final recommendations = MatchingCalculator.calculateRecommendations(
      event: _effectiveEvent,
      allSponsors: _allSponsors,
      kebutuhanList: _kebutuhanList,
    );
    if (recommendations.isEmpty) return;
    final top = recommendations.first;
    final topSponsor = SponsorRepository.instance.getSponsorById(top.idSponsor);
    NotificationRepository.instance.notifySponsorMatching(
      eventId: _effectiveEvent.idEvent.toString(),
      eventTitle: _effectiveEvent.judul,
      matchCount: recommendations.length,
      topScore: top.score,
      topSponsorName: topSponsor?.namaBrand,
    );
  }

  Future<void> _navigateToAddKebutuhan() async {
    final result = await Navigator.push<KebutuhanModel>(
      context,
      MaterialPageRoute(
        builder: (context) => FormKebutuhanScreen(event: _effectiveEvent),
      ),
    );

    if (result != null && mounted) {
      await _loadKebutuhanData();
      if (!mounted) return;
      _showKebutuhanSnackBar(
        'Kebutuhan "${result.deskripsi}" ditambahkan & skor sponsor diperbarui.',
        AppColors.success,
      );
    }
  }

  Future<void> _navigateToEditKebutuhan(KebutuhanModel item) async {
    final result = await Navigator.push<KebutuhanModel>(
      context,
      MaterialPageRoute(
        builder: (context) =>
            EditKebutuhanScreen(event: _effectiveEvent, kebutuhan: item),
      ),
    );

    if (result != null && mounted) {
      await _loadKebutuhanData();
      if (!mounted) return;
      _showKebutuhanSnackBar(
        'Kebutuhan "${result.deskripsi}" diperbarui & skor sponsor dihitung ulang.',
        AppColors.success,
      );
    }
  }

  Future<void> _confirmDeleteKebutuhan(KebutuhanModel item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Hapus Kebutuhan?',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
        content: Text(
          'Yakin ingin menghapus kebutuhan "${item.deskripsi}"? '
          'Skor rekomendasi sponsor akan dihitung ulang.',
          style: const TextStyle(fontSize: 13.5, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await KebutuhanRepository().delete(item.id);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
      return;
    }
    if (!mounted) return;
    await _loadKebutuhanData();
    if (!mounted) return;
    _showKebutuhanSnackBar(
      'Kebutuhan "${item.deskripsi}" dihapus & skor sponsor dihitung ulang.',
      AppColors.textPrimary,
    );
  }

  Future<void> _navigateToDaftarKebutuhan() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => DaftarKebutuhanScreen(event: _effectiveEvent),
      ),
    );
    if (mounted) {
      await _loadKebutuhanData();
    }
  }

  void _showKebutuhanSnackBar(String message, Color backgroundColor) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
        backgroundColor: backgroundColor,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final event = _event;
    if (event == null) {
      final error = _loadError;
      return Scaffold(
        appBar: AppBar(title: const Text('Detail Event')),
        body: Center(
          child: error == null
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error, textAlign: TextAlign.center),
                      TextButton(
                        onPressed: _loadEvent,
                        child: const Text('Coba lagi'),
                      ),
                    ],
                  ),
                ),
        ),
      );
    }
    final targetAudience = event.targetAudiences.isEmpty
        ? 'Belum ditentukan'
        : event.targetAudiences.join(', ');

    return PopScope<void>(
      canPop: !_deleting,
      child: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(
          backgroundColor: const Color(0xFFF8FAFC),
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            tooltip: 'Kembali',
            icon: const Icon(
              Icons.arrow_back,
              color: Color(0xFF0F172A),
              size: 22,
            ),
            onPressed: _deleting ? null : () => Navigator.pop(context),
          ),
          title: const Text(
            'Detail Event',
            style: TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
          centerTitle: false,
          titleSpacing: 0,
          actions: [
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Edit Event',
              onPressed: _deleting ? null : _editEvent,
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Hapus Event',
              onPressed: _deleting ? null : _deleteEvent,
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. TOP SUMMARY CARD (Identitas, 2x2 Grid + Kuota)
              if (_deleting) const LinearProgressIndicator(),
              _buildSummaryCard(
                judul: event.judul,
                kategoriUpper: event.statusLabel.toUpperCase(),
                kategori: event.kategori,
                tanggal: event.tanggalMulai,
                lokasi: event.lokasi,
                target: targetAudience,
                peserta: '${event.estimasiPeserta} Peserta',
                eventIcon: Icons.event_outlined,
              ),
              const SizedBox(height: 18),
              _buildSegmentedTabs(),
              const SizedBox(height: 16),
              if (_activeTab == 'Info') ...[
                EventPoster(url: event.posterEvent),
                const SizedBox(height: 16),
              ],
              _buildActiveTabContent(
                deskripsi: event.deskripsi,
                tanggalMulaiText: event.tanggalMulai,
                tanggalSelesaiText: event.tanggalSelesai,
                lokasiLengkapText: event.lokasi,
              ),
              const SizedBox(height: 28),
            ],
          ),
        ),
      ),
    );
  }

  // 1. Top Summary Card
  Widget _buildSummaryCard({
    required String judul,
    required String kategoriUpper,
    required String kategori,
    required String tanggal,
    required String lokasi,
    required String target,
    required String peserta,
    required IconData eventIcon,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFF1F5F9), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Baris: Ikon Squircle + [TEKNOLOGI & SAINS / Judul Event]
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  eventIcon,
                  color: const Color(0xFF2563EB),
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kategoriUpper,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF2563EB),
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      judul,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // 2x2 Info Grid
          Row(
            children: [
              // Box 1: Tanggal
              Expanded(
                child: _buildInfoGridBox(
                  icon: Icons.calendar_today_outlined,
                  iconColor: const Color(0xFF3B82F6),
                  label: 'Tanggal',
                  value: tanggal,
                ),
              ),
              const SizedBox(width: 10),
              // Box 2: Lokasi
              Expanded(
                child: _buildInfoGridBox(
                  icon: Icons.location_on_outlined,
                  iconColor: const Color(0xFFEA580C),
                  label: 'Lokasi',
                  value: lokasi,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              // Box 3: Kategori
              Expanded(
                child: _buildInfoGridBox(
                  icon: Icons.category_outlined,
                  iconColor: const Color(0xFF6366F1),
                  label: 'Kategori',
                  value: kategori,
                ),
              ),
              const SizedBox(width: 10),
              // Box 4: Target
              Expanded(
                child: _buildInfoGridBox(
                  icon: Icons.groups_outlined,
                  iconColor: const Color(0xFF3B82F6),
                  label: 'Target',
                  value: target,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Box Full-Width: Estimasi Kuota
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F6FB),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.assignment_ind_outlined,
                  size: 20,
                  color: Color(0xFFEA580C),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Estimasi Kuota',
                      style: TextStyle(
                        fontSize: 11,
                        color: Color(0xFF64748B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      peserta,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoGridBox({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F6FB),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF64748B),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 2. Segmented Tab Bar: [Info]  [Kebutuhan]  [Sponsor]  [Proposal]
  Widget _buildSegmentedTabs() {
    final tabs = ['Info', 'Kebutuhan', 'Sponsor', 'Proposal'];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFF1F5F9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: tabs.map((t) {
          final isSelected = _activeTab == t;
          return Expanded(
            child: InkWell(
              onTap: () {
                setState(() => _activeTab = t);
              },
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF2F65F6)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                ),
                alignment: Alignment.center,
                child: Text(
                  t,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected ? Colors.white : const Color(0xFF475569),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // 3. Tab Content
  Widget _buildActiveTabContent({
    required String deskripsi,
    required String tanggalMulaiText,
    required String tanggalSelesaiText,
    required String lokasiLengkapText,
  }) {
    if (_activeTab == 'Info') {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFF1F5F9), width: 1.5),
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
          children: [
            // DESKRIPSI
            _buildDetailSectionLabel('DESKRIPSI'),
            const SizedBox(height: 6),
            Text(
              deskripsi,
              style: const TextStyle(
                fontSize: 13.5,
                color: Color(0xFF334155),
                height: 1.5,
                fontWeight: FontWeight.w400,
              ),
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
            const SizedBox(height: 16),

            // TANGGAL MULAI
            _buildDetailSectionLabel('TANGGAL MULAI'),
            const SizedBox(height: 6),
            Text(
              tanggalMulaiText,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
            const SizedBox(height: 16),

            // TANGGAL SELESAI
            _buildDetailSectionLabel('TANGGAL SELESAI'),
            const SizedBox(height: 6),
            Text(
              tanggalSelesaiText,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
            const SizedBox(height: 16),

            // LOKASI
            _buildDetailSectionLabel('LOKASI'),
            const SizedBox(height: 6),
            Text(
              lokasiLengkapText,
              style: const TextStyle(
                fontSize: 13.5,
                color: Color(0xFF334155),
                height: 1.4,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      );
    }

    if (_activeTab == 'Kebutuhan') {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFF1F5F9)),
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
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Kebutuhan Sponsorship (Modul 2)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ),
                TextButton(
                  onPressed: _navigateToDaftarKebutuhan,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Kelola',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${_kebutuhanList.length} Item',
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_kebutuhanList.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Text(
                  'Belum ada kebutuhan sponsorship untuk event ini.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
              )
            else
              ..._kebutuhanList.map(
                (item) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildNeedItem(item),
                ),
              ),
            const SizedBox(height: 8),

            // Tombol Buka Layar Tambah Kebutuhan Event
            InkWell(
              onTap: _navigateToAddKebutuhan,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 13),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFFBFDBFE),
                    width: 1.2,
                  ),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.add_circle_outline_rounded,
                      color: Color(0xFF2563EB),
                      size: 20,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Tambah Kebutuhan Event',
                      style: TextStyle(
                        color: Color(0xFF2563EB),
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_activeTab == 'Sponsor') {
      return _buildSponsorTab();
    }

    // Tab Proposal (Tracking status proposal terhubung)
    return _buildProposalTab();
  }

  Future<void> _handleToggleSaveSponsor(String sponsorId) async {
    final eventId = _effectiveEvent.idEvent.toString();
    try {
      final isSaved = await SponsorRepository.instance.toggleSaveSponsor(
        eventId,
        sponsorId,
      );
      if (mounted) {
        setState(() {
          _savedSponsorsMap[sponsorId] = isSaved;
        });
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isSaved
                  ? 'Sponsor berhasil disimpan ke daftar sasaran!'
                  : 'Sponsor dihapus dari sasaran.',
            ),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceFirst('Bad state: ', '')),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
      }
    }
  }

  Widget _buildSponsorTab() {
    if (_isLoadingModul3) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }

    final recommendations = MatchingCalculator.calculateRecommendations(
      event: _effectiveEvent,
      allSponsors: _allSponsors,
      kebutuhanList: _kebutuhanList,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFF1F5F9)),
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
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Rekomendasi Sponsor',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${recommendations.length} Cocok',
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Kalkulasi otomatis (P1: Kategori 40 poin + P2: Audience 30 poin + P3: Kebutuhan 30 poin). Ambang tampil Skor \u2265 40.',
            style: const TextStyle(
              fontSize: 11.5,
              color: Color(0xFF64748B),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),

          if (recommendations.isEmpty) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Center(
                child: Text(
                  'Belum ada sponsor yang mencapai ambang kecocokan (\u2265 40 poin). Coba tambahkan variasi kebutuhan sponsorship event.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ),
            ),
          ] else ...[
            ...recommendations.map((rec) {
              final sponsor = rec.sponsor!;
              final isSaved = _savedSponsorsMap[sponsor.idSponsor] == true;

              Color badgeColor;
              Color badgeTextColor;
              if (rec.score >= 75) {
                badgeColor = const Color(0xFFD1FAE5);
                badgeTextColor = const Color(0xFF059669);
              } else if (rec.score >= 50) {
                badgeColor = const Color(0xFFFEF3C7);
                badgeTextColor = const Color(0xFFD97706);
              } else {
                badgeColor = const Color(0xFFFEE2E2);
                badgeTextColor = const Color(0xFFDC2626);
              }

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // Avatar Initials
                        Container(
                          width: 44,
                          height: 44,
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
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                sponsor.namaBrand,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                sponsor.industri,
                                style: const TextStyle(
                                  color: Color(0xFF64748B),
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: isSaved
                              ? 'Hapus bookmark'
                              : 'Simpan bookmark',
                          icon: Icon(
                            isSaved
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_outline_rounded,
                            color: isSaved
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF94A3B8),
                            size: 22,
                          ),
                          onPressed: () =>
                              _handleToggleSaveSponsor(sponsor.idSponsor),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Alasan matching
                    Text(
                      rec.alasanMatching,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF2563EB),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Progress & Score row
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: rec.scoreFraction,
                              backgroundColor: const Color(0xFFE2E8F0),
                              valueColor: AlwaysStoppedAnimation<Color>(
                                rec.score >= 75
                                    ? const Color(0xFF10B981)
                                    : (rec.score >= 50
                                          ? const Color(0xFFF59E0B)
                                          : const Color(0xFFEF4444)),
                              ),
                              minHeight: 5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${rec.label} (${rec.score}%)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: badgeTextColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Tombol Detail Profil Sponsor & Ajukan Proposal
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              side: const BorderSide(color: Color(0xFF2563EB)),
                            ),
                            onPressed: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => SponsorDetailScreen(
                                    sponsor: sponsor,
                                    score: rec,
                                    event: _effectiveEvent,
                                  ),
                                ),
                              );
                              _loadModul3Data();
                            },
                            child: const Text(
                              'Profil Sponsor',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF2563EB),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () async {
                              final changed =
                                  await FormProposalScreen.openForSponsor(
                                    context,
                                    event: _effectiveEvent,
                                    sponsor: sponsor,
                                  );
                              if (changed) {
                                _loadModul3Data();
                              }
                            },
                            child: const Text(
                              'Ajukan Proposal',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildProposalTab() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFF1F5F9)),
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
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Proposal Terhubung',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${_eventProposals.length} Diajukan',
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (_eventProposals.isEmpty) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Center(
                child: Text(
                  'Belum ada proposal yang diajukan untuk event ini.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ),
            ),
          ] else ...[
            ..._eventProposals.map((p) {
              Color badgeColor;
              Color badgeTextColor;
              switch (p.status) {
                case AppConstants.statusProposalAccepted:
                  badgeColor = const Color(0xFFD1FAE5);
                  badgeTextColor = const Color(0xFF059669);
                  break;
                case AppConstants.statusProposalPending:
                  badgeColor = const Color(0xFFFEF3C7);
                  badgeTextColor = const Color(0xFFD97706);
                  break;
                case AppConstants.statusProposalRejected:
                  badgeColor = const Color(0xFFFEE2E2);
                  badgeTextColor = const Color(0xFFDC2626);
                  break;
                case AppConstants.statusProposalCancelled:
                  badgeColor = const Color(0xFFF1F5F9);
                  badgeTextColor = const Color(0xFF64748B);
                  break;
                default:
                  badgeColor = const Color(0xFFF1F5F9);
                  badgeTextColor = const Color(0xFF64748B);
              }

              return InkWell(
                onTap: () async {
                  final isDraft = p.status == AppConstants.statusProposalDraft;
                  final changed = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (context) => isDraft
                          ? FormProposalScreen(
                              event: _effectiveEvent,
                              existingDraft: p,
                            )
                          : ProposalDetailScreen(proposal: p),
                    ),
                  );
                  if (changed == true) {
                    _loadModul3Data();
                  }
                },
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.description_outlined,
                        color: AppColors.primary,
                        size: 28,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.sponsorName ?? 'Sponsor Mitra',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'ID: ${p.id} • ${p.jenisKebutuhan ?? "Dana"}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          p.status,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: badgeTextColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildDetailSectionLabel(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: Color(0xFF64748B),
        letterSpacing: 0.5,
      ),
    );
  }

  Widget _buildNeedItem(KebutuhanModel item) {
    final isTerbuka = item.status == AppConstants.statusKebutuhanTerbuka;
    final valueText =
        item.satuanKeterangan ?? 'Estimasi: Rp ${item.nilai.toInt()}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.deskripsi,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${item.jenis} • $valueText',
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: isTerbuka
                  ? const Color(0xFFEFF6FF)
                  : const Color(0xFFD1FAE5),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              item.status,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.bold,
                color: isTerbuka
                    ? const Color(0xFF2563EB)
                    : const Color(0xFF059669),
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Edit kebutuhan',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: const Icon(
              Icons.edit_outlined,
              size: 17,
              color: AppColors.primary,
            ),
            onPressed: () => _navigateToEditKebutuhan(item),
          ),
          IconButton(
            tooltip: 'Hapus kebutuhan',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: const Icon(
              Icons.delete_outline_rounded,
              size: 17,
              color: AppColors.error,
            ),
            onPressed: () => _confirmDeleteKebutuhan(item),
          ),
        ],
      ),
    );
  }
}
