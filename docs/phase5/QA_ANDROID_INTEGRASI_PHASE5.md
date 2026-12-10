# Phase 5 — QA Android dan integrasi antarmodul

Status: **`P5.1` (QA perangkat Android 16 fisik) LULUS** pada APK kandidat terbaru (`4446b8ce...`);
gate lintas tim (`P5.2` review Dhyva, `P5.3` backend bookmark Wanda, & sign-off formal `P3.3`)
masih **terbuka**.

## Kandidat dan lingkungan

- Base commit: `4e22637d9d4d63d15aae042a504b9292c7ff4d77`.
- Kandidat berupa working tree Phase 1–5 yang belum di-commit. Jangan menyebut
  hasilnya sebagai pengujian commit bersih `4e22637`. Snapshot setiap source
  dicatat oleh `mobile/tool/phase5_candidate.ps1` di `CANDIDATE_MANIFEST.json`.
- Android target: perangkat fisik API 36, model 2602DPT53G. APK QA:
  `com.spontan.spontan.phase5qa`, label **SPONTAN QA Phase 5**.
- APK QA menjalankan layar SPONTAN normal, API service, SQLite, Keystore, dan
  local notifications produksi. Entrypoint menolak package utama/release.
  Tidak ada halaman probe/JSON. Firebase registration sengaja dilewati agar
  akun/perangkat sintetis tidak didaftarkan ke proyek Firebase tim.
- REST QA: `http://127.0.0.1:5059/api`, melalui `adb reverse tcp:5059 tcp:5059`.
  Menggunakan entrypoint Express produksi, MySQL Laragon lokal, database
  `spontan_phase5_android_test`, media `.phase4-build/phase5-qa/`.
- Backend pada port 5000 dan data aplikasi utama tidak di-reset untuk QA ini.
  Suite HTTP otomatis membuat database unik `spontan_phase5_<pid>_<time>_test`
  dan media sementara, lalu menghapus keduanya setelah run.
- Web bukan target penerimaan sesuai kontrak Phase 1. Tes kamera browser
  dipisahkan dari regresi Flutter VM; hasil VM tidak membuktikan kamera fisik.

## Temuan dan perbaikan

1. **PDF privat:** route `/api/proposal-documents/:filename` kini memerlukan
   JWT dan referensi proposal milik pemanggil. Anonymous mendapat 401; akun lain
   dan referensi hilang mendapat 404. Response memakai `private, no-store`.
   Menyalin nama file milik akun lain ke JSON proposal ditolak; nama file bukan
   bukti kepemilikan.
2. **Pratinjau PDF:** Flutter mengirim JWT hanya ke route dokumen pada origin API
   yang sama, melarang redirect pada request berkredensial, dan membuang response
   jika sesi berganti. URL eksternal/port lain tidak menerima token.
3. **Simulasi sponsor:** endpoint simulasi mati secara default. Memerlukan
   `ENABLE_TEST_TOOLS=true` pada development/test dan selalu mati di release.
   Simulasi repository lokal tidak diperbolehkan untuk sesi login nyata.
4. **Integritas PDF:** alokasi PDF create dilakukan setelah pemeriksaan duplikat;
   rollback penggantian menjaga PDF lama dan membersihkan PDF baru. Melepas
   lampiran draft membersihkan file sesudah commit. Cleanup mempertahankan file
   yang masih dirujuk proposal lain, termasuk referensi legacy.
5. **Bookmark:** hasil adapter eksternal dengan owner yang berbeda dibuang;
   catatan asing tidak dipetakan menjadi milik akun aktif. Event yang hilang
   tetap disaring oleh visibility scope.
6. Fixture PDF kini memiliki offset xref/stream length yang benar untuk pratinjau
   Android, bukan sekadar header yang lolos pemeriksaan upload.

## Hasil otomatis

Diperbarui pada **10 Desember 2026** setelah perbaikan Prompt 1–4 (Phase 2A, 2B/3A, 4, dan kandidat Opsi A Phase 3B):

