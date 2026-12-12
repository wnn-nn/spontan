import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import '../constants/app_colors.dart';
import '../camera/camera_capture_dialog.dart';

/// Jenis berkas yang didukung oleh [FileUploadWidget].
enum FileUploadMode {
  /// Dokumen proposal berformat `.pdf` (maks. 10 MB, PRD v1.1 §3.1.D).
  pdf,

  /// Gambar poster/foto berformat `.jpg`, `.jpeg`, `.png` (maks. 5 MB, PRD v1.1 §3.1.B.7).
  image,
}

/// Representasi file lokal yang dipilih pengguna melalui kamera, galeri, atau file picker.
class PickedUploadFile {
  final String path;
  final String name;
  final int sizeInBytes;
  final Uint8List? imageBytes;

  const PickedUploadFile({
    required this.path,
    required this.name,
    required this.sizeInBytes,
    this.imageBytes,
  });

  String get extension =>
      p.extension(name.isNotEmpty ? name : path).toLowerCase();

  String get formattedSize {
    if (sizeInBytes < 1024) return '$sizeInBytes B';
    final kb = sizeInBytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(2)} MB';
  }
}

/// Widget reusable untuk unggah dokumen PDF atau gambar dari kamera/galeri perangkat.
class FileUploadWidget extends StatefulWidget {
  static const int maxPdfSizeBytes = 10 * 1024 * 1024; // 10 MB
  static const int maxImageSizeBytes = 5 * 1024 * 1024; // 5 MB

  final FileUploadMode mode;
  final String label;
  final String? helperText;
  final PickedUploadFile? initialFile;
  final ValueChanged<PickedUploadFile?> onFileChanged;
  final String? errorText;
  final bool enabled;
  final ValueChanged<bool>? onPickingChanged;

  /// Callback opsional untuk keperluan pengujian unit/widget tanpa hardware.
  final Future<PickedUploadFile?> Function()? onPickPdfOverride;
  final Future<PickedUploadFile?> Function(ImageSource source)?
  onPickImageOverride;

  const FileUploadWidget({
    super.key,
    required this.mode,
    required this.label,
    required this.onFileChanged,
    this.helperText,
    this.initialFile,
    this.errorText,
    this.enabled = true,
    this.onPickingChanged,
    this.onPickPdfOverride,
    this.onPickImageOverride,
  });

  @override
  State<FileUploadWidget> createState() => _FileUploadWidgetState();
}

class _FileUploadWidgetState extends State<FileUploadWidget> {
  final ImagePicker _imagePicker = ImagePicker();

  PickedUploadFile? _selectedFile;
  String? _localError;
  bool _isPicking = false;

  @override
  void initState() {
    super.initState();
    _selectedFile = widget.initialFile;
  }

