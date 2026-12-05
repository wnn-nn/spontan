# spontan

## Kamera poster event

Jalankan backend sesuai README utama, lalu dari direktori `mobile`:

```powershell
flutter pub get
flutter run -d chrome
```

Pada Android, pilih perangkat yang tersambung dengan `flutter run -d <device-id>`.
`Ambil Foto` menggunakan kamera perangkat pada Android dan dialog webcam pada web.
Dialog web menyediakan pratinjau, ambil foto, gunakan foto, ulangi, dan batal.
Menutup dialog atau menyelesaikan pengambilan foto menghentikan semua track kamera;
izin yang baru diberikan setelah pembatalan juga langsung dilepas. Mikrofon tidak diminta.

Akses webcam membutuhkan izin kamera dan **HTTPS atau localhost**, sesuai
[dokumentasi getUserMedia](https://developer.mozilla.org/en-US/docs/Web/API/MediaDevices/getUserMedia).
HTTP pada alamat IP LAN biasa tidak memenuhi syarat tersebut. Jika izin ditolak,
aktifkan izin kamera situs di Chrome lalu tekan `Coba Lagi`, atau gunakan galeri.
Implementasi memakai `package:web` dan `HtmlElementView`; `image_picker` tetap dipakai
untuk kamera Android dan galeri. Atribut capture pada
[image_picker_for_web](https://pub.dev/packages/image_picker_for_web) mengikuti browser
sehingga tidak dapat menjamin webcam desktop terbuka.

Foto dan galeri melewati validasi JPG/JPEG/PNG maksimal 5 MB dan jalur unggah
multipart `poster_file` yang sama. Tautan gambar tetap tersedia dan poster opsional.
Membatalkan kamera mempertahankan isian form dan poster sebelumnya.

Pemeriksaan otomatis:

```powershell
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub --platform chrome test/web_camera_session_test.dart
```

Pada Flutter 3.47 Windows, jika runner Chrome gagal memuat CanvasKit, gunakan
`powershell -File tool/test_camera_web.ps1`. Script menyediakan salinan sementara
dua aset CanvasKit dari SDK, menjalankan tes, lalu menghapus file yang dibuatnya.
SDK tidak diubah. Tes Chrome memakai stream video sintetis di API browser asli;
tetap periksa kamera fisik dan dialog izin pada perangkat tujuan.

Tes integrasi backend bersifat opt-in. Dengan API lokal dan MySQL aktif, jalankan
dari direktori `backend`:

```powershell
$env:SPONTAN_API_INTEGRATION = '1'
node --test test/poster_upload.integration.test.js
Remove-Item Env:SPONTAN_API_INTEGRATION
```

Tes tersebut membuat akun/event sementara, memeriksa unggahan, pembacaan detail,
isi file dan nilai database, lalu membersihkan data uji yang dibuatnya.

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
