# Manifest Baseline Gabungan Phase 1 — SPONTAN

Dokumen ini menetapkan baseline kerja bersama (*reproducible baseline*) untuk penyelesaian Modul 1 dan integrasi lintas Modul 1–3 sesuai **Task P1.1**. Seluruh nilai rahasia (*password*, *secret key*, kredensial pribadi) disensor (`<REDACTED>`).

---

## 1. Identitas Revisi & Rekonsiliasi Git

| Komponen | Nilai Tercatat | Keterangan |
| :--- | :--- | :--- |
| **Repository Remote** | `https://github.com/wnn-nn/spontan.git` | Remote `origin` |
| **Snapshot Lokal Pra-Phase 1** | `13016ce2d4e14953a8267aa56d4d34bf6b17babd` | `Merge pull request #8 from wnn-nn/progress3-dhyva` (tertinggal 8 commit dari `origin/main`) |
| **Commit Acuan Gabungan (`origin/main`)** | `4e22637d9d4d63d15aae042a504b9292c7ff4d77` | `Merge pull request #9 from wnn-nn/progress4-dhyva` (dipasok Dhyva) |
| **Branch Baseline Uji Terisolasi** | `phase1-modul1-baseline` | Dibuat langsung dari `4e22637d9d4d63d15aae042a504b9292c7ff4d77`; branch `main` lokal tidak ditimpa paksa |
| **Lokasi Cadangan Lokal Pra-Phase 1** | `filepunyague/phase1_local_backup/` | Diabaikan oleh `.gitignore`; menyimpan patch penuh & salinan berkas sebelum rekonsiliasi |

### Rincian 8 Commit Fondasi PR #9 (`13016ce..4e22637`)
1. `1d487f2` — `feat: MODUL 2, PROGRES 4 - perbaikan persistensi notifikasi dan integrasi FCM heads-up`
2. `380b79e` — `feat: MODUL 2, PROGRES 4 - upgrade cache lokal ke SQLite (sqflite)`
3. `df6b0fc` — `fix: validasi proposal ganda, pratinjau PDF proposal, dan detail profil dinamis`
4. `c192608` — `feat: tampilkan pop-up heads-up otomatis saat proposal dikirim atau status berubah`
5. `6a284a6` — `fix: pisahkan inisialisasi local popup dari FCM agar selalu tampil`
6. `cc690ac` — `fix: bungkus teks SnackBar sinkronisasi proposal dengan Expanded agar tidak overflow`
7. `8c5f8bb` — `chore: perbarui registrant plugin platform untuk printing dan sqflite`
8. `4e22637` — `Merge pull request #9 from wnn-nn/progress4-dhyva`

---

## 2. Audit Working Tree Pra-Rekonsiliasi & Keputusan File

Sebelum berpindah ke `phase1-modul1-baseline`, *worktree* pada `13016ce` memiliki 4 berkas *modified* dan 1 berkas *untracked*. Berikut hasil tinjauan dan perlakuannya:

| Berkas | Status Pra-Phase 1 | Keputusan pada Baseline `phase1-modul1-baseline` | Alasan Teknis |
| :--- | :--- | :--- | :--- |
| `mobile/android/build.gradle.kts` | Modified | **Direkonsiliasi & Dipertahankan (diperluas ke `name != "app"`)** | `4e22637` memakai `afterEvaluate` setelah `evaluationDependsOn(":app")`, yang rawan gagal pada siklus DSL AGP 8+/Gradle 9.3.1. Hook `LibraryAndroidComponentsExtension.finalizeDsl` menaikkan `compileSdk < 36` menjadi `36` secara aman untuk `file_picker` (API 34) maupun plugin Android lain. |
| `mobile/macos/Flutter/GeneratedPluginRegistrant.swift` | Modified | **Pakai versi `4e22637` (`8c5f8bb`)** | Diff lokal berasal dari snapshot `13016ce` yang belum mendaftarkan `firebase_core`, `firebase_messaging`, `flutter_local_notifications`, `printing`, dan `sqflite_darwin`. |
| `mobile/windows/flutter/generated_plugin_registrant.cc` | Modified | **Pakai versi `4e22637` (`8c5f8bb`)** | Diff lokal menghapus registrasi `firebase_core` dan `printing` yang dibutuhkan oleh `pubspec.lock` `4e22637`. |
| `mobile/windows/flutter/generated_plugins.cmake` | Modified | **Pakai versi `4e22637` (`8c5f8bb`)** | Diff lokal menghapus daftar plugin Windows dari `4e22637`. |
| `mobile/web/firebase-messaging-sw.js` | Untracked | **Dipindahkan ke cadangan lokal (`firebase-messaging-sw.js.bak`)** | Berisi `projectId: "notif-tbpmob"` (proyek uji personal), berbeda dengan proyek Firebase Android tim pada `4e22637` (`projectId: "notifikasi-2411521001"`). Selain itu `lib/firebase_options.dart` pada `4e22637` hanya mengonfigurasi Android (`UnsupportedError` pada Web). |