| Lapisan / perintah | Hasil | Batas bukti |
|---|---|---|
| `flutter analyze --no-pub` | Bersih (0 issues) | Seluruh source dan tes Flutter |
| `flutter test --no-pub --concurrency=1` | **110/110** | VM; mencakup `T-NEW-01`–`T-NEW-08`, `T-REG-M2`, `T-REG-M3`, dan 5 kontrak Phase 5 |
| Regresi khusus Modul 2/3/Phase 5 (`T-REG-M2` & `T-REG-M3`) | **36/36** | `modul2_api_sync_test` (12), `modul2_kebutuhan_test` (5), `modul2_proposal_upload_test` (6), `modul3_matching_and_proposal_test` (8), `phase5_integration_contract_test` (5) |
| `npm run test:modul1` | **167/167** | Handler/middleware, termasuk 5 clock kalender |
| `npm run test:readiness` | **9/9** | TLS options, seed/exit, runtime DDL, pengaman fixture lokal, & rate-limit proxy guard |
| `npm run test:smoke-phase1` | **18/18** | Schema fixture terbaru, port dinamis, alur HTTP dan integritas agregat `spontan_db` |
| `npm run test:phase2` | **16/16** | Express + MySQL: hash, dua akun, expiry, rate limit (`X-Forwarded-For` spoof guard), keamanan log |
| `npm run test:phase3` | **45/45** | HTTP/MySQL: transaksi parent-first, staging poster luar lock, cleanup poster DELETE, dan 9 kasus kandidat Opsi A `T-NEW-06` |
| `npm run test:phase4` | **51/51** | HTTP/MySQL: termasuk race delete-submit, rollback, poster, versi notifikasi, & regresi `T-NEW-06` |
| `npm run test:phase5` | **36/36** | Entry Express produksi, MySQL/media nyata; termasuk bootstrap no-demo/idempotensi & PDF privat pasca-arsip (`T-NEW-06`) |
| APK utama (`com.spontan.spontan`) & APK QA (`com.spontan.spontan.phase5qa`) | Build berhasil | Package & label diverifikasi `aapt2 dump badging`; SHA-256 dicatat di [APK_ARTIFACTS.json](APK_ARTIFACTS.json) & [CANDIDATE_MANIFEST.json](CANDIDATE_MANIFEST.json) (158 berkas) |

Detail hasil HTTP tersanitasi: [HTTP_INTEGRATION_RESULTS.json](HTTP_INTEGRATION_RESULTS.json).
Run memverifikasi agregat akhir 2 event, 1 kebutuhan, 1 proposal Cancelled, 1 PDF yang masih dirujuk, dan verifikasi bahwa arsip event berhistori `Cancelled` tetap mempertahankan riwayat serta PDF privat milik pemilik; database/media run kemudian dibersihkan. ID fixture dan hash PDF tercatat tanpa JWT, password, header autentikasi atau data pengguna.

## Ringkasan Review 13 File Modul 2/Bersama untuk Dhyva (`P5.2` — OPEN)

Status `P5.2`: **OPEN (menunggu review & sign-off resmi Dhyva)**. Belum ada catatan revisi dari Dhyva; seluruh uji regresi lokal Modul 2 (`T-REG-M2`: 23/23 uji Modul 2 + 5/5 kontrak Phase 5 + 36/36 HTTP/MySQL nyata) lulus 100%.

Diff aktual terhadap `HEAD` (`4e22637`): **13 file, `+904 / -338` baris**:

| File | Ringkasan Perubahan | Alasan & Dampak Modul 2 |
|---|---|---|
| `backend/src/controllers/kebutuhanController.js` | Parent-first lock (`childMutation.js`), guard `archived_at IS NULL`, validasi owner JWT | Mencegah race condition delete event vs tulis kebutuhan & mutasi pada event terarsip |
| `backend/src/controllers/proposalController.js` | Parent-first lock, cek duplikat sebelum tulis PDF, cleanup PDF orphan, guard `archived_at IS NULL` saat create, tutup `/simulate-status` default (`ENABLE_TEST_TOOLS=true` hanya dev/test) | Menjaga integritas file PDF & keamanan produksi; histori `GET /api/proposals` tetap terbaca termasuk pasca-arsip |
| `backend/src/middleware/proposalDocumentUpload.js` | Sanitasi error log dengan `logSafeServerError` & validasi header `%PDF-` | Mencegah kebocoran detail internal pada log server |
| `backend/src/routes/proposalRoutes.js` | Pemisahan rute dokumen PDF privat (`/api/proposal-documents/:filename`) & guard simulasi | Menutup akses anonim/lintas akun ke PDF proposal |
| `mobile/lib/repositories/kebutuhan_repository.dart` | Owner-scoped SQLite/SharedPreferences, `sessionEpoch`, & pruning saat event dihapus/diarsip | Mencegah kebocoran kebutuhan antar-akun & stale response |
| `mobile/lib/repositories/notification_repository.dart` | SQLite v3 (`metadata_json`), urutan `ensureInitialized()` sebelum baca owner, dedup bisnis, & penanda `event_unavailable` | Menjamin notifikasi proposal Modul 2 & event Modul 1 terisolasi per akun tanpa duplikasi |
| `mobile/lib/repositories/proposal_repository.dart` | Isolasi owner, `sessionEpoch`, `retainHistoricalOnEventArchive`, nonaktifkan simulasi lokal untuk akun nyata | Mempertahankan histori `Rejected`/`Cancelled` + `alasan_pembatalan` saat event diarsipkan |
| `mobile/lib/repositories/sponsor_repository.dart` | Adapter `remoteBookmarkFetcher` owner-scoped + `EventCacheScope.isVisible` | Menyiapkan integrasi Modul 3 tanpa mencampur bookmark lintas akun |
| `mobile/lib/screens/daftar_kebutuhan_screen.dart` | Pembaruan reaktif & sinkronisasi scope event | Konsistensi tampilan daftar kebutuhan setelah mutasi |
| `mobile/lib/screens/form_kebutuhan_screen.dart` | Penanganan error terstruktur & konsistensi payload | Mencegah state lokal tidak sinkron saat server menolak |
| `mobile/lib/screens/form_proposal_screen.dart` | Penanganan upload/ganti/lepas PDF sesuai kontrak server | Mencegah PDF orphan saat gagal submit/duplikat |
| `mobile/lib/screens/proposal_pdf_preview_screen.dart` | Bearer JWT origin-only, larangan redirect, & guard ganti sesi | Memungkinkan preview PDF privat secara aman |
| `mobile/lib/screens/proposal_screen.dart` | Penyegaran riwayat & konsistensi status tanpa simulasi produksi | Menjaga tracking proposal tetap akurat |