  @override
  void didUpdateWidget(covariant FileUploadWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFile != oldWidget.initialFile) {
      _selectedFile = widget.initialFile;
    }
  }

  Future<void> _pickPdf() async {
    if (!widget.enabled || _isPicking) return;
    setState(() {
      _isPicking = true;
      _localError = null;
    });

    try {
      PickedUploadFile? picked;
      if (widget.onPickPdfOverride != null) {
        picked = await widget.onPickPdfOverride!();
      } else {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
        );
        if (result != null && result.files.isNotEmpty) {
          final file = result.files.single;
          final path = file.path;
          if (path != null && path.isNotEmpty) {
            picked = PickedUploadFile(
              path: path,
              name: file.name,
              sizeInBytes: file.size,
            );
          }
        }
      }

      if (!mounted) return;
      if (picked != null) {
        _validateAndSetFile(picked);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _localError = 'Gagal memilih dokumen PDF: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isPicking = false);
      }
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    if (!widget.enabled || _isPicking) return;
    setState(() {
      _isPicking = true;
      _localError = null;
    });
    widget.onPickingChanged?.call(true);

    try {
      final picker = widget.onPickImageOverride ?? _readPickedImage;
      final picked = await picker(source);
      if (mounted && picked != null) {
        _validateAndSetFile(picked);
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _localError = error.message);
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() {
          _localError = switch (error.code) {
            'camera_access_denied' || 'camera_access_restricted' =>
              'Izinkan akses kamera di Pengaturan atau pilih foto dari galeri.',
            'photo_access_denied' || 'photo_access_restricted' =>
              'Izinkan akses foto di Pengaturan atau ambil foto dengan kamera.',
            'no_available_camera' =>
              'Kamera tidak tersedia. Pilih foto dari galeri.',
            _ => 'Foto gagal dipilih. Coba lagi atau gunakan sumber lain.',
          };
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _localError = 'Foto tidak dapat dibuka. Pilih foto lain.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isPicking = false);
        widget.onPickingChanged?.call(false);
      }
    }
  }

  Future<PickedUploadFile?> _readPickedImage(ImageSource source) async {
    final PickedUploadFile file;
    final Future<Uint8List> Function() readBytes;
    if (kIsWeb && source == ImageSource.camera) {
      final bytes = await showCameraCaptureDialog(context);
      if (bytes == null || !mounted) return null;
      final name = 'poster-${DateTime.now().millisecondsSinceEpoch}.jpg';
      file = PickedUploadFile(
        path: name,
        name: name,
        sizeInBytes: bytes.length,
      );
      readBytes = () async => bytes;
    } else {
      final image = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 82,
        preferredCameraDevice: CameraDevice.rear,
        requestFullMetadata: false,
      );
      if (image == null) return null;
      file = PickedUploadFile(
        path: image.path,
        name: image.name.isNotEmpty ? image.name : p.basename(image.path),
        sizeInBytes: await image.length(),
      );
      readBytes = image.readAsBytes;
    }
    final error = _imageValidationError(file);
    if (error != null) throw FormatException(error);

    final bytes = await readBytes();
    if (bytes.length > FileUploadWidget.maxImageSizeBytes) {
      throw const FormatException('Ukuran gambar maksimal 5 MB.');
    }
    final signature = file.extension == '.png'
        ? const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]
        : const [0xff, 0xd8, 0xff];
    if (bytes.length < signature.length ||
        !Iterable<int>.generate(signature.length)
            .every((index) => bytes[index] == signature[index])) {
      throw const FormatException('Pilih foto JPG, JPEG, atau PNG yang valid.');
    }
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 320);
    try {
      final preview = await codec.getNextFrame();
      preview.image.dispose();
    } finally {
      codec.dispose();
    }
    return PickedUploadFile(
      path: file.path,
      name: file.name,
      sizeInBytes: bytes.length,
      imageBytes: bytes,
    );
  }

  String? _imageValidationError(PickedUploadFile file) {
    if (!const {'.jpg', '.jpeg', '.png'}.contains(file.extension)) {
      return 'Format gambar harus .jpg, .jpeg, atau .png.';
    }
    if (file.sizeInBytes > FileUploadWidget.maxImageSizeBytes) {
      return 'Ukuran gambar maksimal 5 MB.';
    }
    if (file.sizeInBytes <= 0) return 'Foto kosong. Pilih foto lain.';
    return null;
  }

  void _validateAndSetFile(PickedUploadFile file) {
    final ext = file.extension;
    if (widget.mode == FileUploadMode.pdf) {
      if (ext != '.pdf') {
        setState(() {
          _localError = 'Dokumen proposal wajib berformat .pdf.';
        });
        return;
      }
      if (file.sizeInBytes > FileUploadWidget.maxPdfSizeBytes) {
        setState(() {
          _localError = 'Ukuran dokumen PDF maksimal 10 MB.';
        });
        return;
      }
    } else {
      final error = _imageValidationError(file);
      if (error != null) {
        setState(() => _localError = error);
        return;
      }
    }

    setState(() {
      _selectedFile = file;
      _localError = null;
    });
    widget.onFileChanged(file);
  }

  void _clearFile() {
    if (!widget.enabled || _isPicking) return;
    setState(() {
      _selectedFile = null;
      _localError = null;
    });
    widget.onFileChanged(null);
  }

  @override
  Widget build(BuildContext context) {
    final displayError = _localError ?? widget.errorText;
    final hasError = displayError != null && displayError.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: hasError ? AppColors.error : AppColors.border,
              width: hasError ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    widget.mode == FileUploadMode.pdf
                        ? Icons.picture_as_pdf_rounded
                        : Icons.image_outlined,
                    size: 20,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.label,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              if (widget.helperText != null) ...[
                const SizedBox(height: 4),
                Text(
                  widget.helperText!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (_selectedFile != null) ...[
                if (_selectedFile!.imageBytes case final bytes?) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      bytes,
                      width: double.infinity,
                      height: 160,
                      cacheWidth: 640,
                      fit: BoxFit.contain,
                      semanticLabel: 'Pratinjau foto poster',
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                _buildSelectedFilePreview(_selectedFile!),
                const SizedBox(height: 10),
              ],
              if (_isPicking)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                )
              else
                _buildActionButtons(),
            ],
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              displayError,
              style: const TextStyle(color: AppColors.error, fontSize: 12),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSelectedFilePreview(PickedUploadFile file) {
    final isImage = widget.mode == FileUploadMode.image;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Row(
        children: [
          if (!isImage) ...[
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: const Color(0xFFFEE2E2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.picture_as_pdf_rounded,
                color: Color(0xFFDC2626),
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  file.formattedSize,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: isImage ? 'Hapus foto' : 'Hapus berkas',
            onPressed: widget.enabled && !_isPicking ? _clearFile : null,
            icon: const Icon(
              Icons.close_rounded,
              size: 18,
              color: AppColors.error,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtons() {
    if (widget.mode == FileUploadMode.pdf) {
      return SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: widget.enabled ? _pickPdf : null,
          icon: const Icon(Icons.upload_file_rounded, size: 18),
          label: Text(
            _selectedFile == null ? 'Pilih Dokumen PDF' : 'Ganti Dokumen PDF',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            side: const BorderSide(color: AppColors.primary),
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: widget.enabled
              ? () => _pickImage(ImageSource.camera)
              : null,
          icon: const Icon(Icons.camera_alt_outlined, size: 18),
          label: Text(
            _selectedFile == null ? 'Ambil Foto' : 'Ambil Ulang Foto',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            side: const BorderSide(color: AppColors.primary),
            padding: const EdgeInsets.symmetric(vertical: 11),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: widget.enabled
              ? () => _pickImage(ImageSource.gallery)
              : null,
          icon: const Icon(Icons.photo_library_outlined, size: 18),
          label: Text(
            _selectedFile == null ? 'Pilih dari Galeri' : 'Ganti dari Galeri',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            side: const BorderSide(color: AppColors.primary),
            padding: const EdgeInsets.symmetric(vertical: 11),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ],
    );
  }
}
