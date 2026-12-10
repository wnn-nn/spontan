# Catatan Keputusan & Kontrak Aturan Modul 1 (Phase 1 — Task P1.2)

Dokumen ini memetakan perbedaan spesifikasi antara **PRD v1.1** (`prd_spontan_v1.1.md`), **Draf Audit PRD v1.2** (`filepunyague/PRD_SPONTAN_v1.2.md`), dan **kode aktual baseline `4e22637`** (`phase1-modul1-baseline`), sekaligus menetapkan kontrak aturan konkret, pemilik keputusan, kriteria penerimaan, serta konsekuensi *Phase Gate*.

---

## 1. Pemetaan Versi Dokumen & Pembagian Peran Tim

### A. Status Sumber Dokumen
| Dokumen | Versi / Snapshot | Peran & Batas Otoritas |
| :--- | :--- | :--- |
| `prd_spontan_v1.1.md` | v1.1 (Pra-pengkodean) | Blueprint awal fitur, rumus matching P1–P3, aturan bisnis dasar, dan contoh DDL/endpoint §7. Mengandung inkonsistensi internal antara §1–3 dan §7. |
| `filepunyague/PRD_SPONTAN_v1.2.md` | v1.2 — Draf (Audit 4 Des 2026 pada `e670a28`) | Pemetaan ID kebutuhan (`FR-AUTH-*`, `FR-M1-*`, `NFR-*`) dan temuan celah integrasi. Sebagian statusnya telah disusul oleh commit `d4a2830` (hapus event & unggah poster), PR #7–#8 (`13016ce`), dan PR #9 (`4e22637`). |
| `docs/phase1/KEPUTUSAN_KONTRAK_MODUL1_PHASE1.md` *(dokumen ini)* + `BASELINE_MANIFEST_PHASE1.md` | Phase 1 Baseline (`4e22637`) | **Acuan kontrak uji aktif** untuk eksekusi penyelesaian Modul 1 (Phase 2–5) sambil menunggu tanda tangan konfirmasi akhir tim pada item *Open Gate*. |

