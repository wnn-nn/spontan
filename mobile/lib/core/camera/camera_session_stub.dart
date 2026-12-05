import 'camera_session.dart';

CameraSession createCameraSession() => throw const CameraCaptureFailure(
  'Pratinjau webcam hanya tersedia di browser. Gunakan kamera perangkat atau pilih foto dari galeri.',
);
