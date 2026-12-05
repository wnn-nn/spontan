import 'dart:typed_data';

import 'package:flutter/widgets.dart';

/// A single camera opening. A stopped session is never reused.
abstract class CameraSession {
  Future<void> start();
  Widget buildPreview();
  Future<Uint8List> capture();
  void stop();
}

class CameraCaptureFailure implements Exception {
  final String message;
  const CameraCaptureFailure(this.message);
}

String browserCameraErrorMessage(String? name) => switch (name) {
  'NotAllowedError' || 'PermissionDeniedError' || 'SecurityError' => 'Izin kamera ditolak. Izinkan kamera untuk situs ini melalui pengaturan Chrome, lalu coba lagi atau pilih dari galeri.',
  'NotFoundError' || 'DevicesNotFoundError' || 'OverconstrainedError' =>
    'Kamera tidak tersedia. Sambungkan webcam atau pilih foto dari galeri.',
  'NotReadableError' || 'TrackStartError' || 'AbortError' => 'Kamera tidak dapat diakses. Tutup aplikasi lain yang memakai kamera, lalu coba lagi.',
  _ => 'Kamera gagal dibuka. Coba lagi atau pilih foto dari galeri.',
};
