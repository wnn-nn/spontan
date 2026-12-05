import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import 'camera_session.dart';
import 'camera_session_factory.dart';

Future<Uint8List?> showCameraCaptureDialog(
  BuildContext context, {
  CameraSession Function()? sessionFactory,
}) => showDialog<Uint8List>(
  context: context,
  barrierDismissible: false,
  builder: (_) => CameraCaptureDialog(sessionFactory: sessionFactory),
);

class CameraCaptureDialog extends StatefulWidget {
  final CameraSession Function()? sessionFactory;
  const CameraCaptureDialog({super.key, this.sessionFactory});

  @override
  State<CameraCaptureDialog> createState() => _CameraCaptureDialogState();
}

class _CameraCaptureDialogState extends State<CameraCaptureDialog>
    with WidgetsBindingObserver {
  CameraSession? _session;
  Uint8List? _photo;
  String? _error;
  bool _opening = true;
  bool _takingPhoto = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _openCamera();
  }

  Future<void> _openCamera() async {
    final generation = ++_generation;
    _session?.stop();
    setState(() {
      _session = null;
      _photo = null;
      _error = null;
      _opening = true;
    });
    try {
      final session = (widget.sessionFactory ?? createCameraSession)();
      _session = session;
      await session.start();
      if (!mounted || generation != _generation) {
        session.stop();
        return;
      }
      setState(() => _opening = false);
    } catch (error) {
      if (!mounted || generation != _generation) return;
      _session?.stop();
      setState(() {
        _opening = false;
        _error = _message(error);
      });
    }
  }

  String _message(Object error) => error is CameraCaptureFailure
      ? error.message
      : 'Kamera gagal diakses. Coba lagi atau pilih foto dari galeri.';

  Future<void> _capture() async {
    final session = _session;
    if (session == null || _opening || _takingPhoto) return;
    final generation = _generation;
    setState(() => _takingPhoto = true);
    try {
      final bytes = await session.capture();
      if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
        throw const CameraCaptureFailure(
          'Foto harus berisi gambar JPG maksimal 5 MB. Silakan ambil ulang.',
        );
      }
      if (!mounted || generation != _generation) return;
      setState(() => _photo = bytes);
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() => _error = _message(error));
    } finally {
      session.stop();
      if (mounted && generation == _generation) {
        setState(() => _takingPhoto = false);
      }
    }
  }

  void _close([Uint8List? bytes]) {
    _generation++;
    _session?.stop();
    Navigator.of(context).pop(bytes);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if (_photo != null || _error != null) return;
      _generation++;
      _session?.stop();
      setState(() {
        _opening = false;
        _takingPhoto = false;
        _error = 'Kamera dijeda ketika aplikasi tidak aktif. Tekan Coba Lagi untuk membuka kamera.';
      });
    }
  }

  @override
  void dispose() {
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    _session?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    final error = _error;
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          const Expanded(child: Text('Ambil Foto Poster')),
          IconButton(
            tooltip: 'Tutup kamera',
            onPressed: _close,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    error,
                    style: const TextStyle(color: AppColors.error),
                  ),
                )
              else
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: ColoredBox(
                      color: Colors.black,
                      child: photo != null
                          ? Image.memory(
                              photo,
                              fit: BoxFit.contain,
                              semanticLabel: 'Hasil foto kamera',
                            )
                          : Stack(
                              fit: StackFit.expand,
                              children: [
                                if (_session != null) _session!.buildPreview(),
                                if (_opening || _takingPhoto)
                                  const Center(
                                    child: CircularProgressIndicator(),
                                  ),
                              ],
                            ),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                photo == null
                    ? 'Hanya kamera yang digunakan. Mikrofon tidak diaktifkan.'
                    : 'Periksa foto sebelum digunakan sebagai poster.',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _close, child: const Text('Batal')),
        if (photo != null || error != null)
          OutlinedButton(
            onPressed: _openCamera,
            child: Text(error == null ? 'Ulangi' : 'Coba Lagi'),
          ),
        if (photo != null)
          FilledButton(
            onPressed: () => _close(photo),
            child: const Text('Gunakan Foto'),
          )
        else if (error == null)
          FilledButton.icon(
            onPressed: _opening || _takingPhoto ? null : _capture,
            icon: const Icon(Icons.camera_alt_outlined),
            label: const Text('Ambil Foto'),
          ),
      ],
    );
  }
}