### Cara Memulihkan Pekerjaan Lokal Pra-Phase 1
Seluruh kondisi sebelum rekonsiliasi tersimpan di `filepunyague/phase1_local_backup/`:
- `pre_phase1_head_13016ce.diff` — diff terhadap `13016ce`
- `pre_phase1_vs_4e22637.diff` — diff terhadap `4e22637`
- `build.gradle.kts.13016ce_local.bak` — salinan utuh `build.gradle.kts` lokal
- `firebase-messaging-sw.js.bak` — salinan utuh service worker web proyek `notif-tbpmob`

Untuk memulihkan pada checkout `13016ce` bila diperlukan:
```powershell
git checkout 13016ce
git apply filepunyague/phase1_local_backup/pre_phase1_head_13016ce.diff
Copy-Item filepunyague/phase1_local_backup/firebase-messaging-sw.js.bak mobile/web/firebase-messaging-sw.js
```

---

## 3. Versi Lingkungan, Lockfile, dan Varian Platform

| Lapisan | Versi / Spesifikasi Aktual | Bukti / Pemeriksaan |
| :--- | :--- | :--- |
| **Sistem Operasi Host** | Windows 11 26H2 (`10.0.26300.9974`, x64) | `flutter doctor` |
| **Git CLI** | `2.53.0.windows.3` | `git --version` |
| **Node.js / npm (Express)** | Node `v22.20.0` / npm `10.9.3` | `node -v`, `npm -v` |
| **MySQL Server (Laragon)** | MySQL `8.4.3` (`127.0.0.1:3306`, `utf8mb4_unicode_ci`) | `SELECT VERSION()` |
| **Flutter SDK** | `3.47.4` (channel `stable`, rev `9584c6713b`, engine `06a2e2a110`) | `flutter.version.json` / `flutter --version` |
| **Dart SDK** | `3.13.3` (`stable`, constraint `pubspec.yaml`: `^3.13.3`) | `dart --version` |
| **Java / Gradle / Android SDK** | OpenJDK Temurin `25.0.5+8-LTS` (JVM target `17`), Gradle `9.3.1`, Android SDK `36.0.0` | `java -version`, `gradle-wrapper.properties` |
| **Konfigurasi Android App** | `applicationId = "com.spontan.spontan"`, `minSdk = 24`, `compileSdk = 36`, core library desugaring `2.1.4` | `mobile/android/app/build.gradle.kts` |
| **Peranti Uji Android Fisik** | `2602DPT53G` (`<ANDROID_TEST_SERIAL>`, `android-arm64`, Android 16 / API 36, Google Play Services aktif) | `flutter devices` |
| **Proyek Firebase Tim (Android)** | `projectId: "notifikasi-2411521001"`, `appId: "1:1005574563453:android:b0ac79bf0021f9d8dcf314"` | `mobile/firebase.json`, `mobile/lib/firebase_options.dart` |
| **SHA-256 `backend/package-lock.json`** | `8F709FA32C5403C23105D42EE251C26B81879D15EEF33CEBA94E15709F9054B7` | `Get-FileHash -Algorithm SHA256` |
| **SHA-256 `mobile/pubspec.lock`** | `1D5111D0602DDAE737F1B032920A7C60E77574306859C8F428EB4AE8350600BF` | `Get-FileHash -Algorithm SHA256` |

