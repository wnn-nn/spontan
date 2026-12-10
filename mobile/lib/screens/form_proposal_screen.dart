import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core/constants/app_colors.dart';
import '../core/widgets/file_upload_widget.dart';
import '../models/app_constants.dart';
import '../models/event_model.dart';
import '../models/proposal_model.dart';
import '../models/sponsor_model.dart';
import '../repositories/proposal_repository.dart';
import 'proposal_detail_screen.dart';

/// Layar Form Pembuatan, Edit Draft, Hapus Draft, dan Pengiriman Proposal (FR-M2-01, FR-M2-03, FR-M2-04).
///
/// Mengembalikan `true` via [Navigator.pop] apabila data proposal berubah
/// (tersimpan sebagai draft, terkirim menjadi `Pending`, atau draft dihapus).
class FormProposalScreen extends StatefulWidget {
  final EventModel? event;
  final SponsorModel? sponsor;
  final ProposalModel? existingDraft;
  final Future<PickedUploadFile?> Function()? onPickPdfOverride;

  /// Membuka form proposal untuk [event] & [sponsor], atau mengarahkan ke
  /// draft/detail yang sudah ada bila proposal belum selesai/ditolak.
  static Future<bool> openForSponsor(
    BuildContext context, {
    required EventModel? event,
    required SponsorModel sponsor,
  }) async {
    final eventId = event?.idEvent.toString() ?? '1';
    final existing = await ProposalRepository.instance
        .findActiveOrDraftForSponsor(
          eventId: eventId,
          sponsorId: sponsor.idSponsor,
        );
    if (!context.mounted) return false;

    if (existing != null) {
      final isDraft = existing.status == AppConstants.statusProposalDraft;
      final openExisting = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Text(
            isDraft ? 'Draft Proposal Sudah Ada' : 'Proposal Sudah Diajukan',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
          ),
          content: Text(
            isDraft
                ? 'Sudah ada draft proposal untuk "${sponsor.namaBrand}" pada event ini. Buka draft tersebut untuk melanjutkan?'
                : 'Proposal untuk "${sponsor.namaBrand}" pada event ini sudah berstatus ${existing.status}.',
            style: const TextStyle(fontSize: 13.5, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Tutup'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(isDraft ? 'Buka Draft' : 'Lihat Proposal'),
            ),
          ],
        ),
      );

      if (openExisting == true && context.mounted) {
        final changed = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => isDraft
                ? FormProposalScreen(
                    event: event,
                    sponsor: sponsor,
                    existingDraft: existing,
                  )
                : ProposalDetailScreen(proposal: existing),
          ),
        );
        return changed == true;
      }
      return false;
    }

    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => FormProposalScreen(event: event, sponsor: sponsor),
      ),
    );
    return changed == true;
  }

  const FormProposalScreen({
    super.key,
    this.event,
    this.sponsor,
    this.existingDraft,
    this.onPickPdfOverride,
  });

  @override
  State<FormProposalScreen> createState() => _FormProposalScreenState();
}

class _FormProposalScreenState extends State<FormProposalScreen> {
  final _formKey = GlobalKey<FormState>();
  final _isiProposalController = TextEditingController();
  final ProposalRepository _repository = ProposalRepository.instance;

  String _selectedJenisKebutuhan = AppConstants.jenisKebutuhanDana;
  PickedUploadFile? _selectedPdf;
  String? _pdfError;
  bool _isSubmitting = false;

  bool get _isEditDraft => widget.existingDraft != null;

  bool get _canDeleteDraft =>
      _isEditDraft &&
      widget.existingDraft!.status == AppConstants.statusProposalDraft;

  String get _eventId =>
      widget.event?.idEvent.toString() ?? widget.existingDraft?.eventId ?? '1';

  String get _eventName =>
      widget.event?.judul ??
      widget.existingDraft?.eventName ??
      'Seminar Teknologi Kampus';

