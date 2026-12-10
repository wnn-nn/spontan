# Dokumentasi Sistem & Progress Modul 1–3 — SPONTAN

**SPONTAN** (*Sponsorship Platform Mahasiswa Universitas Andalas*) adalah aplikasi mobile berbasis **Flutter** yang terhubung ke **REST API Express.js (Node.js)** dan database **MySQL** (serta **SQLite** lokal di perangkat untuk cache offline & riwayat notifikasi, dan **Firebase Cloud Messaging / FCM** khusus push notification).

---

## 1. Arsitektur Integrasi Sistem

| Lapisan | Teknologi | Lokasi Utama | Peran |
|---|---|---|---|
| **UI & State** | Flutter (`ChangeNotifier`, `ValueNotifier`) | `mobile/lib/screens/`, `mobile/lib/repositories/` | Antarmuka pengguna, validasi form, state per modul, dan sinkronisasi UI |
| **HTTP Client & Auth** | `http`, `flutter_secure_storage` | `mobile/lib/core/services/api_service.dart`, `auth_storage.dart`, `session_data.dart` | Komunikasi REST API dengan JWT Bearer Token, isolasi sesi antar akun |
| **Cache Lokal** | `sqflite` (`spontan_local.db`) | `mobile/lib/core/services/local_database.dart` | Penyimpanan offline untuk kebutuhan, proposal, notifikasi, dan metadata sesi |
| **Notifikasi** | `flutter_local_notifications`, `firebase_messaging` | `mobile/lib/services/notification_service.dart`, `event_notification_coordinator.dart` | Pop-up lokal, penjadwalan pengingat H-7, dan penerima FCM push |
| **Backend API** | Express.js, `mysql2`, `multer`, `jsonwebtoken`, `bcryptjs` | `backend/src/` | Autentikasi JWT, transaksi database atomik, upload media/PDF, dan FCM push |
| **Database Server** | MySQL (Laragon / TiDB Cloud) | `backend/src/scripts/initDb.js` | Penyimpanan data persisten lintas perangkat dan akun |

---

## 2. Modul 1 — Autentikasi, Sesi, Event & Poster (Anggun Meika Candra)

### A. Fungsi & Kegunaan Utama

#### Backend (`backend/src/`)
- **`register` & `login`** ([authController.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/controllers/authController.js)): Memvalidasi input (email, password, NIM 10 digit, program studi), hashing password dengan `bcryptjs`, dan menerbitkan token JWT.
- **`getMe`** ([authController.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/controllers/authController.js)): Mengembalikan profil akun aktif berdasarkan JWT `req.user.id_user`.
- **`loginRateLimiter`** ([loginRateLimiter.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/middleware/loginRateLimiter.js)): Membatasi percobaan login gagal berulang (HTTP `429`).
- **`getMyEvents` & `getEvent`** ([eventController.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/controllers/eventController.js)): Mengambil event milik akun aktif yang belum diarsipkan (`archived_at IS NULL`) beserta `target_audiences`.
- **`createEvent` & `updateEvent`** ([eventController.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/controllers/eventController.js)): Menyimpan/memperbarui event dan `event_target_audiences` dalam transaksi database, memvalidasi transisi status berurutan (`draft → aktif → selesai`) & tanggal kalender WIB, serta memicu `notifyEventStatusPush` saat status berubah.
- **`deleteEvent`** ([eventController.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/controllers/eventController.js)): Menolak hapus jika ada proposal `Pending`/`Accepted`; mengarsipkan (`archived_at`) jika hanya ada histori `Rejected`/`Cancelled`; menghapus permanen jika tanpa proposal atau hanya `Draft`.
- **`eventPosterUpload`** ([eventPosterUpload.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/middleware/eventPosterUpload.js)): Validasi upload poster JPG/JPEG/PNG maksimal 5 MiB.