### Target Varian Platform
- **Target Penerimaan Utama:** **Android** (`minSdk = 24`, `compileSdk = 36`). Mendukung penuh `sqflite`, `printing`, `flutter_local_notifications`, dan `firebase_messaging` (`notifikasi-2411521001`).
- **Non-Target Penerimaan Saat Ini:** **Web, Windows, macOS, Linux, iOS**. `DefaultFirebaseOptions.currentPlatform` pada `4e22637` sengaja melempar `UnsupportedError` selain Android (dan `NotificationService.init()` menangkap/melewati inisialisasi FCM secara aman pada non-Android/widget test), sedangkan `sqflite` tanpa FFI web/desktop hanya ditujukan untuk runtime mobile Android. Jalur Web hanya menjadi target penerimaan apabila tim memutuskan registrasi aplikasi Web pada proyek Firebase tim.

---

## 4. Kontrak Konfigurasi Lingkungan (Tanpa Nilai Rahasia)

Berkas `backend/.env` tidak disimpan di Git (`.gitignore`). Berikut struktur kunci yang digunakan runtime Express dan skrip uji:

| Variabel | Wajib | Default di Kode | Peruntukan Dev Bersama | Peruntukan Uji Terisolasi (Phase 1+) |
| :--- | :--- | :--- | :--- | :--- |
| `PORT` | Tidak | `5000` | `5000` | `5059` (atau port bebas saat smoke terisolasi) |
| `DB_HOST` | Tidak | `localhost` | `localhost` | `localhost` |
| `DB_PORT` | Tidak | `3306` | `3306` | `3306` |
| `DB_USER` | Tidak | `root` | `<CONFIGURED_LOCAL_USER>` | `<CONFIGURED_LOCAL_USER>` |
| `DB_PASSWORD` | Tidak | `""` | `<REDACTED>` | `<REDACTED>` |
| `DB_NAME` | Tidak | `spontan_db` | `spontan_db` (**jangan di-reset saat tes!**) | `spontan_db_test` (**khusus tes otomatis**) |
| `JWT_SECRET` | Ya (prod) | fallback dev string | `<REDACTED>` | `<TEST_ONLY_JWT_SECRET>` |
| `JWT_EXPIRES_IN` | Tidak | `7d` | `7d` | `7d` (atau durasi pendek untuk uji kadaluwarsa) |
| `EVENT_POSTER_DIR` | Tidak | `backend/uploads/event-posters` | default | `filepunyague/test_media/event-posters` |
| `PROPOSAL_DOC_DIR` | Tidak | `backend/uploads/proposal-documents` | default | `filepunyague/test_media/proposal-documents` |

---

## 5. Schema MySQL 8.4.3 Baseline (5 Tabel Aktual)

Pemeriksaan langsung pada MySQL `8.4.3` menunjukkan 5 tabel aktif sesuai `backend/src/scripts/initDb.js`:

1. **`users`**
   - Kolom: `id_user INT PK AUTO_INCREMENT`, `nama VARCHAR(100) NOT NULL`, `email VARCHAR(100) NOT NULL UNIQUE`, `password_hash VARCHAR(255) NOT NULL`, `created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP`.
2. **`events`**
   - Kolom: `id_event INT PK AUTO_INCREMENT`, `id_pembuat INT NOT NULL FK -> users(id_user) ON DELETE CASCADE`, `judul VARCHAR(150) NOT NULL`, `deskripsi TEXT NOT NULL`, `tanggal_mulai DATE NOT NULL`, `tanggal_selesai DATE NOT NULL`, `lokasi VARCHAR(150) NOT NULL`, `kategori VARCHAR(50) NOT NULL`, `estimasi_peserta INT NOT NULL`, `poster_event VARCHAR(255) NULL`, `status ENUM('draft','aktif','selesai') DEFAULT 'draft'`, `created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP`.
3. **`event_target_audiences`**
   - Kolom: `id INT PK AUTO_INCREMENT`, `id_event INT NOT NULL FK -> events(id_event) ON DELETE CASCADE`, `target_audience VARCHAR(50) NOT NULL`, `UNIQUE KEY unique_event_audience (id_event, target_audience)`.