### B. Rekonsiliasi Pembagian Modul Anggota Tim (Konflik Tertulis vs Aktual)
- **Tertulis di `prd_spontan_v1.1.md` (§Header baris 11 & §6 baris 483–550):** Dhyva = Modul 1, Wanda = Modul 2, Anggun = Modul 3.
- **Realisasi Aktual di Repository Git (`312c429`, `d4a2830`, PR #4–#9):**
  1. **Anggun Meika Candra (`2411521012` / `themaigic`)** — **Pemilik Modul 1:** Autentikasi, Sesi, Profil, Beranda/Daftar/Detail Event, Buat/Edit/Hapus Event, Validasi & Poster Event.
  2. **Dhyva Aulia Hendri (`2411521001` / `Dhyva064`)** — **Pemilik Modul 2 & Infrastruktur Notifikasi/Cache:** Kebutuhan Sponsorship, Form & Dokumen PDF Proposal, Backend Modul 2, Cache SQLite (`LocalDatabase`), serta FCM/Local Notifications (`notifikasi-2411521001`).
  3. **Wanda Fitriardi (`2411521004` / `wnn-nn`)** — **Pemilik Modul 3:** Algoritma Matching P1+P2+P3, Katalog & Rekomendasi Sponsor, Bookmark & Catatan Sponsor Tersimpan, serta Tracking/Pembatalan Proposal.

> **Keputusan Otoritas (`DEC-TEAM-00` — Owner: Anggun, Dhyva, Wanda):** Penugasan perbaikan, review PR, dan *ownership* fase menggunakan **pembagian aktual repository Git** di atas. Pembaruan tabel identitas dokumen final diselaraskan saat penutupan PRD final.

---

## 2. Matriks Keputusan Kontrak Modul 1 (Akun, Sesi, Profil, Event, Platform, Offline)

### `DEC-M1-01` — Atribut Akun & Kompatibilitas Legacy (`FR-AUTH-01`, `users`)
- **Pemilik:** Anggun (konfirmasi lintas modul dengan Dhyva & Wanda)
- **Dasar PRD & Konflik:**
  - `prd_spontan_v1.1.md` §1.1, §2 (baris 137–142), §3.1.A (baris 170–182) mewajibkan `nama`, `nim` (10 digit), `program_studi` (≥ 3 karakter), `email`, `password` (≥ 6 karakter), dan `confirmPassword`, dengan `foto_profil` opsional.
  - Sebaliknya, `prd_spontan_v1.1.md` §7.2.B–C (baris 592–598 & 660–667) serta implementasi aktif (`initDb.js:26–33`, `authController.js:10–57`, `register_screen.dart`) hanya menyimpan dan memvalidasi `{ nama, email, password }`.
- **Aturan Konkret Baseline:**
  1. Kontrak penyimpanan wajib tabel `users` dan payload inti `POST /api/auth/register` mempertahankan **`nama` (trim 1–100 karakter), `email` (format valid, trim + lowercase, unik ≤ 100 karakter), dan `password` (minimal 6 karakter)** agar seluruh akun *legacy*/seed tim (`dhyva@student.unand.ac.id` dan akun uji Modul 2–3) tetap berfungsi tanpa migrasi destruktif.
  2. Validasi `confirmPassword == password` wajib ditegakkan pada form registrasi klien (dan ditolak jika berbeda) tanpa mengubah skema hash database.
  3. Atribut `nim` (10 digit angka) dan `program_studi` (≥ 3 karakter): **status *Confirm Gate*** — bila tim menyetujui penambahan ke profil mahasiswa pada Phase 2, kolom ditambahkan secara `NULL`-safe (`ALTER TABLE users ADD COLUMN IF NOT EXISTS ... NULL`) agar akun legacy tetap valid.
- **Kriteria Penerimaan:** Registrasi input valid menghasilkan `201` dengan user unik; email duplikat ditolak `409`; akun legacy tetap bisa login (`200`) dan diverifikasi oleh `GET /api/auth/me` (`200`).
- **Konsekuensi Gate:** Sebelum masuk task perluasan form registrasi Phase 2, tim memilih satu: *(Opsi A — Direkomendasikan)* kontrak API tetap `{ nama, email, password }` + `confirmPassword` di UI, atau *(Opsi B)* tambah kolom nullable `nim` & `program_studi`.

---

### `DEC-M1-02` — Alur Tujuan Setelah Registrasi & Domain Email (`FR-AUTH-01`, `FR-AUTH-02`)
- **Pemilik:** Anggun
- **Dasar PRD & Konflik:**
  - Narasi lama v1.1 merencanakan kembali ke layar Login setelah registrasi, sedangkan `POST /api/auth/register` (`authController.js:36–49`) sudah langsung menerbitkan JWT dan `RegisterScreen` pada `4e22637` (`register_screen.dart:61–64`) mengarahkan pengguna langsung ke `MainNavigationScreen`.
  - PRD v1.1 §3.1.A.1 menyebutkan domain `@*.unand.ac.id` sebagai saran opsional.
- **Aturan Konkret Baseline:**
  1. **Alur Setelah Registrasi:** Registrasi yang berhasil (`201`) menyimpan token + objek user ke `AuthStorage` dan langsung membuka **`MainNavigationScreen` (shell utama 5 tab)** secara konsisten dengan Login.
  2. **Domain Email:** **Opsional (tidak dikunci ke `unand.ac.id`)** — seluruh alamat email berformat standar `^[^\s@]+@[^\s@]+\.[^\s@]+$` diterima setelah `trim().toLowerCase()`.
- **Kriteria Penerimaan:** Seusai registrasi, pengguna berada di dalam shell `MainNavigationScreen` (bukan layar daftar event tanpa bottom navigation) dan sesi langsung aktif.

---

### `DEC-M1-03` — Satu Sumber Identitas Profil, Institusi, dan Peran (`FR-AUTH-03`)
- **Pemilik:** Anggun (diselaraskan dengan commit `df6b0fc` Dhyva pada `ProfileScreen`)
- **Dasar PRD & Kode Aktual:**
  - `SessionStartScreen` (`session_start_screen.dart:38–57`) telah memverifikasi token saat startup ke `GET /api/auth/me`, membedakan `401/404` (sesi berakhir -> logout ke Login) dari gangguan jaringan (tampil tombol *Coba lagi* & *Keluar dari akun*).
  - `ProfileScreen` pada `4e22637` (`profile_screen.dart:88–218`) telah menghapus fallback nama hardcoded dan menampilkan `nama`, `email`, `#id_user` dari `AuthStorage`, serta label single-role `'Universitas Andalas'` dan `'Mahasiswa / Panitia Event'`.
  - Namun `HomeScreen` (`home_screen.dart:60–62`) dan `ProfileScreen` hanya membaca `AuthStorage.getUser()` sekali saat `initState`.
- **Aturan Konkret Baseline:**
  1. **Sumber Kebenaran Identitas Akun (`id_user`, `nama`, `email`):** Tunggal dari respons server (`POST /api/auth/login`, `POST /api/auth/register`, `GET /api/auth/me`) yang disinkronkan ke `AuthStorage`, serta dibersihkan penuh melalui `SessionData.signOut()` saat logout.
  2. **Sumber Institusi & Peran:** Konstanta produk *Single Role* aplikasi mahasiswa (`Institusi = "Universitas Andalas"`, `Peran = "Mahasiswa / Panitia Event"`).
- **Kriteria Penerimaan:** Login akun A lalu logout dan login akun B menampilkan nama, email, dan `#id_user` akun B secara konsisten di Beranda maupun Profil tanpa sisa cache akun A.

---

### `DEC-M1-04` — Mekanisme & Batas Visibilitas Poster Event (`FR-M1-POSTER`)
- **Pemilik:** Anggun
- **Dasar PRD & Kode Aktual:**
  - PRD v1.1 §2 (baris 151) & §3.1.B.7 (baris 206–208): poster bersifat **opsional**; mendukung unggah kamera/galeri `.jpg`, `.jpeg`, `.png` maksimal **5 MB**; jika kosong memakai placeholder kategori.
  - Kode aktual (`eventPosterUpload.js`, `eventController.js:101–116, 215–224`, `server.js:91–95`): `POST /api/events` menerima *salah satu* dari berkas `multipart/form-data` (`poster_file` ≤ 5 MB, divalidasi header+footer magic bytes PNG/JPEG, disimpan sebagai `event-posters/<uuid>.<ext>`) **atau** string URL `http(s)://` ≤ 255 karakter, atau `null`.
- **Aturan Konkret Baseline:**
  1. Poster bersifat **opsional** (`null` valid dan merender placeholder kategori).
  2. Unggahan berkas menerima `.jpg`/`.jpeg`/`.png` valid ≤ 5 MB (`> 5 MB` ditolak `413`, format/magic-bytes tidak cocok ditolak `400`, mengirim file sekaligus URL ditolak `400`).
  3. **Batas Visibilitas:** Metadata event (`GET /api/events`, `GET /api/events/:id`) wajib terautentikasi JWT dan terisolasi per pemilik (`id_pembuat`). Berkas gambar disajikan baca-saja melalui `/api/event-posters/<uuid>.<ext>` menggunakan nama UUID acak tanpa *directory listing* (`index: false`, `X-Content-Type-Options: nosniff`) agar komponen gambar klien dapat memuatnya secara langsung.
  4. **Celah ke Phase 2/3:** Dukungan ganti/hapus poster pada `PUT /api/events/:id` (dan pembersihan file lama) belum aktif di endpoint update; dijadwalkan pada fase implementasi Modul 1.
- **Kriteria Penerimaan:** Event tanpa poster, dengan URL valid, dan dengan unggahan foto PNG/JPG ≤ 5 MB masing-masing tersimpan dan tampil kembali setelah aplikasi dimuat ulang.

---

### `DEC-M1-05` — Estimasi Peserta Minimum `≥ 10` (`FR-M1-01`, `FR-M1-03`)
- **Pemilik:** Anggun
- **Dasar PRD & Konflik:**
  - `prd_spontan_v1.1.md` §3.1.B.5 (baris 202) menetapkan `estimasi_peserta >= 10`.
  - Contoh pseudocode `prd_spontan_v1.1.md` §7.3.B (baris 792) menulis `<= 0`.
- **Aturan Konkret Baseline (Sesuai Usulan Audit):**
  - **Pertahankan bilangan bulat `10 <= estimasi_peserta <= 2147483647`** secara seragam pada form Create, form Edit, validator Dart, dan `eventController.js` (`POST` maupun `PUT`). Nilai `< 10`, negatif, nol, desimal, atau non-angka ditolak `400`.
- **Kriteria Penerimaan:** Input `9` atau `0` ditolak di UI dan ditolak `400` oleh API; input `10` diterima.

---

### `DEC-M1-06` — Kalender Produk (Create) & Perlakuan Event Historis (Read/Edit) (`FR-M1-01`–`03`)
- **Pemilik:** Anggun
- **Dasar PRD & Kode Aktual:**
  - Format tanggal kontrak API & MySQL `DATE`: **`YYYY-MM-DD`** (satu hari kalender produk, tanpa jam/detik).
  - `eventController.js:67–85`: memeriksa tanggal kalender riil (`dateIsValid`, menolak tanggal semu seperti `2026-02-30`), wajib `tanggal_selesai >= tanggal_mulai` pada Create & Edit, serta mewajibkan `tanggal_mulai >= today` **hanya saat `creating === true`**.
- **Aturan Konkret Baseline (Sesuai Usulan Audit):**
  1. **Kalender Produk untuk Create (`POST`):** Mengacu pada hari kalender `Asia/Jakarta`, terlepas dari zona perangkat/server. Pengujian memakai clock terinjeksi. `tanggal_mulai` hari ini **diizinkan**, kemarin **ditolak `400`**, dan `tanggal_selesai >= tanggal_mulai`.
  2. **Event Historis (Read & Edit `PUT`):** Event yang `tanggal_mulai`-nya telah lewat seiring berjalannya waktu **tetap bisa dibuka detailnya** dan **tetap bisa diedit metadatanya** (judul, deskripsi, lokasi, kategori, audiens, peserta, maupun status `aktif`/`selesai`) selama memenuhi `tanggal_selesai >= tanggal_mulai`, dimiliki oleh pengguna aktif, dan **tidak memiliki proposal berstatus `accepted`**.
- **Kriteria Penerimaan:** Edit judul/status pada event historis milik sendiri tanpa proposal `accepted` berhasil (`200`) tanpa memaksa perubahan `tanggal_mulai` ke masa depan, serta mempertahankan seluruh audiens dan poster yang tidak diubah.

---

### `DEC-M1-07` — Siklus Status Event, Guard Proposal Edit/Hapus, & Penerusan P3.3 / P4.1 (`FR-M1-03`, `FR-M1-04`)
- **Pemilik:** Anggun (integrasi tabel `proposals` dengan Dhyva & pelacakan status dengan Wanda)
- **Dasar PRD & Kode Aktual:**
  - Nilai status `events`: `ENUM('draft', 'aktif', 'selesai')`, default saat Create selalu `'draft'`.
  - Transisi status: sesuai jawaban pengguna pada Phase 3, manual berurutan **Draft → Aktif → Selesai** melalui `PUT /api/events/:id`. Lompat/mundur ditolak; retry status sama idempotent. Tetap berlaku guard proposal `accepted`.
  - Guard Edit (`PUT /api/events/:id`): Ditolak `403` jika ada baris di `proposals` untuk `id_event` dengan `status = 'accepted'`.
  - Guard Hapus (`DELETE /api/events/:id`): Ditolak `403` jika ada baris di `proposals` untuk `id_event` dengan `status IN ('pending', 'accepted')`; ditolak `503` jika tabel sumber status proposal tidak tersedia (`ER_NO_SUCH_TABLE`).
- **Batas Fase & Penerusan Keputusan:**
  - **Diteruskan ke Task P3.3 (Owner: Tim / Anggun + Dhyva + Wanda):** Kebijakan retensi kasus-per-kasus ketika event berstatus `aktif`/`selesai` atau memiliki histori proposal `rejected`/`cancelled` dihapus (saat ini `ON DELETE CASCADE` pada `proposals` akan ikut menghapus histori proposal bila event dihapus).
  - **Diteruskan ke Task P4.1 (Owner: Dhyva + Anggun):** Penentuan jam evaluasi, zona waktu batas hari H-7 `deadline_event`, deduplikasi pemicu pengingat saat jadwal event diedit, dan sinkronisasi status baca notifikasi.
- **Kriteria Penerimaan:** Event dengan proposal `accepted` gagal diedit (`403`) dan gagal dihapus (`403`); event dengan proposal `pending` masih dapat diedit metadatanya (`200`) tetapi gagal dihapus (`403`); event milik akun lain selalu menghasilkan `404`.

---

### `DEC-M1-08` — Minimum Perangkat / API Android (`minSdk = 24` vs PRD Android 8.0)
- **Pemilik:** Dhyva & Anggun
- **Dasar PRD & Konflik:**
  - Header `prd_spontan_v1.1.md` baris 10 menulis *min. Android 8.0 Oreo (API 26)*.
  - Modul Praktikum FCM & `mobile/android/app/build.gradle.kts` pada `4e22637` menetapkan `minSdk = 24` (Android 7.0 Nougat) dan `compileSdk = 36` dengan Google Play Services.
- **Aturan Konkret Baseline:**
  - Pertahankan **`minSdk = 24` dan `compileSdk = 36`** pada konfigurasi Gradle (karena API 24 merupakan superset kompatibilitas yang mencakup penuh perangkat Android 8.0+ / API 26+, sekaligus memenuhi syarat plugin `firebase_messaging 17.1.0`), dengan syarat perangkat/emulator uji memiliki **Google Play Services** (serta izin runtime `POST_NOTIFICATIONS` pada Android 13 / API 33+).

---

### `DEC-M1-09` — Cakupan Offline Event Setelah Cold Start (`NFR-06`, `NFR-DATA`)
- **Pemilik:** Anggun (konfirmasi arsitektur `LocalDatabase` dengan Dhyva)
- **Kondisi Aktual `4e22637`:**
  - Modul 2 telah memiliki cache SQLite per-akun di `LocalDatabase` (`kebutuhan`, `proposals`, `notifications`, `session_meta`).
  - Modul 1 (`EventStore` di `mobile/lib/core/services/event_store.dart`) menyimpan daftar event di memori selama sesi hidup: jika refresh gagal saat aplikasi masih terbuka, daftar sebelumnya di memori tetap dapat dipertahankan, tetapi **setelah *cold start* dalam kondisi offline**, `SessionStartScreen` tertahan pada layar retry verifikasi sesi dan `EventStore` belum memiliki tabel cache baca-saja di SQLite.
- **Aturan Konkret Baseline (Sesuai Usulan Audit):**
  1. **Tanpa persetujuan perluasan offline Modul 1:** Aplikasi wajib menampilkan pesan gagal jaringan + tombol *Coba lagi* secara jujur pada cold start offline, **tidak boleh** menampilkan kartu event dummy/hardcoded, dan **wajib** membersihkan seluruh state saat berganti akun (`SessionData.signOut()`).
  2. **Cache Event Baca-Saja (Opsional Terkontrol — *Confirm Gate*):** Penambahan tabel cache `events` baca-saja per `id_user` di `LocalDatabase` hanya dikerjakan pada fase implementasi apabila tim menyetujui perluasan cakupan offline cold-start Modul 1.
- **Konsekuensi Gate:** Keputusan ini menentukan apakah Phase 2/3 cukup memastikan *in-session offline resilience + honest cold-start retry* atau menambah tabel cache baca-saja `events` di SQLite.

---

## 3. Catatan konflik pada baseline awal

Bagian ini adalah jejak audit sebelum implementasi fase berikutnya. Status terkini
ada pada [Master Task Checklist](../MASTER_TASK_CHECKLIST.md). Identitas nullable
legacy sudah diterapkan pada Phase 2; status manual berurutan dan aturan H-7
sudah dikunci melalui jawaban pengguna pada Phase 3/4. Retensi P3.3 tetap ditunda.
Offline cold-start tetap retry jujur, tanpa perluasan tabel cache event baru.

| ID | Topik Konflik Terbuka | Pemilik Konfirmasi | Rekomendasi Default Audit | Konsekuensi pada Phase Gate |
| :--- | :--- | :--- | :--- | :--- |
| `OPEN-01` | Apakah `nim` & `program_studi` ditambahkan ke form Register/Profil atau kontrak `{ nama, email, password }` dipertahankan? | Anggun + Tim | Pertahankan `{ nama, email, password }` + tambah `confirmPassword` di UI | Harus dikunci sebelum mengubah `RegisterScreen` / DDL `users` di Phase 2. |
| `OPEN-02` | Apakah cold-start offline Modul 1 memerlukan cache SQLite `events` baca-saja per akun? | Anggun + Dhyva | Hanya aktifkan jika disetujui tim; minimal wajib jujur tanpa data dummy & terisolasi per akun | Menentukan ruang lingkup task penyimpanan lokal Modul 1 pada Phase 2/3. |
| `OPEN-03` | Kebijakan hapus event yang memiliki histori proposal `rejected`/`cancelled` atau berstatus non-`draft` | Tim (P3.3) | Tahan di guard saat ini (`pending`/`accepted` blokir hapus) sampai P3.3 | Menjadi syarat masuk **Task P3.3** (tidak memblokir penutupan Phase 1). |
| `OPEN-04` | Jam evaluasi & zona waktu H-7 `deadline_event` saat tanggal event berubah | Dhyva + Anggun (P4.1) | Zona kalender produk `Asia/Jakarta` | Menjadi syarat masuk **Task P4.1** (tidak memblokir penutupan Phase 1). |
| `OPEN-05` | Penggunaan proyek Firebase bersama (`notifikasi-2411521001`) vs akun masing-masing saat demo kelompok | Dhyva + Tim | Baseline kode memakai `notifikasi-2411521001` (Android) | Tidak memblokir Phase 1; konfirmasi sebelum uji integrasi push lintas perangkat (Phase 4/5). |