#### Mobile (`mobile/lib/`)
- **`ApiService.register`, `login`, `getMe`, `getMyEvents`, `createEvent`, `updateEvent`, `deleteEvent`** ([api_service.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/core/services/api_service.dart)): Mengirim request REST API Modul 1 dan menjaga `sessionEpoch` agar respons akun lama diabaikan.
- **`SessionData.prepareForNavigation` & `signOut`** ([session_data.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/core/services/session_data.dart)): Mengisolasi cache antar akun, membersihkan SQLite/bookmark/jadwal notifikasi, dan mencabut token FCM saat logout.
- **`EventStore.refresh`, `saved`, `remove`** ([event_store.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/core/services/event_store.dart)): State daftar event milik akun yang otomatis memanggil `EventReconciler` untuk menyinkronkan cache kebutuhan & bookmark.
- **`EventNotificationCoordinator`** ([event_notification_coordinator.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/services/event_notification_coordinator.dart)): Menjadwalkan pengingat lokal **H-7** pukul 09.00 WIB untuk event `Draft`/`Aktif`, serta membatalkannya saat event `Selesai`, dihapus, diarsipkan, atau logout.

### B. Daftar Widget Penting & Integrasinya

| Widget | Letak File | Fungsi & Aksi | Terintegrasi Dengan |
|---|---|---|---|
| `TextFormField` (Email & Password) + `ElevatedButton` (**Masuk Sekarang**) | [login_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/login_screen.dart) | Validasi kredensial login dan masuk ke aplikasi | `ApiService.login()` → `AuthStorage` → `SessionData.prepareForNavigation()` → `MainNavigationScreen` |
| `TextFormField` (Nama, NIM, Prodi, Email, Password) + `ElevatedButton` (**Daftar Sekarang**) | [register_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/register_screen.dart) | Registrasi mahasiswa Unand baru | `ApiService.register()` → `AuthStorage` → `MainNavigationScreen` |
| `BottomNavigationBar` (5 tab: Beranda, Event, Proposal, Notifikasi, Profil) | [main_navigation_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/main_navigation_screen.dart) | Navigasi utama lintas modul + badge jumlah notifikasi belum dibaca | `HomeScreen`, `EventListScreen`, `ProposalScreen`, `NotificationScreen`, `ProfileScreen`, `NotificationRepository` |
| `TextField` (Pencarian), Tab Kapsul Status (`Semua`, `Draft`, `Aktif`, `Selesai`), `ElevatedButton` (**Buat Event**), `TextButton` (**Edit Event**) | [event_list_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/event_list_screen.dart) | Filter/cari event, buka detail event, edit event, atau buat event baru | `EventStore` → `EventDetailScreen`, `CreateEventScreen`, `EditEventScreen` |
| `TextFormField` form event + `ElevatedButton.icon` (Pilih Poster Kamera/Galeri/URL) + `ElevatedButton` (**Simpan & Buat Event**) | [create_event_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/create_event_screen.dart) | Membuat event baru beserta `target_audiences` dan poster | `ApiService.getReferenceData()`, `ApiService.createEvent()`, `CameraCaptureDialog`, `EventStore.saved()` |
| Form edit event + Dropdown status (`Draft → Aktif → Selesai`) + `ElevatedButton` (**Simpan Perubahan**) | [edit_event_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/edit_event_screen.dart) | Memperbarui data/status event (otomatis memicu hitung ulang matching & H-7) | `ApiService.updateEvent()`, `EventStore.saved()`, `EventNotificationCoordinator` |
| `RefreshIndicator` + Tombol **Daftar Sponsor Sasaran**, **Riwayat Proposal**, dan **Keluar** | [profile_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/profile_screen.dart) | Menampilkan profil dinamis, ringkasan event/proposal/bookmark, serta logout aman | `ApiService.getMe()`, `SponsorRepository`, `ProposalRepository`, `SavedSponsorsScreen`, `SessionData.signOut()` |

---

## 3. Modul 2 — Kebutuhan Sponsorship & Pengajuan Proposal (Dhyva Aulia Hendri)

### A. Fungsi & Kegunaan Utama