> **Panduan untuk Dhyva saat uji lokal simulasi sponsor:** endpoint `PATCH /api/proposals/:id/simulate-status` secara default mengembalikan `404` demi keamanan. Untuk mengaktifkan sementara di lingkungan lokal development/test, set `ENABLE_TEST_TOOLS=true` pada `backend/.env` (lihat [`.env.example`](../../backend/.env.example#L40-L41)). Nilai ini selalu diabaikan pada mode `production`/`release`.

## Status Integrasi Modul 3 — Backend Bookmark Wanda (`P5.3` — BLOCKED)

Status `P5.3`: **BLOCKED (menunggu kontrak endpoint & schema `sponsor_tersimpan` dari Wanda)**.
- Branch remote `origin/progress1-wanda` (`00ac205323ffbeb39c1256a52a2cb81c91d96429`) belum memuat backend/endpoint `sponsor_tersimpan`.
- Sesuai batas kepemilikan modul, tidak ada backend Modul 3 atau data dummy yang dibuat sepihak.
- Kontrak sisi Flutter (`SponsorRepository.remoteBookmarkFetcher`, isolasi `idUser`, dan `EventCacheScope.isVisible`) serta regresi `T-REG-M3` (`modul3_matching_and_proposal_test.dart` 8/8 + `phase5_integration_contract_test.dart` bookmark guard) **lulus 100%**.

## Matriks penerimaan perangkat fisik Android 16 (`T-E2E-01` & `T-E2E-02` — 10 Desember 2026)

Eksekusi dilakukan pada perangkat fisik **2602DPT53G (Android 16, API 36)** memakai APK QA terbaru
`com.spontan.spontan.phase5qa` (SHA-256 `4446b8ceec257b05414796c9fc3003a3aba7eace284eae0a2b99f332a9553669`,
terverifikasi identik antara host & `/sdcard/Download/spontan-phase5-qa.apk`), terhubung ke server
QA terisolasi `phase5QaServer.js` (`http://127.0.0.1:5059/api` via `adb reverse tcp:5059 tcp:5059`)
dan database MySQL `spontan_phase5_android_test` (`spontan_db` utama tidak disentuh).

| ID / Skenario | Status | Bukti Aktual di Perangkat Fisik |
|---|---|---|
| `T-E2E-01 #1` Login A -> Beranda (0 dummy) & Profil aktual + pull-to-refresh | **PASS** | `Halo, QA`, `0 Proposal Aktif`, banner `Buat event terlebih dahulu...` (0 skor dummy); Profil `QA Phase Five A`, `ID #2`, `NIM 9512345600`, `Sistem Informasi`; pull-to-refresh memanggil `GET /api/auth/me` di server QA. (`01_beranda_akun_a_0event.png`, `02_profil_akun_a.png`) |
| `T-E2E-01 #2` Buat Event + Kamera nyata + Simpan + Poster tampil & di disk | **PASS** | Dialog izin kamera Android 16 muncul & disetujui; foto kamera `3.78 MB` (`c081ffd1-7cff-48ee-8242-e2edd49e76ff.jpg`, `3,962,047` bytes) tersimpan di `.phase4-build/phase5-qa/event-posters/` dan tampil pada `Detail Event`; saat `adb reverse` sempat putus di tengah submit, form & foto tetap utuh. (`03_event_created_with_camera_poster.png`, `04_event_detail_with_poster.png`) |
| `T-E2E-01 #3` Edit Event (`Draft->Aktif`, `Seminar->Kompetisi`, `+Pelajar`, lepas poster) + Modul 2/3 matching | **PASS** | Status berubah `AKTIF`, kategori `Kompetisi`, audiens `Mahasiswa, Pelajar (SMA/SMK)`, poster dilepas & file lama `c081ffd1...jpg` langsung **terhapus dari disk** (`0` file); matching P1/P2 langsung berubah ke `Kompetisi` (`70%`), lalu naik ke **`Tinggi (100%)`** (`8 Cocok`) setelah tambah kebutuhan `Dana` (Modul 2). (`05_event_detail_edited_aktif_no_poster.png`, `06_sponsor_matching_100pct_after_kebutuhan.png`) |
| `T-E2E-01 #4` Restart penuh (`am force-stop`) -> Android Keystore & SQLite v3 | **PASS** | Setelah `Tandai semua dibaca` dan `am force-stop`, reopen langsung memulihkan sesi Akun A (`Halo, QA`) via Android Keystore dan SQLite v3 mempertahankan riwayat notifikasi tanpa duplikasi. (`07_notifikasi_before_restart.png`, `08_beranda_after_cold_restart.png`) |
| `T-E2E-01 #5` Offline -> Reconnect & Refresh | **PASS** | Saat `adb reverse` dilepas, muncul banner jujur `Offline — menampilkan daftar terakhir akun ini.` + tombol `Coba lagi` dan snapshot event tetap tampil; setelah reconnect & refresh, banner hilang dan daftar tersinkronisasi. (`09_offline_cached_snapshot.png`) |
| `T-E2E-01 #6` JWT Expiry / 401 di UI Android | **PASS** | Saat server QA menolak JWT dengan HTTP `401`, UI otomatis logout satu kali ke layar `Masuk ke Akun` dengan pesan aman `Sesi telah berakhir. Silakan masuk kembali.` (tanpa bocor token/detail internal). (`13_jwt_expiry_auto_logout_login.png`) |
| `T-E2E-01 #7` Logout A -> Login B -> Isolasi Lintas Akun | **PASS** | Akun B (`QA Phase Five B`, `ID #3`, `NIM 9512345601`) melihat `0` event, `0` proposal, dan `Belum ada notifikasi.` (0 data Akun A bocor). (`12_isolasi_akun_b_beranda.png`) |
| `T-E2E-01 #8` Hapus Event Berposter -> UI + MySQL QA + Disk Cleanup + `Event tidak tersedia` | **PASS** | Hapus `Workshop Cold Start QA` langsung menghapus baris DB QA, menghapus file poster `30e4e430-6335-451f-b6d2-e02a42b47132.png` dari disk (`0` file tersisa, `pending_cleanup=0`), dan tab `Notifikasi` langsung menampilkan chip `Event tidak tersedia`. (`11_notifikasi_event_tidak_tersedia.png`) |
| `T-E2E-02 #1` Cold-Start Notification Tap Native (`P4.2`) | **PASS** | Notifikasi native Android (`vis=PRIVATE`, `Pembaruan event SPONTAN`, tanpa bocor judul/email/token) tetap hidup di shade setelah proses dimatikan (`kill -9` PID `13705`, `pidof` kosong); tap dari shade meluncurkan PID baru (`17532`), memulihkan sesi Keystore Akun A, dan membuka `Detail Event` (`Workshop Cold Start QA`). (`10_cold_start_notification_tap_detail.png`) |
| `T-E2E-02 #2` Jadwal H-7 Native & Pembatalan (`P4.3`) | **PASS (registrasi & batal) + Batasan OEM** | `dumpsys alarm` membuktikan jadwal `RTC_WAKEUP` `ScheduledNotificationReceiver` terdaftar tepat pada `2026-12-11 09:00:00.000` (H-7 09.00 WIB, `inexactAllowWhileIdle` window +1h, `bucket=10`, `power_pending=--`) dan langsung dibatalkan saat status menjadi `Selesai`. Secara objektif dicatat bahwa default HyperOS tidak memasukkan aplikasi ke whitelist baterai, sehingga delivery deep-idle/pascareboot (`bucket=40`) tetap bergantung pada setelan baterai *Unrestricted* pengguna. |
| Integrasi Review M2 (`P5.2`) & Backend Bookmark Wanda (`P5.3`) | **OPEN / BLOCKED** | Regresi lokal `T-REG-M2` & `T-REG-M3` (`36/36`) + HTTP (`36/36`) lulus; menunggu review 13 file oleh Dhyva (`P5.2`) dan kontrak API `sponsor_tersimpan` dari Wanda (`P5.3`). |

**Ringkasan Agregat Tersanitasi Pasca-QA Perangkat (tanpa token/password/email):**
- DB QA (`spontan_phase5_android_test`): `users=4`, `events=1` (event Selesai), `needs=1`, `proposals=0`, `pending_cleanup=0`, file pada `.phase4-build/phase5-qa/event-posters/` = **`0`**.
- DB Utama (`spontan_db` — tidak disentuh): `users=5`, `events=7`, `audiences=8`, `needs=1`, `proposals=3`.
- Bukti screenshot tersanitasi (13 berkas lokal, diabaikan Git) tersimpan di `.phase4-build/phase5-evidence/01_*.png` s.d. `13_*.png`.

## Menjalankan ulang

```powershell
cd backend
npm run test:phase5
node src/scripts/phase5QaServer.js
```

`phase5QaServer.js` tidak mereset DB. Ia menyiapkan akun sintetis A/B pada DB
khususnya. Email fixture: `qa.phase5.a@test.invalid` dan
`qa.phase5.b@test.invalid`; password fixture lokal `Phase5Android!2026`.
Kredensial ini hanya untuk server QA port 5059, bukan akun pengguna.

```powershell
cd mobile
$env:ORG_GRADLE_PROJECT_PHASE4PROBE='false'
$env:ORG_GRADLE_PROJECT_PHASE5QA='true'
flutter build apk --debug --no-pub --target lib/main_qa_phase5.dart
adb reverse tcp:5059 tcp:5059
```

Verifikasi package dengan `aapt dump badging` sebelum memasang/menyalin APK.
Salin hasil QA ke `.phase4-build/apk/spontan-phase5-qa.apk` agar tidak tertukar
dengan APK utama. Untuk build utama, set kedua flag QA/probe ke `false` dan
gunakan `lib/main.dart`. Host ini memakai TEMP/TMP dan GRADLE_USER_HOME di
`.phase4-build/` karena ruang drive sistem terbatas.

Helper UI hanya menargetkan package QA:
`mobile/tool/phase5_android_ui.ps1` (`Tree`, `Tap`, `Text`, `Screenshot`). Ia
menolak mengetik/mengambil screenshot saat package QA tidak terlihat. Bukti
screenshot disimpan di `.phase4-build/phase5-evidence/`; jangan merekam layar
aplikasi pribadi, token, atau menu FCM diagnostik.

## Keputusan yang tetap berlaku

- `P3.3`: **kandidat Opsi A (Soft Archive `events.archived_at`)** telah diimplementasikan dan lulus seluruh uji otomatis lokal (`test:phase3` 45/45, `test:phase5` 36/36, Flutter `110/110`) tanpa mengubah FK `proposals` secara destruktif; namun **persetujuan resmi (sign-off) dari Dhyva dan Wanda masih terbuka** sebelum gate `P3.3` ditutup final. Lihat [KONTRAK_EVENT_POSTER_PHASE3.md](../phase3/KONTRAK_EVENT_POSTER_PHASE3.md).
- `P5.1`: **LULUS** pada perangkat fisik Android 16 (`2602DPT53G`, API 36) memakai APK QA terbaru (`4446b8ceec257b05414796c9fc3003a3aba7eace284eae0a2b99f332a9553669`); seluruh 8 skenario `T-E2E-01` dan `T-E2E-02` (cold-start tap & registrasi/pembatalan alarm H-7) terbukti dengan batasan OEM HyperOS dicatat jujur.
- `P5.2`: Review 13 file bersama bersama Dhyva masih **OPEN** (regresi lokal lulus 100%).
- `P5.3`: Integrasi bookmark `sponsor_tersimpan` bersama Wanda masih **BLOCKED** karena kontrak/endpoint backend Wanda belum tersedia; tidak ada backend tiruan/dummy yang dibuat.
- Pending/Accepted tetap memblokir delete (`403`); transisi event tetap manual berurutan.
- Delivery memakai jadwal lokal Android + REST dan histori per perangkat.