  String get _sponsorId =>
      widget.sponsor?.idSponsor ??
      widget.existingDraft?.sponsorId ??
      'SPON-001';

  String get _sponsorName =>
      widget.sponsor?.namaBrand ??
      widget.existingDraft?.sponsorName ??
      'Sponsor Mitra';

  @override
  void initState() {
    super.initState();
    final draft = widget.existingDraft;
    if (draft != null) {
      _isiProposalController.text = draft.isiProposal;
      if (draft.jenisKebutuhan != null &&
          AppConstants.jenisKebutuhanOptions.contains(draft.jenisKebutuhan)) {
        _selectedJenisKebutuhan = draft.jenisKebutuhan!;
      }
      if (draft.fileDokumen != null && draft.fileDokumen!.trim().isNotEmpty) {
        final filePath = draft.fileDokumen!.trim();
        _selectedPdf = PickedUploadFile(
          path: filePath,
          name: p.basename(filePath),
          sizeInBytes: 0,
        );
      }
    }
  }

  @override
  void dispose() {
    _isiProposalController.dispose();
    super.dispose();
  }

  String? _validateIsiProposal(String? value) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) {
      return 'Isi pengantar proposal wajib diisi.';
    }
    if (trimmed.length < 20) {
      return 'Isi proposal minimal 20 karakter.';
    }
    if (trimmed.length > 1000) {
      return 'Isi proposal maksimal 1000 karakter.';
    }
    return null;
  }

  Future<void> _saveProposal({required bool submitImmediately}) async {
    final isFormValid = _formKey.currentState!.validate();
    final hasPdf = _selectedPdf != null;

    if (submitImmediately && !hasPdf) {
      setState(() {
        _pdfError = 'Dokumen proposal (.pdf) wajib diunggah sebelum mengirim.';
      });
    } else {
      setState(() => _pdfError = null);
    }

    if (!isFormValid || (submitImmediately && !hasPdf)) {
      return;
    }

    if (!_isEditDraft) {
      final existing = await _repository.findActiveOrDraftForSponsor(
        eventId: _eventId,
        sponsorId: _sponsorId,
      );
      if (existing != null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Proposal untuk $_sponsorName pada event ini sudah ada (Status: ${existing.status}).',
            ),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
    }

    setState(() => _isSubmitting = true);

    try {
      final now = DateTime.now();
      final draftId =
          widget.existingDraft?.id ?? 'PROP-${now.millisecondsSinceEpoch}';

      final baseProposal = ProposalModel(
        id: draftId,
        eventId: _eventId,
        sponsorId: _sponsorId,
        sponsorName: _sponsorName,
        eventName: _eventName,
        jenisKebutuhan: _selectedJenisKebutuhan,
        isiProposal: _isiProposalController.text.trim(),
        fileDokumen: _selectedPdf?.path,
        status: AppConstants.statusProposalDraft,
        tanggalKirim: null,
        catatanSponsor: widget.existingDraft?.catatanSponsor,
        alasanPembatalan: widget.existingDraft?.alasanPembatalan,
        statusDiperbaruiPada: now,
      );

      var savedId = draftId;
      if (_isEditDraft) {
        await _repository.update(baseProposal);
      } else {
        savedId = (await _repository.add(baseProposal)).id;
      }

      if (submitImmediately) {
        await _repository.submit(savedId);
      }

      if (!mounted) return;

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
              Expanded(
                child: Text(
                  submitImmediately
                      ? 'Proposal berhasil dikirim ke $_sponsorName (Status: Pending)!'
                      : 'Draft proposal berhasil disimpan.',
                ),
              ),
            ],
          ),
          backgroundColor: submitImmediately
              ? AppColors.success
              : AppColors.primary,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal memproses proposal: $e'),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _confirmDeleteDraft() async {
    if (!_canDeleteDraft || _isSubmitting) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Hapus Draft Proposal?',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
        content: Text(
          'Draft proposal untuk "$_sponsorName" akan dihapus permanen.',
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

    setState(() => _isSubmitting = true);
    await _repository.delete(widget.existingDraft!.id);
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Draft proposal berhasil dihapus.'),
        backgroundColor: AppColors.textPrimary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: AppColors.textPrimary,
            size: 20,
          ),
          onPressed: _isSubmitting ? null : () => Navigator.pop(context, false),
        ),
        title: Text(
          _isEditDraft ? 'Edit Draft Proposal' : 'Ajukan Proposal',
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        actions: [
          if (_canDeleteDraft)
            IconButton(
              tooltip: 'Hapus draft',
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: AppColors.error,
              ),
              onPressed: _isSubmitting ? null : _confirmDeleteDraft,
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildTargetInfoCard(),
              const SizedBox(height: 20),

              _buildFieldLabel(
                'Bentuk Dukungan yang Diajukan',
                isRequired: true,
              ),
              const SizedBox(height: 8),
              _buildJenisDropdown(),
              const SizedBox(height: 20),

              _buildFieldLabel(
                'Surat Pengantar / Isi Proposal',
                isRequired: true,
              ),
              const SizedBox(height: 8),
              _buildIsiProposalField(),
              const SizedBox(height: 20),

              _buildFieldLabel(
                'Dokumen Proposal Lengkap (PDF)',
                isRequired: true,
              ),
              const SizedBox(height: 8),
              FileUploadWidget(
                mode: FileUploadMode.pdf,
                label: 'Unggah File Proposal (.pdf)',
                helperText: 'Format wajib .pdf dengan ukuran maksimal 10 MB.',
                initialFile: _selectedPdf,
                errorText: _pdfError,
                enabled: !_isSubmitting,
                onPickPdfOverride: widget.onPickPdfOverride,
                onFileChanged: (file) {
                  setState(() {
                    _selectedPdf = file;
                    if (file != null) _pdfError = null;
                  });
                },
              ),
              const SizedBox(height: 28),

              _buildSubmitButtons(),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTargetInfoCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primarySurface),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.event_note_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _eventName,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(
                Icons.business_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tujuan Sponsor: $_sponsorName',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildJenisDropdown() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: _selectedJenisKebutuhan,
          items: AppConstants.jenisKebutuhanOptions.map((opt) {
            return DropdownMenuItem<String>(
              value: opt,
              child: Text(
                opt,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            );
          }).toList(),
          onChanged: _isSubmitting
              ? null
              : (val) {
                  if (val != null) {
                    setState(() => _selectedJenisKebutuhan = val);
                  }
                },
        ),
      ),
    );
  }

  Widget _buildIsiProposalField() {
    return TextFormField(
      controller: _isiProposalController,
      enabled: !_isSubmitting,
      maxLines: 5,
      minLines: 4,
      maxLength: 1000,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: _validateIsiProposal,
      style: const TextStyle(
        fontSize: 14,
        color: AppColors.textPrimary,
        height: 1.45,
      ),
      decoration: InputDecoration(
        hintText: 'Tuliskan surat pengantar singkat, tujuan acara, dan benefit yang ditawarkan ke sponsor (min. 20 karakter)...',
        hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13),
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.all(16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.error, width: 1.5),
        ),
      ),
    );
  }

  Widget _buildSubmitButtons() {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton.icon(
            onPressed: _isSubmitting
                ? null
                : () => _saveProposal(submitImmediately: true),
            icon: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.send_rounded, size: 18),
            label: Text(
              _isSubmitting ? 'Memproses...' : 'Kirim Proposal',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton.icon(
            onPressed: _isSubmitting
                ? null
                : () => _saveProposal(submitImmediately: false),
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text(
              'Simpan sebagai Draft',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: AppColors.primary),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFieldLabel(String label, {bool isRequired = false}) {
    return RichText(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
        ),
        children: isRequired
            ? const [
                TextSpan(
                  text: ' *',
                  style: TextStyle(
                    color: AppColors.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ]
            : [],
      ),
    );
  }
}