#### Backend (`backend/src/`)
- **`getKebutuhanByEvent`, `createKebutuhan`, `updateKebutuhan`, `deleteKebutuhan`** ([kebutuhanController.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/controllers/kebutuhanController.js)): CRUD item kebutuhan sponsorship (`Dana`, `Barang`, `Media Partner`, `Lainnya`) dengan pengecekan kepemilikan event aktif (`archived_at IS NULL`) dan transaksi `childMutation`.
- **`getProposals`, `createProposal`, `updateProposal`, `submitProposal`, `deleteProposal`** ([proposalController.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/controllers/proposalController.js)): CRUD proposal dan kirim proposal (`Draft → Pending`), mencegah pengajuan ganda aktif untuk pasangan `(id_event, id_sponsor)`, memvalidasi lampiran PDF, dan memicu `notifyProposalPush(updated, 'pending')`.
- **`proposalDocumentUpload` & `saveProposalDocument`** ([proposalDocumentUpload.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/middleware/proposalDocumentUpload.js)): Upload file `.pdf` maksimal 10 MB menggunakan `multer`.
- **`GET /api/proposal-documents/:filename`** ([proposalDocumentRoutes.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/routes/proposalDocumentRoutes.js)): Menyajikan dokumen PDF secara privat hanya untuk pemilik `id_pengirim` yang sesuai JWT (tetap dapat diakses meski event diarsipkan).

#### Mobile (`mobile/lib/`)
- **`KebutuhanRepository.getByEvent`, `add`, `update`, `delete`** ([kebutuhan_repository.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/repositories/kebutuhan_repository.dart)): Sinkronisasi kebutuhan ke `/api/kebutuhan` dan penyimpanan cache offline di `LocalDatabase` (`kebutuhan_local`).
- **`ProposalRepository.getAll`, `getByEvent`, `add`, `update`, `submit`, `delete`** ([proposal_repository.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/repositories/proposal_repository.dart)): Sinkronisasi proposal ke `/api/proposals`, penyimpanan offline di `LocalDatabase` (`proposals_local`), serta memicu `NotificationRepository.notifyProposalSubmitted`.
- **`ProposalDocumentService`** ([proposal_document_service.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/services/proposal_document_service.dart)): Mengunduh/membuka PDF terautentikasi dari server untuk pratinjau.

### B. Daftar Widget Penting & Integrasinya

| Widget | Letak File | Fungsi & Aksi | Terintegrasi Dengan |
|---|---|---|---|
| `RefreshIndicator` + `ElevatedButton.icon` (**Tambah Kebutuhan**) + `IconButton` (Edit & Hapus) | [daftar_kebutuhan_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/daftar_kebutuhan_screen.dart) | Menampilkan daftar kebutuhan event, tambah, edit, atau hapus kebutuhan | `KebutuhanRepository`, `FormKebutuhanScreen`, `EditKebutuhanScreen` |
| Form jenis, deskripsi, nilai estimasi + `ElevatedButton` (**Simpan Kebutuhan**) | [form_kebutuhan_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/form_kebutuhan_screen.dart) | Menambahkan/memperbarui kebutuhan event | `KebutuhanRepository.add()` / `update()` → `ApiService.createKebutuhan()` / `updateKebutuhan()` |
| Wrapper form edit kebutuhan | [edit_kebutuhan_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/edit_kebutuhan_screen.dart) | Membuka mode edit untuk item kebutuhan terpilih | `FormKebutuhanScreen`, `KebutuhanRepository.update()` |
| `FileUploadWidget` (Picker PDF) + `ElevatedButton.icon` (**Kirim Proposal**) + `OutlinedButton.icon` (**Simpan sebagai Draft**) | [form_proposal_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/form_proposal_screen.dart) | Membuat draft, mengedit draft, mengunggah PDF (≤ 10 MB), atau mengirim proposal (`Pending`) | `ProposalRepository.add()` / `update()` / `submit()` → `ApiService.createProposal()` → `NotificationRepository` |
| Viewer PDF (`ProposalPdfPreviewScreen`) | [proposal_pdf_preview_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/proposal_pdf_preview_screen.dart) | Menampilkan pratinjau dokumen PDF lokal maupun dari server | `ProposalDocumentService`, `/api/proposal-documents/:filename` |

---

## 4. Modul 3 — Matching Score, Bookmark Sponsor, Tracking & Pembatalan Proposal (Wanda Fitriardi)

