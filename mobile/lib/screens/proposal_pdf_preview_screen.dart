import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:printing/printing.dart';

import '../core/constants/api_constants.dart';
import '../core/constants/app_colors.dart';

/// Layar pratinjau dokumen PDF proposal (dari server `/api/proposal-documents/...`
/// maupun file lokal perangkat).
class ProposalPdfPreviewScreen extends StatefulWidget {
  final String fileReference;
  final String? title;
  final Future<Uint8List> Function(String reference)? bytesLoaderOverride;

  const ProposalPdfPreviewScreen({
    super.key,
    required this.fileReference,
    this.title,
    this.bytesLoaderOverride,
  });

  static Uri? resolveDocumentUrl(String rawReference) {
    final reference = rawReference.trim();
    if (reference.isEmpty) return null;

    if (reference.startsWith('proposal-documents/')) {
      return Uri.tryParse('${ApiConstants.baseUrl}/$reference');
    }
    if (reference.startsWith('/api/proposal-documents/')) {
      final serverRoot = ApiConstants.baseUrl.replaceFirst(RegExp(r'/api$'), '');
      return Uri.tryParse('$serverRoot$reference');
    }

    final uri = Uri.tryParse(reference);
    if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty) {
      return uri;
    }
    return null;
  }

  @override
  State<ProposalPdfPreviewScreen> createState() =>
      _ProposalPdfPreviewScreenState();
}

class _ProposalPdfPreviewScreenState extends State<ProposalPdfPreviewScreen> {
  Uint8List? _pdfBytes;
  String? _errorMessage;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadPdf();
  }

  Future<void> _loadPdf() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      Uint8List bytes;
      if (widget.bytesLoaderOverride != null) {
        bytes = await widget.bytesLoaderOverride!(widget.fileReference);
      } else {
        bytes = await _fetchOrReadBytes(widget.fileReference);
      }

      if (bytes.isEmpty) {
        throw Exception('File PDF kosong atau tidak valid.');
      }

      if (!mounted) return;
      setState(() {
        _pdfBytes = bytes;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  Future<Uint8List> _fetchOrReadBytes(String reference) async {
    final uri = ProposalPdfPreviewScreen.resolveDocumentUrl(reference);
    if (uri != null) {
      final response = await http
          .get(uri)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 200) {
        return response.bodyBytes;
      }
      throw Exception(
        'Gagal mengunduh PDF dari server (HTTP ${response.statusCode}).',
      );
    }

    if (!kIsWeb) {
      final localFile = File(reference);
      if (await localFile.exists()) {
        return await localFile.readAsBytes();
      }
    }

    throw Exception(
      'File PDF tidak ditemukan di perangkat maupun di server.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final fileName = p.basename(widget.fileReference);
    final screenTitle = widget.title?.trim().isNotEmpty == true
        ? widget.title!
        : fileName;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 20,
            color: AppColors.textPrimary,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          screenTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: _isLoading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text(
                    'Memuat pratinjau dokumen PDF...',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            )
          : _errorMessage != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.picture_as_pdf_outlined,
                          size: 48,
                          color: AppColors.error,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: AppColors.textSecondary,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: _loadPdf,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              : PdfPreview(
                  build: (_) async => _pdfBytes!,
                  pdfFileName: fileName,
                  canChangePageFormat: false,
                  canChangeOrientation: false,
                  canDebug: false,
                  allowPrinting: true,
                  allowSharing: true,
                ),
    );
  }
}