4. **`kebutuhan_sponsorship`** *(Modul 2 — Dhyva)*
   - Kolom: `id_kebutuhan INT PK AUTO_INCREMENT`, `id_event INT NOT NULL FK -> events(id_event) ON DELETE CASCADE`, `jenis_kebutuhan ENUM('Dana','Barang','Media Partner','Lainnya') NOT NULL`, `deskripsi VARCHAR(255) NOT NULL`, `nilai_estimasi DECIMAL(15,2) NOT NULL DEFAULT 0.00`, `satuan_keterangan VARCHAR(100) NULL`, `status ENUM('Terbuka','Terpenuhi') DEFAULT 'Terbuka'`, `created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP`.
5. **`proposals`** *(Modul 2 & sumber otoritatif guard edit/hapus Modul 1)*
   - Kolom: `id_proposal INT PK AUTO_INCREMENT`, `id_event INT NOT NULL FK -> events(id_event) ON DELETE CASCADE`, `id_sponsor VARCHAR(50) NOT NULL`, `sponsor_name VARCHAR(150) NULL`, `event_name VARCHAR(150) NULL`, `jenis_kebutuhan VARCHAR(100) NULL`, `id_pengirim INT NOT NULL FK -> users(id_user) ON DELETE CASCADE`, `isi_proposal TEXT NOT NULL`, `file_dokumen VARCHAR(255) NULL`, `status ENUM('draft','pending','accepted','rejected','cancelled') DEFAULT 'draft'`, `alasan_pembatalan TEXT NULL`, `catatan_sponsor TEXT NULL`, `tanggal_kirim DATETIME NULL`, `status_diperbarui_pada DATETIME NULL`, `created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP`.

*(Catatan: Tabel MySQL untuk `sponsors`, `sponsor_tersimpan`, dan `notifications` belum dibuat di server; saat ini katalog/bookmark sponsor berada di klien Modul 3 dan cache lokal SQLite perangkat memakai `LocalDatabase` Flutter pada `spontan_local_v4.db`).*

---

## 6. Prosedur Reproduksi untuk Anggota Tim

### A. Menyiapkan Checkout & Dependensi Sesuai Lockfile
```powershell
git fetch --all
git checkout phase1-modul1-baseline

# 1. Backend Express (sesuai backend/package-lock.json)
cd backend
npm ci

# 2. Mobile Flutter (sesuai mobile/pubspec.lock)
cd ..\mobile
flutter pub get
```

### B. Menjalankan Uji Validasi Modul 1 Deterministik (Tanpa DB / Murni Validator Handler)
```powershell
cd ..\backend
node src/scripts/testModul1Validation.js
# Uji lintas tanggal kalender berbeda:
node src/scripts/testModul1Validation.js --clock=2027-03-15
```

### C. Menyiapkan / Mereset Dataset Uji Terisolasi & Smoke API + MySQL Nyata
> **Aman:** Skrip menolak berjalan pada `spontan_db` dan hanya menyasar database berakhiran `_test` (default `spontan_db_test`) serta folder media terisolasi `filepunyague/test_media/`.

```powershell
cd backend
node src/scripts/resetModul1TestDataset.js
node src/scripts/smokePhase1Baseline.js
```

### D. Pemeriksaan Statis, Widget Test, dan Build Debug Android
```powershell
cd ..\mobile
flutter analyze
flutter test --reporter expanded
flutter build apk --debug
```

---

## 7. Asal Bukti Verifikasi (Provenance) & Status Working Tree Phase 1

### Status Working Tree pada Branch `phase1-modul1-baseline` (`HEAD` = `4e22637d9d4d63d15aae042a504b9292c7ff4d77`)
- **Modified (5 berkas):**
  - `mobile/android/build.gradle.kts` — rekonsiliasi `finalizeDsl` `compileSdk = 36` untuk seluruh library plugin Android (`name != "app"`).
  - `backend/src/controllers/eventController.js` — injeksi parameter opsional `now` pada `normalizeInput` & ekspor helper validasi untuk kontrak uji.
  - `backend/src/scripts/testModul1Validation.js` — pengujian langsung validator handler & middleware dengan mutasi satu field dan multi-clock.
  - `backend/package.json` — penambahan skrip npm `test:modul1`, `test:reset-db`, `test:smoke-phase1`.
  - `mobile/test/event_model_and_validation_test.dart` — pengujian tanggal deterministik lintas clock memakai `Modul1TestClock`.