### A. Fungsi & Kegunaan Utama

#### Backend (`backend/src/`)
- **`getSavedSponsors`, `createSavedSponsor`, `updateSavedSponsorNote`, `deleteSavedSponsor`** ([savedSponsorController.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/controllers/savedSponsorController.js), [savedSponsorRoutes.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/routes/savedSponsorRoutes.js)): CRUD tabel `sponsor_tersimpan` (`GET /api/saved-sponsors`, `POST /api/saved-sponsors`, `PATCH /api/saved-sponsors/:id/note`, `DELETE /api/saved-sponsors/:id`) dengan validasi kepemilikan akun, event tidak diarsipkan, duplikasi (409), dan catatan maksimal 500 karakter (kosong → `null`).
- **`cancelProposal`** ([proposalController.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/controllers/proposalController.js)): Mengubah status proposal dari `pending` menjadi `cancelled` dengan validasi `alasan_pembatalan` (5–500 karakter) dan memicu `notifyProposalPush(updated, 'cancelled')`.
- **`simulateSponsorStatus`** ([proposalController.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/controllers/proposalController.js)): Endpoint uji dev (`ENABLE_TEST_TOOLS=true`) untuk mensimulasikan respon sponsor `accepted` / `rejected` dan memicu `notifyProposalPush`.

#### Mobile (`mobile/lib/`)
- **`MatchingCalculator.calculate` & `calculateRecommendations`** ([matching_calculator.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/core/utils/matching_calculator.dart)): Menghitung skor kecocokan $\text{Score} = P1\text{ (40)} + P2\text{ (30)} + P3\text{ (30)}$, menyaring ambang batas $\ge 40$, memberi label (`Tinggi`/`Sedang`/`Rendah`), dan mengurutkan skor tertinggi lalu A–Z.
- **`SponsorRepository.toggleSaveSponsor`, `updateSponsorNote`, `refreshSavedSponsors`, `getAllSavedSponsors`, `reconcileEvents`** ([sponsor_repository.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/repositories/sponsor_repository.dart)): Mengelola master sponsor & sinkronisasi bookmark ke `/api/saved-sponsors` secara terisolasi per akun (`_activeUserId`) dan menyaring event yang masih tersedia (`EventCacheScope.isVisible`).
- **`ProposalRepository.cancelProposal` & `refreshProposalStatuses`** ([proposal_repository.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/repositories/proposal_repository.dart)): Membatalkan proposal `Pending` ke backend dan mendeteksi perubahan status dari API saat *open app* / *pull-to-refresh*.

### B. Daftar Widget Penting & Integrasinya

| Widget | Letak File | Fungsi & Aksi | Terintegrasi Dengan |
|---|---|---|---|
| Tab **Sponsor** (daftar rekomendasi matching) + ikon Bookmark di tiap kartu sponsor | [event_detail_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/event_detail_screen.dart) | Menampilkan daftar sponsor cocok (`Score ≥ 40`), simpan/hapus bookmark cepat, dan buka detail sponsor | `MatchingCalculator`, `SponsorRepository.toggleSaveSponsor()`, `SponsorDetailScreen`, `NotificationRepository.notifySponsorMatching()` |
| Breakdown skor P1/P2/P3 + kolom **Catatan Sponsor Sasaran** + `OutlinedButton.icon` (**Simpan/Tersimpan**) + `ElevatedButton.icon` (**Ajukan Proposal**) | [sponsor_detail_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/sponsor_detail_screen.dart) | Menampilkan profil & alasan matching sponsor, kelola bookmark & catatan, serta menuju form pengajuan proposal | `SponsorRepository` (`toggleSaveSponsor`, `updateSponsorNote`), `ProposalRepository`, `FormProposalScreen` |
| `RefreshIndicator` + Kartu Sponsor Sasaran + `IconButton` (**Edit Catatan** via `_EditBookmarkNoteDialog`) + `IconButton` (**Hapus Bookmark**) + `OutlinedButton.icon` (**Detail Profil**) | [saved_sponsors_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/saved_sponsors_screen.dart) | Melihat seluruh sponsor sasaran yang di-bookmark, edit/hapus catatan (≤ 500 karakter), hapus bookmark, dan buka detail profil | `SponsorRepository` (`refreshSavedSponsors`, `updateSponsorNote`, `toggleSaveSponsor`), `SponsorDetailScreen` |
| Filter Chip Status + `RefreshIndicator` + Kartu Pelacakan Proposal | [proposal_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/proposal_screen.dart) | Memantau seluruh proposal (`Draft`, `Pending`, `Accepted`, `Rejected`, `Cancelled`) & *pull-to-refresh* status dari API | `ProposalRepository.refreshProposalStatuses()`, `ProposalDetailScreen` |
| Kartu Feedback Sponsor (`catatan_sponsor`) + Kartu Alasan Pembatalan + Tombol **Batalkan Pengajuan Proposal** (`_CancelProposalDialog`) + Pratinjau PDF | [proposal_detail_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/proposal_detail_screen.dart) | Melihat timeline & catatan status proposal, membuka PDF, dan membatalkan proposal `Pending` dengan alasan wajib (5–500 karakter) | `ProposalRepository.cancelProposal()`, `ProposalPdfPreviewScreen`, `NotificationRepository` |

