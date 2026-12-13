# SPONTAN — Sponsorship Platform Mahasiswa Universitas Andalas

Aplikasi mobile berbasis **Flutter** untuk membantu mahasiswa Universitas Andalas mengelola event kampus, kebutuhan sponsorship, rekomendasi sponsor berbasis skor kecocokan (*matching score*), penyimpanan sponsor sasaran, pengajuan proposal beserta dokumen PDF, serta notifikasi lintas modul secara real-time.

---

## 👥 Tim & Pembagian Modul

| Modul | Penanggung Jawab | Fokus & Fungsionalitas Utama | Notifikasi |
|---|---|---|---|
| **Modul 1** | **Anggun Meika Candra** | Autentikasi (`Register`, `Login` JWT, isolasi sesi), Profil dinamis, CRUD Event, transisi status (`Draft → Aktif → Selesai`), arsip/hapus event bersyarat, dan upload/ambil foto poster kamera/galeri (kompresi ≤ 5 MB) | Pengingat deadline event **H-7** & perubahan status event |
| **Modul 2** | **Dhyva Aulia Hendri** | CRUD Kebutuhan Sponsorship, CRUD Draft & kirim proposal (`Draft → Pending`), cegah duplikasi proposal aktif, upload & pratinjau dokumen PDF (≤ 10 MB), cache offline SQLite, serta setup **TiDB Cloud**, **SnapDeploy**, & **Firebase Console FCM** | **Proposal Terkirim**, **Proposal Diterima!**, **Proposal Ditolak**, & uji push **Firebase Console** |
| **Modul 3** | **Wanda Fitriardi** | Perhitungan *Matching Score* (`P1 + P2 + P3`, ambang batas ≥ 40), CRUD *bookmark* (favorit) & catatan sponsor sasaran hasil matching (≤ 500 karakter), pelacakan status proposal, serta pembatalan proposal (`Pending → Cancelled` dengan alasan) | **Rekomendasi Sponsor Cocok!** (`sponsor_matching`) & **Proposal Dibatalkan** |

---

## 🏗️ Arsitektur & Teknologi

- **Mobile:** Flutter (`mobile/`), `http`, `sqflite` (SQLite lokal `spontan_local.db`), `shared_preferences`, `image_picker`, `file_picker`, `printing`, `flutter_local_notifications`, `firebase_core`, `firebase_messaging`
- **Backend:** Node.js + Express.js (`backend/`), `mysql2`, `multer`, `jsonwebtoken`, `bcryptjs`
- **Database Cloud:** **TiDB Cloud** (MySQL compatible, database `spontan_db`, termasuk tabel `media_blobs` untuk penyimpanan persisten poster event & dokumen PDF)
- **Hosting Backend Live:** **SnapDeploy** — `https://spontan-backend-e7c57.containers.snapdeploy.app`
- **Push Notification:** **Firebase Cloud Messaging (FCM)** (`notifikasi-2411521001`) — *Firebase hanya digunakan untuk pengiriman notifikasi, **tidak** digunakan untuk penyimpanan database maupun file (tanpa Firestore, Realtime DB, atau Firebase Storage).*

---

## 📱 Panduan Instalasi & Pengujian untuk Dosen (APK Release)