- **Untracked / Baru (5 berkas proyek):**
  - `backend/src/scripts/modul1TestFixtures.js`
  - `backend/src/scripts/resetModul1TestDataset.js`
  - `backend/src/scripts/smokePhase1Baseline.js`
  - `mobile/test/helpers/modul1_test_fixtures.dart`
  - `docs/phase1/BASELINE_MANIFEST_PHASE1.md` & `docs/phase1/KEPUTUSAN_KONTRAK_MODUL1_PHASE1.md`

### Tabel Provenance Bukti Uji Phase 1
| ID Uji | Perintah / Target | Jenis Bukti (Mock vs Nyata) | Revisi Dasar | Hasil Aktual |
| :--- | :--- | :--- | :--- | :--- |
| **T1.1a** | `GET http://127.0.0.1:5000/api/health` & inspeksi baca-saja `spontan_db` | **Server & MySQL 8.4.3 Nyata** (Baca-saja) | `4e22637` | `200 OK`; 5 tabel aktif (`users=5, events=8, audiences=9, kebutuhan=1, proposals=3`) utuh sebelum & sesudah uji. |
| **T1.1b / T1.3d** | `node backend/src/scripts/smokePhase1Baseline.js` | **Express Nyata (`:5059`) + MySQL 8.4.3 Nyata (`spontan_db_test`) + Disk Media Terisolasi** | `4e22637` + patch Phase 1 | **18/18 Lulus** (`exit 0`): health, reference-data, login A/B, `/auth/me`, guard 401/409, unggah PNG + static `nosniff`, tolak gambar rusak `400` & >5MB `413`, isolasi kepemilikan `404`, edit event historis `200`, guard proposal `pending`/`accepted` `403`, hapus event bersih `200`. |
| **T1.2** | Audit jejak `BASELINE_MANIFEST_PHASE1.md` & `KEPUTUSAN_KONTRAK_MODUL1_PHASE1.md` | **Audit Statis & Pemeriksaan Kebocoran Rahasia** | `4e22637` + patch Phase 1 | **0 nilai rahasia bocor**; 9 kontrak aturan (`DEC-M1-01`..`09`) & 5 item gate terbuka (`OPEN-01`..`05`) tercatat dengan pemilik jelas. |
| **T1.3a** | `node backend/src/scripts/testModul1Validation.js` | **Validator Handler & Middleware Express Murni** (Tanpa DB) | `4e22637` + patch Phase 1 | **167/167 Lulus** (`exit 0`) lintas 6 tanggal kalender (`2026-09-01`, `2026-12-09`, `2026-12-31`, `2027-02-28`, `2028-02-29`, `2027-08-17`). |
| **T1.3b** | `node backend/src/scripts/testModul1Validation.js --skip-multi-clock --simulate-single-failure` | **Uji Negatif Runner & Exit Code** | `4e22637` + patch Phase 1 | **37/38 Lulus, 1 Gagal** dengan **`exit code 1`** terverifikasi. |
| **T1.3c** | `assertSafeTestDbName('spontan_db')` | **Uji Guard Keamanan Database** | `4e22637` + patch Phase 1 | **Ditolak keras (`[SAFETY BLOCK]`)**; `spontan_db` terlindungi dari reset tak sengaja. |
| **T1.1c** | `flutter pub get` -> `flutter analyze` -> `flutter test` -> `flutter build apk --debug` | **Klien Flutter & Build Android** | `4e22637` + patch Phase 1 | Tertahan pada unduhan awal paket `printing` dari `pub.dev` akibat restriksi TLS proxy sesi agen; wajib dijalankan sekali dari terminal PowerShell lokal pengguna untuk menutup Gate Android fisik. |