---

## 5. Sistem Notifikasi Lintas Modul

- **Backend Push (`fcmPushService.js` + `notificationRoutes.js`):**
  - Pendaftaran/pencabutan token perangkat per akun (`/api/notifications/device-token`) pada tabel `user_device_tokens`.
  - `notifyEventStatusPush` (Modul 1) dan `notifyProposalPush` (Modul 2 & 3 untuk `pending`, `accepted`, `rejected`, `cancelled`).
- **Mobile (`NotificationService` + `NotificationRepository` + `NotificationScreen`):**
  - Menampilkan pop-up sistem Android (`showSystemPopup`), menyimpan riwayat di SQLite (`notifications_local`) per akun dengan anti-duplikasi `businessKey`.
  - Mendukung notifikasi **Pengingat H-7** (`reminder`), **Status Event** (`event_status`), **Status Proposal** (`submitted`, `accepted`, `rejected`, `cancelled`), dan **Rekomendasi Sponsor** (`matching` / `sponsor_matching`).
  - Tap notifikasi di [notification_screen.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/screens/notification_screen.dart) atau dari bilah sistem langsung menavigasi ke `EventDetailScreen`, `ProposalDetailScreen`, atau `SavedSponsorsScreen`.

---

## 6. Tabel Database Utama

### Server MySQL ([initDb.js](file:///d:/TB%20PMOB/FIXX/spontan/backend/src/scripts/initDb.js))
1. `users`: Akun mahasiswa (`id_user`, `nama`, `email`, `nim`, `program_studi`, `foto_profil`, `password_hash`).
2. `events`: Data event (`id_event`, `id_pembuat`, `judul`, `deskripsi`, `tanggal_mulai`, `tanggal_selesai`, `lokasi`, `kategori`, `estimasi_peserta`, `poster_event`, `status`, `archived_at`, `status_version`).
3. `event_target_audiences`: Relasi multi-pilihan target audiens per event.
4. `kebutuhan_sponsorship`: Daftar kebutuhan dana/barang/media partner per event.
5. `proposals`: Pengajuan proposal & status (`id_proposal`, `id_event`, `id_sponsor`, `id_pengirim`, `isi_proposal`, `file_dokumen`, `status`, `alasan_pembatalan`, `catatan_sponsor`, `tanggal_kirim`, `status_diperbarui_pada`).
6. `sponsor_tersimpan`: Bookmark sponsor sasaran & kolom `catatan` (`id`, `id_user`, `id_event`, `id_sponsor`, `catatan`, `created_at`).
7. `user_device_tokens`: Token FCM perangkat aktif per `id_user`.

### SQLite Lokal HP ([local_database.dart](file:///d:/TB%20PMOB/FIXX/spontan/mobile/lib/core/services/local_database.dart))
- `kebutuhan_local`, `kebutuhan_seeded_events`, `proposals_local`, `notifications_local`, `session_meta`.