### 1. Unduh & Pasang APK
1. Buka halaman **[GitHub Releases](https://github.com/wnn-nn/spontan/releases)**.
2. Unduh file **`app-release.apk`** (atau `spontan-v1.0.0.apk`) dari rilis terbaru.
3. Jika sebelumnya pernah memasang versi debug SPONTAN di HP, **uninstall terlebih dahulu** agar tidak terjadi konflik *signing key*.
4. Pasang APK di HP Android fisik dan pilih **Izinkan (Allow)** saat aplikasi meminta izin notifikasi.

### 2. Bangunkan Server Online (Penting Sebelum Menguji)
Backend SPONTAN berjalan pada paket gratis **SnapDeploy** yang otomatis *sleep* setelah **15 menit tidak diakses**.

- Sebelum membuka aplikasi, buka link berikut di browser HP/laptop selama **±1–2 menit** hingga muncul respons JSON `{"status":"ok",...}`:
  - **Health Check:** https://spontan-backend-e7c57.containers.snapdeploy.app/api/health
- Setelah server berstatus aktif, aplikasi bisa langsung digunakan.

### 3. Login / Registrasi Akun
- Anda dapat langsung mendaftarkan akun mahasiswa baru melalui tombol **Daftar** di aplikasi, **atau** menggunakan akun demo:
  - Email: `dhyva@student.unand.ac.id`
  - Password: `password123`

### 4. Uji Notifikasi Interaktif via Firebase Console
1. Login ke aplikasi, lalu buka tab **Notifikasi**.
2. Ketuk ikon **Status Perangkat FCM** di pojok kanan atas layar.
3. Pastikan status **`Izin notifikasi: Diizinkan`**, lalu ketuk **`Salin FCM Token`** *(Device ID/token diinput manual saat pengujian)*.
4. Kirim pesan uji melalui **Firebase Console** (`notifikasi-2411521001` → **Messaging** → *Send test message*) dengan menempelkan token tersebut.
5. Notifikasi mendukung tampilan **app terbuka (*foreground*)**, **app ditutup (*terminated*)**, dan **layar terkunci (*lockscreen*)**.
6. Untuk mengarahkan ketukan notifikasi langsung ke halaman tertentu, tambahkan **`Custom data`**:

| Tujuan Halaman | Key | Value Contoh |
|---|---|---|
| **Detail Proposal** | `type` / `proposalId` | `proposal_detail` / `<id_proposal milik akun aktif>` |
| **Detail Event** | `eventId` | `<id_event milik akun aktif>` |
| **Daftar Sponsor Sasaran** | `type` | `sponsor_matching` |
| **Tab Utama** | `route` | `proposals` / `events` / `profile` / `home` |

---

## 📁 Struktur Direktori Proyek

```text
spontan/
├── backend/                # REST API Express.js + TiDB Cloud / MySQL
│   ├── certs/              # Sertifikat CA TLS untuk koneksi TiDB Cloud
│   ├── src/
│   │   ├── config/         # Koneksi pool DB & konfigurasi runtime
│   │   ├── constants/      # Data referensi baku (kategori, target audiens)
│   │   ├── controllers/    # Auth, Event, Kebutuhan, Proposal, Saved Sponsor, Notifikasi
│   │   ├── middleware/     # JWT, rate limiter, upload poster & dokumen PDF
│   │   ├── routes/         # Routing API
│   │   ├── scripts/        # initDb.js & migrasi tabel sponsor_tersimpan
│   │   ├── services/       # mediaStorage (TiDB media_blobs), posterCleanup, FCM push
│   │   └── server.js       # Entry point server Express
│   ├── test/               # Unit test backend
│   └── package.json
│
└── mobile/                 # Aplikasi Mobile Flutter (Android)
    ├── android/            # Konfigurasi Gradle, ProGuard, AndroidManifest, MainActivity
    ├── lib/
    │   ├── core/           # ApiConstants, ApiService, AuthStorage, LocalDatabase (SQLite), EventStore
    │   ├── models/         # Model Event, Kebutuhan, Proposal, Sponsor, NotificationPayload
    │   ├── repositories/   # State & sinkronisasi API/SQLite per modul
    │   ├── routes/         # Definisi route navigasi
    │   ├── screens/        # Seluruh layar interaktif Modul 1, Modul 2, Modul 3, & Notifikasi
    │   ├── services/       # NotificationService, EventNotificationCoordinator, ProposalDocumentService
    │   └── main.dart
    ├── test/               # Unit & widget test Flutter
    └── pubspec.yaml
```

---

## 💻 Menjalankan Secara Lokal (Development)

### Backend (`backend/`)
1. Pastikan MySQL lokal (Laragon/XAMPP) aktif, atau arahkan `.env` ke TiDB Cloud.
2. Buat file `backend/.env` sesuai kebutuhan environment (`DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD`, `DB_NAME`, `JWT_SECRET`, dll.).
3. Jalankan:
   ```bash
   cd backend
   npm install
   npm run init-db
   npm start
   ```

### Mobile (`mobile/`)
```bash
cd mobile
flutter pub get
flutter run
```
Untuk mem-build APK release yang mengarah ke backend HTTPS online:
```bash
flutter build apk --release --dart-define=SPONTAN_API_BASE_URL=https://spontan-backend-e7c57.containers.snapdeploy.app/api
```
