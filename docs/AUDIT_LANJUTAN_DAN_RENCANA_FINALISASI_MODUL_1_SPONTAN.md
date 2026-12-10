# Audit Lanjutan dan Rencana Finalisasi Modul 1 SPONTAN

**Tanggal Audit:** 10 Desember 2026 (WIB)  
**Ruang Lingkup:** Tahap A — Audit menyeluruh, analisis temuan, perlindungan lintas modul, pembaruan Master Task Checklist, dan perencanaan implementasi bertahap (**read-only**, tanpa perubahan source code, schema database, dependency, atau status Git)  
**Pemilik Modul 1:** Anggun Meika Candra (`2411521012` / `themaigic`)  
**Integrasi Lintas Modul:** Dhyva Aulia Hendri (`2411521001` / Modul 2, SQLite, Notifikasi/FCM, Infrastruktur TiDB) dan Wanda Fitriardi (`2411521004` / Modul 3 Matching, Katalog, Bookmark, Tracking)  
**Dokumen Pendamping:** [`PROMPT_IMPLEMENTASI_BERTAHAP_MODUL_1_SPONTAN.md`](./PROMPT_IMPLEMENTASI_BERTAHAP_MODUL_1_SPONTAN.md)  
**Baseline Git Saat Audit:** Branch `phase1-modul1-baseline` di atas commit `4e22637d9d4d63d15aae042a504b9292c7ff4d77` (`Merge pull request #9 from wnn-nn/progress4-dhyva`), dengan `107` entri working tree (`65` modified, `42` untracked) yang belum di-commit; branch `main` lokal masih di `13016ce`.

---

## Bagian A – Executive Summary

### 1. Kondisi Aktual Proyek Setelah Pekerjaan Sebelumnya
Proyek SPONTAN telah berkembang jauh melampaui baseline awal `4e22637`. Seluruh fondasi **Phase 1 sampai Phase 6** untuk Modul 1 sebagian besar telah diimplementasikan pada working tree lokal branch `phase1-modul1-baseline`, termasuk:
- Penutupan endpoint debug `/api/debug/db`, pemisahan konfigurasi `development` vs `release`, rate limiter login, kebijakan HTTPS nonlokal, serta enkripsi token JWT berbasis Android Keystore (`MainActivity.kt` + `AuthStorage`).
- Registrasi lengkap (`nama`, `nim` 10 digit, `program_studi`, `email`, `password`, `confirm_password`) dengan dukungan kompatibilitas akun legacy (`null`-safe), serialisasi siklus hidup sesi (`SessionData`), dan eliminasi angka dummy pada kartu *Proposal Aktif* Beranda & Profil.
- Kontrak CRUD Event dengan kalender produk `Asia/Jakarta`, transisi status manual berurutan (`draft -> aktif -> selesai`), upload/ganti/lepas poster multipart/JSON + antrean cleanup `event_poster_cleanup`, transaksi `READ COMMITTED` parent-first locking lintas event/kebutuhan/proposal, dan privasi dokumen PDF proposal (`/api/proposal-documents/:filename`).
- Penjadwalan notifikasi H-7 pukul 09.00 WIB berbasis `EventNotificationCoordinator`, versi transisi status/jadwal (`schedule_version`, `status_version`, `status_changed_at`), deduplikasi bisnis, dan upgrade SQLite lokal ke v3 (`LocalDatabase`).

Namun, audit lanjutan secara langsung terhadap source code dan bukti pengujian menemukan **10 temuan konkret** (`TEMUAN-01` s.d. `TEMUAN-10`) yang mencakup: celah bug/hardening backend & frontend yang baru terdeteksi dari inspeksi kode mendalam, sisa data dummy pada seksi *Rekomendasi Sponsor* di `HomeScreen`, kebijakan retensi `P3.3`/`P3.4` yang masih tertunda, kebersihan working tree Git, serta gate penerimaan eksternal (Android fisik, OEM notification, review gabungan Dhyva, backend bookmark Wanda, dan TiDB Cloud).

### 2. Pemisahan Tegas: Tersedia vs Diuji Lokal vs Benar-Benar Selesai

| Kategori | Cakupan Fitur / Pekerjaan | Bukti & Batas Kebenaran |
|---|---|---|
| **Benar-Benar Selesai (`DONE`)** | **Phase 1 (`P1.1`, `P1.2`, `P1.3`)**, inti autentikasi & registrasi (`P2.2`), serialisasi sesi & isolasi memori/storage (`P2.3`), CRUD/kalender/status manual/matching event (`P3.1`), kontrak waktu & pemicu notifikasi server (`P4.1`, `P4.4`). | Terbukti di kode sumber dan lulus analisis statis + pengujian otomatis murni pada sesi audit ini (`flutter analyze` 0 issue, Flutter VM **103/103**, validasi backend **167/167**, security readiness **7/7**). |
| **Sudah Tersedia & Diuji Lokal, Tetapi Masih Memiliki Celah Kode (`PARTIAL`)** | Hardening backend & poster (`P2.1`, `P3.2`), UI Beranda/Profil (`P2.4`), inisialisasi & UX notifikasi (`P4.2`), cleanup media saat `DELETE /api/events/:id` (`P3.4`), serta konfigurasi cleartext/release URL (`AndroidManifest.xml`, `api_constants.dart`). | Fungsi utama berjalan di tes otomatis, namun inspeksi kode menemukan celah konkret (`TEMUAN-01`, `TEMUAN-03`, `TEMUAN-04`, `TEMUAN-05`, `TEMUAN-06`) yang perlu diperbaiki sebelum merge. |
| **Belum Terbukti / Menunggu Gate Eksternal (`UNVERIFIED` / `BLOCKED`)** | Penerimaan Android fisik APK QA (`P2-DoD`, `P3.5`, `P5.1`), delivery alarm background/terminated/reboot OEM (`P4.3`), keputusan retensi `Rejected`/`Cancelled` (`P3.3`), review gabungan 13 file Modul 2 bersama Dhyva (`P5.2`), integrasi backend bookmark Wanda (`P5.3`), kebersihan commit PR & positive release signing (`P6.0`, `P6.1`), serta penerimaan TiDB Cloud (`P6.2`). | Bukti perangkat/cluster/tim belum ada. MySQL Laragon juga sedang nonaktif saat audit (`ECONNREFUSED 127.0.0.1:3306`), sehingga 5 suite HTTP+MySQL lokal hanya memiliki bukti historis 9 Desember 2026 (`MASTER_VERIFICATION.json`) dan wajib diulang pada Tahap B. |

### 3. Ringkasan Kesiapan Merge Modul 1
**Status Kesiapan Merge: BELUM SIAP MERGE (`HOLD`).**  
Inti fungsional Modul 1 secara teknis sudah sekitar **80%–85% matang di level kode lokal**, namun penggabungan langsung ke `main` saat ini masih terhalang oleh:
1. **3 Gate P0 yang belum tertutup:** keputusan retensi/cleanup hapus event (`TEMUAN-01`), penerimaan UI/perangkat Android fisik (`TEMUAN-02`), dan review gabungan 13 file Modul 2 bersama Dhyva (`TEMUAN-07`).
2. **4 Perbaikan teknis mandiri yang cepat dan berdampak tinggi:** hardening transaksi/log/rate-limit backend (`TEMUAN-04`), pembersihan dummy *Rekomendasi Sponsor* di `HomeScreen` + refresh Profil (`TEMUAN-05`), perbaikan urutan init `NotificationRepository` + UX notifikasi (`TEMUAN-03`), dan pengetatan `usesCleartextTraffic` + URL release (`TEMUAN-06`).
3. **1 Persiapan Git wajib:** merapikan `107` entri uncommitted & membuang churn CRLF/LF 5 file registrant generated sebelum membuka PR (`TEMUAN-09`).

---

## Bagian B – Validasi Master Task Checklist Sebelumnya

Pemeriksaan ulang terhadap seluruh task Phase 1 sampai Phase 6 pada [`docs/MASTER_TASK_CHECKLIST.md`](./MASTER_TASK_CHECKLIST.md) berdasarkan kondisi kode sumber aktual dan eksekusi pengujian aman sesi ini:

| ID Task | Deskripsi | Kondisi Aktual | Bukti Implementasi | Hasil Validasi | Status | Tindak Lanjut |
|---|---|---|---|---|---|---|
| **P1.1** | Tetapkan baseline gabungan yang dapat diulang | Branch `phase1-modul1-baseline` berdiri di atas `4e22637`; backup lokal pra-Phase 1 tersimpan di `filepunyague/phase1_local_backup/`; lockfile & manifest lingkungan tercatat lengkap. | `docs/phase1/BASELINE_MANIFEST_PHASE1.md`, `mobile/android/build.gradle.kts` (`finalizeDsl` SDK 36). | Baseline dapat direproduksi; catatan historis smoke 18/18 lulus 9 Des 2026. | **DONE** | Tidak perlu diulang. (Kebersihan commit baru ditangani di `P6.0`). |
| **P1.2** | Kunci kontrak produk yang memengaruhi implementasi | Seluruh konflik PRD v1.1 vs v1.2 vs kode (pembagian peran tim, `>=10` peserta, kalender Jakarta, status manual, H-7 09.00 WIB, `minSdk=24`, cold-start offline retry) terdokumentasi dengan pemilik keputusan. | `docs/phase1/KEPUTUSAN_KONTRAK_MODUL1_PHASE1.md`, `docs/phase3/KONTRAK_EVENT_POSTER_PHASE3.md`, `docs/phase4/KONTRAK_NOTIFIKASI_MODUL1_PHASE4.md`. | Kontrak acuan jelas dan konsisten lintas dokumen; item retensi sengaja diteruskan ke `P3.3`. | **DONE** | Tidak perlu diulang. |
| **P1.3** | Stabilkan fixture dan jalur tes validasi Modul 1 | Validator handler & middleware diuji dengan clock terinjeksi pada 5 tanggal kalender berbeda; fixture PDF/PNG/JPEG sintetis & guard DB/media uji aktif. | `backend/src/scripts/testModul1Validation.js`, `modul1TestFixtures.js`, `resetModul1TestDataset.js`. | **LULUS (Audit Ini):** `npm run test:modul1` = **167/167**; `npm run test:readiness` = **7/7**. | **DONE** | Tidak perlu diulang. |
| **P1-DoD** | Validasi DoD Phase 1 | Seluruh prasyarat baseline, kontrak, dan stabilitas fixture lokal terpenuhi. | `docs/MASTER_VERIFICATION.json`, hasil run audit ini. | Lulus penuh untuk gerbang Phase 1. | **DONE** | Tidak perlu diulang. |
| **P2.1** | Tutup akses debug lintas akun & amankan konfigurasi auth | `/api/debug/db` default `404` & terproteksi JWT agregat bila opt-in dev; `runtimeConfig.js` menolak secret default/template di release; rate limiter login & HTTPS nonlokal aktif. **Namun** masih ditemukan: raw `console.error` di `eventController.js:206,227` & `proposalDocumentUpload.js:78`, `X-Forwarded-For` spoofing di `loginRateLimiter.js:41-46`, serta `usesCleartextTraffic="true"` global di `AndroidManifest.xml:14`. | `backend/src/server.js`, `runtimeConfig.js`, `loginRateLimiter.js`, `eventController.js`, `mobile/android/app/src/main/AndroidManifest.xml`, `api_constants.dart`. | Sebagian besar lulus (`test:readiness` 7/7, Flutter auth tests lulus), namun 3 celah hardening masih terbuka (`TEMUAN-04`, `TEMUAN-06`). | **PARTIAL** | Tutup celah hardening melalui Task baru **`P2.5`**. |
| **P2.2** | Lengkapi alur registrasi sesuai kontrak identitas | Form & API memvalidasi `nama` (3–100), `nim` (10 digit unik), `program_studi` (3–100), `email` (case-insensitive unik), `password` (6–128), `confirm_password`; akun legacy `nim/prodi = null` tetap terbaca tanpa data palsu; `password_hash` tidak keluar ke payload publik. | `backend/src/controllers/authController.js:75-215`, `mobile/lib/screens/register_screen.dart`, `mobile/lib/models/user_model.dart`. | Lulus uji unit/widget Flutter (`phase2_account_security_profile_test.dart`) & validasi backend (`167/167`). | **DONE** | Tidak perlu implementasi ulang; cukup verifikasi E2E di perangkat pada `P5.1`. |
| **P2.3** | Serialkan pemulihan sesi, logout, dan isolasi cache | `AuthStorage` memakai Android Keystore AES-256-GCM, IO serial, marker logout `spontan_auth_token_disabled`, fail-closed tanpa fallback plaintext di Android nyata; `SessionData` serial; `sessionEpoch` membuang respons sesi lama; `SessionStartScreen` memisahkan 401/404 dari timeout/5xx. | `MainActivity.kt`, `auth_storage.dart`, `session_data.dart`, `session_start_screen.dart`, `api_service.dart`, `master_auth_security_test.dart`. | Lulus penuh di VM (`master_auth_security_test.dart` 5/5 + `phase2_account_security_profile_test.dart`). | **DONE** *(Kode/VM)* | Tidak perlu ubah kode; tinggal verifikasi perilaku Keystore nyata pada Android fisik di `P2-DoD` / `P5.1`. |
| **P2.4** | Gunakan identitas aktual dan angka profil/beranda yang sah | Kartu *Proposal Aktif* di `HomeScreen` dan seluruh kartu di `ProfileScreen` sudah reaktif tanpa dummy. **Namun** seksi *Rekomendasi Sponsor* di `HomeScreen:614-675` masih memakai skor kecocokan hardcoded (`100%`, `85%`, `70%`, `75%`); badge status kartu event di `HomeScreen:563-591` selalu hijau; pull-to-refresh `ProfileScreen:58-66` tidak memanggil `ApiService.getMe()` & baris 76 rawan kebocoran `EventStore()` tanpa dispose. | `mobile/lib/screens/home_screen.dart:563-675`, `mobile/lib/screens/profile_screen.dart:58-79`. | Kartu Proposal & Profil lulus tes VM, tetapi sisa dummy Beranda & refresh Profil masih terbuka (`TEMUAN-05`). | **PARTIAL** | Selesaikan sisa pembersihan `HomeScreen` & `ProfileScreen` pada `P2.4`. |
| **P2-DoD** | Validasi DoD Phase 2 pada Android kandidat terbaru | Belum dieksekusi pada APK QA terbaru (`qa_installed: false`). | `docs/MASTER_VERIFICATION.json:37-43`, `docs/phase5/QA_ANDROID_INTEGRASI_PHASE5.md`. | Belum diuji di perangkat fisik. | **UNVERIFIED** | Jalankan smoke Android (login A/B, restart, expiry, Keystore nyata) bersama `P5.1`. |
| **P3.1** | Selaraskan kontrak CRUD, tanggal, status, dan matching | ID unik dari server, partial `PUT`, kalender `Asia/Jakarta`, edit historis sah, transisi manual `draft -> aktif -> selesai` (tolak lompat/mundur `409`), guard proposal `accepted` (`403`) & fail-closed tabel hilang (`503`), refresh matching P1/P2/P3 terkonfirmasi. | `backend/src/controllers/eventController.js:36-173`, `utils/productCalendar.js`, `edit_event_screen.dart`, `event_detail_screen.dart`. | Lulus penuh di `test:modul1` (167/167), Flutter `phase3_event_contract_test.dart` (VM), dan historis `test:phase4` (42/42). | **DONE** | Tidak perlu implementasi ulang; ulangi suite DB saat Laragon aktif di Tahap B. |
| **P3.2** | Tambahkan ganti atau lepas poster dengan cleanup yang aman | Kontrak multipart/JSON (`keep`/`url`/`photo`/`remove`), validasi magic-bytes ≤ 5 MiB, dan antrean `event_poster_cleanup` sudah berjalan. **Namun** di `eventController.js:239-255`, `stagePoster(req.file)` (disk I/O + `enqueuePoster(pool)`) dipanggil **di dalam** transaksi setelah `lockEvent` (risiko pool deadlock & row lock panjang), serta `eventTransaction.js:25-38` tetap memanggil `db.release()` setelah `db.destroy()`. | `backend/src/controllers/eventController.js:233-280`, `backend/src/services/posterCleanup.js:30-44`, `backend/src/services/eventTransaction.js:12-39`. | Fungsionalitas dasar lulus, tetapi celah arsitektur konkurensi & manajemen koneksi perlu diperbaiki (`TEMUAN-04`). | **PARTIAL** | Pindahkan `stagePoster` sebelum membuka transaksi/lock & rapikan guard `destroyed` di `eventTransaction.js`. |
| **P3.3** | Putuskan kebijakan hapus dan retensi berdasarkan status | Tabel keputusan 9 kasus sudah disusun, tetapi belum mendapat persetujuan bersama Anggun, Dhyva, dan Wanda. | `docs/phase3/KONTRAK_EVENT_POSTER_PHASE3.md:63-85`. | Keputusan tim masih terbuka (`TEMUAN-01`). | **BLOCKED** | Koordinasi final 3 pemilik modul untuk mengunci tabel keputusan retensi. |
| **P3.4** | Terapkan guard, transaksi, dan cleanup hapus event secara lengkap | Guard `pending`/`accepted` (`403`), fail-closed `503`, dan parent-first lock lintas event/kebutuhan/proposal sudah aktif. **Namun** (1) `DELETE /api/events/:id` di `eventController.js:282-291` tidak menjadwalkan cleanup poster terkelola (file poster jadi orphan meski tanpa proposal), (2) FK `proposals` masih `ON DELETE CASCADE` menghapus histori `Rejected`/`Cancelled`, dan (3) cleanup PDF akibat DELETE event menunggu keputusan `P3.3`. | `backend/src/controllers/eventController.js:282-291`, `backend/src/scripts/initDb.js:133`, `backend/src/services/childMutation.js`. | Guard & race delete-submit lulus historis 42/42, tetapi cleanup media DELETE & kebijakan retensi belum lengkap (`TEMUAN-01`). | **PARTIAL** | Tambah `enqueuePoster` pada `deleteEvent` segera; terapkan revisi FK/arsip/PDF setelah `P3.3` disepakati. |
| **P3.5** | Buktikan rekonsiliasi event dan data turunan pada perangkat | Implementasi `EventStore`, `EventCacheScope`, `EventReconciler`, tombstone sesi, dan pruning kebutuhan/proposal/bookmark/notifikasi sudah lulus di Flutter VM. Belum dibuktikan end-to-end pada perangkat Android fisik. | `event_store.dart`, `event_cache_scope.dart`, `event_reconciler.dart`, `phase3_event_contract_test.dart`. | VM lulus, perangkat Android belum diuji (`TEMUAN-02`). | **UNVERIFIED** | Verifikasi E2E hapus/edit/offline/reconnect pada Android fisik di `P5.1`. |
| **P3-DoD** | Validasi DoD Phase 3 | Terhalang `P3.2` (hardening lock), `P3.3` (keputusan tim), `P3.4` (cleanup DELETE), dan `P3.5` (Android). | Lihat P3.2–P3.5. | Belum terpenuhi. | **PARTIAL** | Tutup setelah P3.2–P3.5 selesai & suite DB diulang. |
| **P4.1** | Tetapkan kontrak delivery dan waktu pemicu | Kontrak disetujui pengguna: jadwal lokal Android + REST, H-7 09.00 WIB (`Asia/Jakarta`), Draft/Aktif, catch-up sekali sebelum mulai, riwayat per perangkat, teks popup privat. | `docs/phase4/KONTRAK_NOTIFIKASI_MODUL1_PHASE4.md:1-53`. | Kontrak final jelas dan terdokumentasi. | **DONE** | Tidak perlu diulang. |
| **P4.2** | Tuntaskan acceptance riwayat, identitas, baca, dan deep link native | Identitas bisnis (`deadline_event:*`, `event_status:*`), dedup, SQLite v3 (`metadata_json`), persistensi baca, dan guard owner tap sudah lulus di VM. **Namun** (1) cold-start tap native belum terbukti di perangkat, (2) `notification_repository.dart:77-85` memanggil `getStoredOwnerIdAsync()` sebelum `ensureInitialized()`, (3) `RouteGenerator:64-72` membuka `EventDetailScreen` tanpa `EventStore`, (4) `notification_screen.dart` tidak menampilkan indikator visual `event_unavailable`. | `notification_repository.dart:67-104`, `route_generator.dart:64-72`, `notification_screen.dart:89-220`, `phase4_notifications_test.dart`. | VM lulus; perangkat native belum tuntas dan ada 3 celah kode minor (`TEMUAN-03`). | **PARTIAL** | Perbaiki 3 celah kode lalu buktikan cold-start tap di Android fisik. |
| **P4.3** | Tuntaskan acceptance jadwal dan rekonsiliasi pengingat H-7 native | `EventNotificationCoordinator` lulus seluruh skenario clock/dedup/cancel/logout di VM. Pada probe fisik API 36, alarm ditunda OEM (`power_pending`, bucket 40) sehingga background/terminated/reboot mandiri belum terbukti. | `event_notification_coordinator.dart`, `notification_service.dart`, `docs/phase4/KONTRAK_NOTIFIKASI_MODUL1_PHASE4.md`. | VM lulus; bukti native OEM gagal/tertunda (`TEMUAN-03`). | **PARTIAL** | Verifikasi perilaku dengan pengecualian baterai / dokumentasikan batasan OEM secara eksplisit pada uji perangkat. |
| **P4.4** | Picu notifikasi setelah perubahan status server terkonfirmasi | Kolom `schedule_version`, `status_version`, `status_changed_at` aktif; `ApiService._confirmedEvent` & `EventStore.refresh` memicu `onEventsConfirmed` hanya sesudah respons server sukses; retry status sama tidak menaikkan versi. | `eventController.js:243-249`, `migratePhase4.js`, `api_service.dart:632-638`, `event_notification_coordinator.dart:253-285`. | Lulus penuh di VM (`phase4_notifications_test.dart`) & historis HTTP/MySQL (`42/42`). | **DONE** | Tidak perlu implementasi ulang; cukup diulang pada E2E perangkat `P5.1`. |
| **P4-DoD** | Validasi DoD Phase 4 | Menunggu penyelesaian `P4.2` & `P4.3`. | Lihat P4.2–P4.3. | Belum terpenuhi. | **PARTIAL** | Tutup sesudah verifikasi perangkat Phase 4 selesai. |
| **P5.1** | Uji penerimaan Modul 1 dari Android ke API/DB uji | APK QA telah dibangun dan diverifikasi checksum-nya, namun pemasangan via ADB ditolak HP (`INSTALL_FAILED_USER_RESTRICTED`). Smoke UI end-to-end belum dimulai. | `docs/phase5/QA_ANDROID_INTEGRASI_PHASE5.md:69-88`, `docs/MASTER_VERIFICATION.json:37-43`. | Belum dijalankan di HP fisik (`TEMUAN-02`). | **NOT STARTED** *(Perangkat)* | Pasang APK QA manual dari `/sdcard/Download/spontan-phase5-qa.apk`, jalankan matriks QA penuh + dokumentasi bukti. |
| **P5.2** | Verifikasi kebutuhan, proposal, media, dan notifikasi dengan Dhyva | Suite HTTP/MySQL/media lokal (35/35 historis) dan VM (5/5) lulus untuk PDF privat & parent-first lock. Namun 13 file Modul 2/bersama berubah (`+870/-333` baris) + `/simulate-status` default `404` belum ditinjau dan disetujui Dhyva. | `git diff --stat HEAD`, `proposalDocumentRoutes.js`, `childMutation.js`, `proposalRoutes.js:15-18`. | Integrasi lokal ada, tetapi sign-off lintas modul Dhyva belum ada (`TEMUAN-07`). | **PARTIAL** / **BLOCKED** | Lakukan joint code review & uji regresi Modul 2 bersama Dhyva. |
| **P5.3** | Verifikasi matching, bookmark, dan tracking dengan Wanda | Adapter stub `SponsorRepository.remoteBookmarkFetcher` sudah disiapkan dan lulus tes VM. Branch `origin/progress1-wanda` (`00ac205`) belum memiliki backend maupun tabel `sponsor_tersimpan`. | `mobile/lib/repositories/sponsor_repository.dart:25-105`, `docs/MASTER_VERIFICATION.json:46-48`. | Terblokir dependensi backend Wanda (`TEMUAN-08`). | **BLOCKED** | Tunggu endpoint & schema `sponsor_tersimpan` dari Wanda, lalu sambungkan & uji refresh Profil/tracking. |
| **P5-DoD** | Validasi DoD Phase 5 | Menunggu `P5.1`, `P5.2`, dan `P5.3`. | Lihat P5.1–P5.3. | Belum terpenuhi. | **BLOCKED** | Tutup sesudah seluruh gate P5 selesai. |
| **P6.1** | Siapkan kandidat PR Modul 1 & bukti review sampai gate pengajuan | Draft PR, paket review, kontrak pemulihan, dan guard negatif signing sudah dibuat. **Namun** working tree masih kotor (`107` entri uncommitted termasuk 5 file churn CRLF/LF), positive release signing dengan keystore tim & backup/restore drill belum diuji, dan `P5.1`/`P5.2` belum tutup. | `docs/phase6/PAKET_REVIEW_MODUL1.md`, `DRAFT_PR_MODUL1.md`, `git status --short`. | Persiapan dokumen selesai, tetapi commit PR & verifikasi signing/restore belum dilakukan (`TEMUAN-09`, `TEMUAN-10`). | **PARTIAL** | Rapikan commit (`P6.0`), jalankan positive release signing & restore drill, lalu ajukan PR setelah gate P5 lulus. |
| **P6.2** | Serahkan kontrak & uji penerimaan TiDB setelah merge tim | Factory `databaseOptions.js` (TLS ≥ 1.2 + `verifyIdentity`) & checklist TiDB sudah tersedia. Cluster TiDB target, kredensial, handshake TLS nyata, uji pessimistic `READ COMMITTED`, dan full-flow cloud belum pernah dijalankan. | `backend/src/config/databaseOptions.js`, `docs/phase6/TIDB_RELEASE_GATE.md`. | Belum dimulai (`TEMUAN-10`). | **NOT STARTED** | Eksekusi bersama Dhyva & Wanda setelah merge final ke baseline tim. |
| **P6-DoD** | Validasi DoD Phase 6 | Menunggu `P6.1` dan `P6.2`. | Lihat P6.1–P6.2. | Belum terpenuhi. | **NOT STARTED** | Tutup pada gate pengajuan PR (P6.1) dan gate rilis TiDB (P6.2). |

---

## Bagian C – Analisis Detail Permasalahan dan Kebutuhan Perbaikan

Bagian ini menguraikan seluruh **10 temuan** yang benar-benar membutuhkan perbaikan teknis, pengujian perangkat, atau koordinasi tim berdasarkan bukti aktual.

---

### Temuan TEMUAN-01 – Kebijakan Retensi Hapus Event (`P3.3`/`P3.4`) Belum Dikunci dan `DELETE /api/events/:id` Meninggalkan File Poster Yatim (Orphan)

**1. Kondisi aktual**  
Saat ini `DELETE /api/events/:id` pada `eventController.js` mengunci baris `events` (`lockEvent`), memeriksa apakah terdapat proposal berstatus `pending` atau `accepted` (`checkProposalStatus` -> tolak `403`, atau `503` jika tabel `proposals` hilang), lalu menjalankan `DELETE FROM events WHERE id_event = ? AND id_pembuat = ?`. Foreign key `proposals_ibfk_1` pada MySQL masih disetel `ON DELETE CASCADE`. Fungsi `deleteEvent` tidak memanggil `enqueuePoster()` maupun `drainPosterCleanup()`.

**2. Kondisi yang seharusnya**  
Sesuai PRD §3.2 dan kontrak Phase 3 (`P3.3`–`P3.4`):
- Event dengan proposal `pending` atau `accepted` tetap wajib ditolak penghapusannya (`403`).
- Histori proposal `Rejected` dan terutama `Cancelled` (beserta `alasan_pembatalan`) harus mengikuti kebijakan retensi eksplisit yang disetujui Anggun, Dhyva, dan Wanda (apakah event diarsipkan / soft-delete atau histori dipisahkan agar tidak hilang ter-cascade).
- Setiap penghapusan event yang benar-benar menghapus baris event (termasuk event `Draft` tanpa proposal sekalipun) wajib menjadwalkan pembersihan file poster terkelola (`event-posters/<uuid>.<ext>`) melalui `event_poster_cleanup` setelah transaksi terkomit agar tidak ada file yatim di disk.

**3. Permasalahan yang ditemukan**  
1. **Orphan poster media:** Menghapus event yang memiliki poster unggahan lokal selalu meninggalkan berkas gambar yatim di `backend/uploads/event-posters/` karena `deleteEvent` tidak pernah memanggil `enqueuePoster(db, existing.poster_event)` dan `drainPosterCleanup()`.
2. **Penghapusan histori proposal oleh `ON DELETE CASCADE`:** Menghapus event yang memiliki proposal `Rejected` atau `Cancelled` otomatis menghapus seluruh riwayat dan alasan pembatalan di tabel `proposals`.
3. **Cleanup PDF belum durable:** Bila kebijakan tim kelak mengizinkan hard delete pada event berproposal `Draft`/`Rejected`, pembersihan file PDF masih best-effort sinkron (`removeProposalDocument`) tanpa antrean retry.

**4. Bukti temuan**  
- `backend/src/controllers/eventController.js:282-291` (`deleteEvent` — tidak ada pemanggilan `enqueuePoster` atau `drainPosterCleanup`, bandingkan dengan `updateEvent` baris 266–268 & 278).
- `backend/src/scripts/initDb.js:133` (`FOREIGN KEY (id_event) REFERENCES events(id_event) ON DELETE CASCADE`).
- `docs/phase6/LOCAL_SCHEMA_REVIEW.json:607-612` (`proposals_ibfk_1`, `DELETE_RULE: "CASCADE"`).
- `docs/phase3/KONTRAK_EVENT_POSTER_PHASE3.md:63-85` (tabel keputusan 9 skenario belum disetujui tim).

**5. Akar penyebab**  
Keputusan retensi `P3.3` ditunda menunggu persetujuan tiga pemilik modul, sehingga logika `deleteEvent` dibiarkan dalam bentuk hard-delete minimal tanpa memperluas pembersihan media maupun mengubah FK/arsip.

**6. Mengapa perlu diperbaiki**  
- **Sisi produk:** Histori pembatalan (`alasan_pembatalan`) dan penolakan sponsor adalah bagian penting dari pelacakan Modul 3 dan audit kegiatan mahasiswa; hilangnya histori secara diam-diam saat event dihapus memutus konsistensi data antarmodul.
- **Sisi teknis:** Poster yang tidak pernah dibersihkan saat `DELETE` akan terus menumpuk kapasitas penyimpanan server/cloud dan merusak audit konsistensi DB vs media pada saat backup/restore (`P6.1`–`P6.2`).

**7. Dampak apabila tidak diperbaiki**  
- Kehilangan permanen histori proposal `Rejected`/`Cancelled` dan `alasan_pembatalan` saat event dihapus.
- Kebocoran ruang disk akibat file poster yatim (orphan) pada setiap penghapusan event berposter.
- Gate `P3.3`, `P3.4`, dan audit migrasi media `P6.2` tetap terbuka dan memblokir rilis final.

**8. Solusi yang direkomendasikan**  
Pisahkan eksekusi menjadi dua langkah aman:
- **Langkah Cepat (Mandiri Anggun — Aman Tanpa Ubah FK):** Tambahkan `enqueuePoster(db, current.poster_event)` di dalam transaksi `deleteEvent` dan `await drainPosterCleanup()` setelah transaksi terkomit (tetap menjaga `isManagedPoster` sehingga URL eksternal tidak disentuh dan file masih dicek ulang referensinya oleh worker).
- **Langkah Keputusan Tim (`P3.3` — Perbandingan Alternatif):**
  - *Opsi A (Direkomendasikan — Soft Archive untuk Event Berhistori, Hard Delete untuk Event Tanpa Proposal):* Tambah kolom `archived_at DATETIME NULL` (atau status arsip) pada `events`. Event tanpa proposal (atau hanya `Draft` bila disepakati) di-hard delete + bersihkan poster/PDF; event yang memiliki histori `Rejected`/`Cancelled` di-arsipkan (`disposition: 'archived'`) sehingga FK `proposals` tetap utuh tanpa kehilangan histori, dan query daftar aktif memfilter `archived_at IS NULL`. **Kelebihan:** Nol risiko kehilangan histori, tidak melanggar FK, mudah direkonsiliasi di M2/M3. **Kekurangan:** Perlu filter `archived_at IS NULL` di endpoint daftar aktif & endpoint baca arsip/histori.
  - *Opsi B (Hard Delete + Ubah FK `proposals.id_event` ke `SET NULL` / Nullable):* Histori proposal tetap tersimpan dengan `event_name` snapshot. **Kekurangan:** Memerlukan perubahan DDL `id_event NULL` + perubahan model `ProposalModel` di Flutter Dhyva/Wanda (risiko regresi lebih tinggi).
  - *Opsi C (Blokir Hapus untuk Event Berhistori `Rejected`/`Cancelled` dengan `403`):* Paling sederhana secara kode, tetapi membatasi pengguna menghapus event lama yang proposalnya pernah ditolak/dibatalkan.

**9. Rencana perubahan**  
- Mandiri cepat: `backend/src/controllers/eventController.js` (`deleteEvent`), ditambah kasus uji pada `backend/src/scripts/testPhase3Events.js` dan `testPhase5Integration.js`.
- Pasca keputusan `P3.3`: `backend/src/scripts/initDb.js`, skrip migrasi baru aditif, `eventController.js`, `proposalController.js`, `event_reconciler.dart`, dan `docs/phase3/KONTRAK_EVENT_POSTER_PHASE3.md`.

**10. Dampak terhadap pekerjaan anggota tim**  
- Tambahan `enqueuePoster` pada `deleteEvent` **nol dampak** bagi Dhyva dan Wanda karena hanya memproses namespace `event-posters/` milik Modul 1.
- Perubahan kebijakan `P3.3` (Opsi A/B/C) berdampak langsung pada tabel `proposals` (Dhyva), layar tracking/histori (Wanda), dan cleanup PDF (`proposalDocumentUpload.js`), sehingga **wajib diputuskan bersama sebelum implementasi**.

**11. Kriteria keberhasilan**  
- Menghapus event berposter lokal otomatis menghapus file poster dari disk setelah commit (0 file yatim), sementara rollback gagal tetap mempertahankan file poster.
- Seluruh 9 baris tabel keputusan `P3.3` ditandatangani Anggun, Dhyva, dan Wanda, lalu terverifikasi pada uji integrasi HTTP/MySQL (`T3.5`–`T3.9`).

**12. Prioritas dan penanggung jawab**  
**Prioritas: P0 (Kritis — Gate Merge).**  
- Cleanup poster `deleteEvent`: **Anggun** (mandiri).  
- Keputusan & implementasi retensi `P3.3`/`P3.4`: **Koordinasi Anggun + Dhyva + Wanda**.

---

### Temuan TEMUAN-02 – Penerimaan End-to-End Android Fisik (`P2-DoD`, `P3.5`, `P5.1`) Belum Dieksekusi pada Kandidat APK Terbaru

**1. Kondisi aktual**  
Pengujian otomatis lokal (Flutter VM `103/103`, backend `test:modul1` `167/167`, `test:readiness` `7/7`, dan historis HTTP/MySQL) lulus, namun pengujian UI end-to-end pada perangkat fisik Android (`2602DPT53G`, API 36) untuk APK QA kandidat terbaru (`com.spontan.spontan.phase5qa`) belum dijalankan karena instalasi otomatis via ADB ditolak perangkat (`INSTALL_FAILED_USER_RESTRICTED`).

**2. Kondisi yang seharusnya**  
Sesuai Definition of Done Phase 2, Phase 3 (`P3.5`), dan Phase 5 (`P5.1`), seluruh alur kritis Modul 1 harus diverifikasi nyata dari perangkat Android ke Express + MySQL uji: registrasi/login dua akun (A/B), enkripsi Keystore nyata, izin & pengambilan foto kamera/galeri, CRUD event + ganti/lepas poster, restart aplikasi + persistensi SQLite v3, JWT expiry pada UI, dan skenario offline/reconnect.

**3. Permasalahan yang ditemukan**  
Belum ada bukti eksekusi nyata di HP fisik untuk kandidat terbaru. Pengujian Flutter VM memakai mock channel (`SharedPreferences`, `MockClient`, fake camera/notification), sehingga bug spesifik perangkat nyata (Android Keystore hardware-backed, scoped storage/MediaStore API 36, perilaku `image_picker` / kamera OEM, SQLite `sqflite` nyata, dan `adb reverse`) belum tervalidasi.

**4. Bukti temuan**  
- `docs/MASTER_VERIFICATION.json:37-43` (`"qa_installed": false`, `"full_acceptance": "not completed"`).
- `docs/phase5/QA_ANDROID_INTEGRASI_PHASE5.md:69-88` (seluruh 11 baris matriks penerimaan perangkat berstatus *Menunggu/Belum dijalankan*).
- `docs/MASTER_TASK_CHECKLIST.md:31, 49, 80, 91-95`.

**5. Akar penyebab**  
Pengaturan keamanan USB Install pada HP uji Xiaomi/OEM menolak perintah `adb install` otomatis (`INSTALL_FAILED_USER_RESTRICTED`), sehingga diperlukan pemasangan manual APK dari `/sdcard/Download/spontan-phase5-qa.apk` (atau mengaktifkan opsi *Install via USB* di Developer Options) oleh pengguna.

**6. Mengapa perlu diperbaiki**  
Menyatakan Modul 1 siap merge hanya berdasarkan Flutter VM test berisiko meloloskan crash runtime Android 16 (API 36), kegagalan izin kamera/galeri, atau kegagalan dekripsi Android Keystore saat aplikasi di-restart.

**7. Dampak apabila tidak diperbaiki**  
- Aplikasi berpotensi crash atau gagal login/upload poster saat didemokan atau diuji oleh dosen/tim di HP nyata.
- Gate `P2-DoD`, `P3.5`, dan `P5.1` tetap terbuka sehingga PR Modul 1 belum sah diajukan.

**8. Solusi yang direkomendasikan**  
1. Setelah perbaikan kode mandiri (`TEMUAN-03` s.d. `TEMUAN-06`) selesai, bangun ulang APK QA (`com.spontan.spontan.phase5qa`) dan APK utama debug (`com.spontan.spontan`).
2. Pasang APK QA di HP fisik (manual dari `Download/` atau aktifkan *Install via USB*), nyalakan MySQL Laragon, jalankan `node backend/src/scripts/phase5QaServer.js` + `adb reverse tcp:5059 tcp:5059`.
3. Eksekusi seluruh 10 skenario matriks QA (`T5.1-A` s.d. `T5.1-J`), rekam hasil HTTP/DB/SQLite tersanitasi dan screenshot di `.phase4-build/phase5-evidence/`, lalu perbarui `docs/phase5/QA_ANDROID_INTEGRASI_PHASE5.md`.

**9. Rencana perubahan**  
Tidak ada perubahan arsitektur fitur; hanya pembangunan ulang APK QA pasca-perbaikan dan pembaruan dokumen bukti `docs/phase5/QA_ANDROID_INTEGRASI_PHASE5.md` serta `docs/MASTER_VERIFICATION.json`.

**10. Dampak terhadap pekerjaan anggota tim**  
Nol dampak negatif; `phase5QaServer.js` menggunakan database terisolasi `spontan_phase5_android_test` dan package Android terpisah `com.spontan.spontan.phase5qa`, sehingga tidak menyentuh `spontan_db` maupun aplikasi utama tim.

**11. Kriteria keberhasilan**  
Seluruh skenario login A/B, kamera/galeri, CRUD + ganti/lepas poster, restart + SQLite, JWT expiry UI, dan offline/reconnect terbukti PASS di perangkat API 36 dengan bukti agregat DB dan tanpa kebocoran data/token.

**12. Prioritas dan penanggung jawab**  
**Prioritas: P0 (Kritis — Gate Pengajuan PR).** Penanggung jawab: **Anggun** (mandiri dengan perangkat uji).

---

### Temuan TEMUAN-03 – Delivery Notifikasi Native Android (`P4.2`/`P4.3`) Belum Tuntas pada OEM & Tiga Celah Kode pada Inisialisasi/Navigasi/UI Notifikasi

**1. Kondisi aktual**  
Logika jadwal H-7 (`EventNotificationCoordinator`), deduplikasi bisnis, dan persistensi SQLite v3 lulus penuh di Flutter VM (`phase4_notifications_test.dart`). Namun:
- Pada uji perangkat fisik API 36, alarm `inexactAllowWhileIdle` ditahan OEM (`power_pending`, app standby bucket=40), sementara cold-start tap native dan delivery offline/background/terminated/reboot mandiri belum terbukti.
- Pada kode `notification_repository.dart:77-85`, `getStoredOwnerIdAsync()` dipanggil sebelum `LocalDatabase.instance.ensureInitialized()`.
- Pada `route_generator.dart:64-72`, navigasi deep link notifikasi (`AppRoutes.eventDetail`) membuka `EventDetailScreen(eventId: id)` tanpa `EventStore`.
- Pada `notification_screen.dart:89-220`, flag `event_unavailable` yang disimpan oleh `EventReconciler.deleted()` tidak ditampilkan secara visual kepada pengguna.

**2. Kondisi yang seharusnya**  
- `NotificationRepository.initLocalStorage()` harus menginisialisasi `LocalDatabase` terlebih dahulu sebelum membaca `storedOwner` agar tidak pernah salah jatuh ke `_owner = 'demo'` saat dipanggil mandiri.
- Edit atau hapus event yang dibuka dari tap notifikasi tetap memperbarui daftar event aktif atau memicu sinkronisasi `EventStore` tanpa menunggu restart/resume.
- Item notifikasi yang event-nya sudah dihapus menampilkan penanda visual jelas (mis. label/muted state *"Event tidak tersedia"*).
- Cold-start notification tap terverifikasi nyata di perangkat Android, dan batasan delivery OEM (`power_pending` / Doze / autostart) diuji serta didokumentasikan jujur beserta opsi panduan izin baterai.

**3. Permasalahan yang ditemukan**  
1. **Race/order bug inisialisasi (`notification_repository.dart:77-85`):** Memanggil `getStoredOwnerIdAsync()` ketika `LocalDatabase.instance.isReady` masih `false` hanya terbantu secara kebetulan karena `KebutuhanRepository().initLocalStorage()` dipanggil satu baris lebih dulu di `main.dart:34`. Bila urutan startup berubah atau `NotificationRepository` diinisialisasi terpisah, seluruh notifikasi akun nyata tersaring hilang karena `_owner` menjadi `'demo'`.
2. **Desinkronisasi `EventStore` pasca-tap notifikasi (`route_generator.dart:64-72`):** `EventDetailScreen` yang dibuka lewat `navigatorKey.pushNamed(AppRoutes.eventDetail)` tidak menerima instance `EventStore` dari `MainNavigationScreen`, sehingga mutasi event dari jalur notifikasi tidak langsung merefleksikan perubahan pada tab Beranda/Daftar Event sampai resume berikutnya.
3. **Indikator `event_unavailable` hilang di UI (`notification_screen.dart:89-220`):** Data `event_unavailable: true` sudah dipersist ke SQLite v2/v3, tetapi UI kartu notifikasi belum menampilkannya.
4. **Bukti perangkat native `P4.2`/`P4.3` belum tertutup:** Cold-start tap dan delivery background/reboot belum terbukti di perangkat fisik.

**4. Bukti temuan**  
- `mobile/lib/repositories/notification_repository.dart:77-91` (`getStoredOwnerIdAsync()` di baris 77 sebelum `ensureInitialized()` di baris 85).
- `mobile/lib/routes/route_generator.dart:64-72` (`EventDetailScreen(eventId: id)` tanpa `events`).
- `mobile/lib/screens/notification_screen.dart:89-220` (tidak membaca `notif['event_unavailable']`).
- `docs/MASTER_TASK_CHECKLIST.md:63-76` dan `docs/phase4/KONTRAK_NOTIFIKASI_MODUL1_PHASE4.md`.

**5. Akar penyebab**  
- Penggabungan bertahap kode Phase 4 di atas `NotificationRepository` milik Dhyva meninggalkan urutan pemanggilan lama.
- `MainNavigationScreen` menyimpan `_events` sebagai field lokal state sehingga `RouteGenerator` global tidak memiliki akses ke store aktif.
- Restriksi penghemat baterai agresif pada ROM Android 16 (API 36) membatasi alarm inexact tanpa pengecualian baterai.

**6. Mengapa perlu diperbaiki**  
Menghilangkan ketergantungan tersembunyi pada urutan startup di `main.dart`, mencegah kebingungan pengguna ketika event yang sudah diedit/dihapus via notifikasi tampak tidak berubah di daftar event, memberi umpan balik visual jujur untuk event yang dihapus, serta menutup gate Phase 4 secara transparan.

**7. Dampak apabila tidak diperbaiki**  
- Refactor ringan urutan init di `main.dart` bisa diam-diam mengosongkan seluruh riwayat notifikasi pengguna.
- Pengguna yang mengedit/menghapus event dari tap notifikasi melihat data lama di tab Event/Beranda.
- Gate `P4.2` dan `P4.3` tetap terbuka.

**8. Solusi yang direkomendasikan**  
1. Di `notification_repository.dart`: panggil `LocalDatabase.instance.ensureInitialized()` (bila `prefs == null`) **sebelum** `getStoredOwnerIdAsync()`.
2. Sediakan referensi/callback sinkronisasi `EventStore` (atau `EventStore` sesi aktif yang didaftarkan oleh `MainNavigationScreen` dan dilepas saat `dispose`) agar `EventDetailScreen` yang dibuka lewat `RouteGenerator` tetap menyinkronkan mutasi `saved`/`deleted`.
3. Di `notification_screen.dart`: tampilkan badge/caption halus *"Event tidak tersedia"* ketika `notif['event_unavailable'] == true` (tetap pertahankan verifikasi server atau pesan aman saat diketuk).
4. Pada perangkat Android fisik: buktikan cold-start tap notifikasi lokal pada APK QA, lalu uji perilaku alarm saat baterai *Unrestricted* vs default OEM dan dokumentasikan batasan OEM secara jujur tanpa memalsukan klaim lulus.

**9. Rencana perubahan**  
- `mobile/lib/repositories/notification_repository.dart` (`initLocalStorage`).
- `mobile/lib/routes/route_generator.dart`, `mobile/lib/screens/main_navigation_screen.dart`, `mobile/lib/screens/event_detail_screen.dart` (opsional lewat registry ringan `EventStore`).
- `mobile/lib/screens/notification_screen.dart` (indikator `event_unavailable`).
- Tambahan unit/widget test pada `mobile/test/phase4_notifications_test.dart`.

**10. Dampak terhadap pekerjaan anggota tim**  
Menyentuh `notification_repository.dart` dan `notification_screen.dart` yang berbagi dengan Dhyva (Modul 2). Perubahan bersifat aditif dan non-breaking terhadap API publik `notifyProposalSubmitted`/`notifyProposalStatusChanged`; wajib dimasukkan dalam daftar review gabungan `P5.2` bersama Dhyva.

**11. Kriteria keberhasilan**  
- Tes unit memverifikasi `NotificationRepository.initLocalStorage()` standalone dengan SQLite siap tanpa memanggil `KebutuhanRepository` lebih dulu tetap memuat notifikasi milik `owner`.
- Tap notifikasi -> edit/hapus event -> kembali ke daftar event langsung menampilkan perubahan terbaru.
- Item dengan `event_unavailable == true` menampilkan penanda visual jelas.
- Cold-start tap dan hasil uji OEM terbaru terdokumentasi di `docs/phase4/KONTRAK_NOTIFIKASI_MODUL1_PHASE4.md`.

**12. Prioritas dan penanggung jawab**  
**Prioritas: P1 (Tinggi).** Penanggung jawab: **Anggun** (koordinasi review `NotificationRepository` & `NotificationScreen` dengan **Dhyva**).

---

### Temuan TEMUAN-04 – Celah Hardening Backend: Pool Starvation Saat Upload Poster pada `PUT /api/events/:id`, Log Error Mentah, `db.release()` Pasca-`destroy()`, dan Spoofing `X-Forwarded-For`

**1. Kondisi aktual**  
Audit baris per baris terhadap backend Modul 1 menemukan 4 celah teknis nyata:
1. `eventController.js:239-255` (`updateEvent`): memanggil `stagePoster(req.file)` **di dalam** `transaction(async (db) => ...)` **setelah** `lockEvent(db, userId, id)` menahan row lock `FOR UPDATE`. Padahal `stagePoster` melakukan disk I/O hingga 5 MiB **dan** memanggil `enqueuePoster(pool, ...)` menggunakan koneksi kedua dari `pool` (`connectionLimit: 10`).
2. `eventController.js:206, 227` dan `proposalDocumentUpload.js:78`: masih memanggil `console.error(..., error)` mentah alih-alih `logSafeServerError(scope, error)`.
3. `eventTransaction.js:25-38`: ketika `committing` gagal atau `rollback()` gagal, kode memanggil `db.destroy()`, namun blok `finally` pada baris 37 tetap memanggil `db.release()` pada koneksi yang telah dihancurkan.
4. `loginRateLimiter.js:41-46`: `resolveClientIp` selalu memprioritaskan header `req.headers['x-forwarded-for']` secara mentah tanpa memeriksa konfigurasi `trust proxy` Express.

**2. Kondisi yang seharusnya**  
- File staging (`stagePoster`) dijalankan **sebelum** membuka transaksi/row lock (seperti pola `createEvent` baris 201–209), atau memakai koneksi `db` hanya sesudah validasi ringan tanpa membuka koneksi pool kedua di dalam transaksi yang memegang lock.
- Seluruh error log backend menggunakan `logSafeServerError(...)` agar detail query SQL, parameter, email, atau path internal tidak tercetak ke stdout/stderr.
- `eventTransaction.js` tidak memanggil `db.release()` jika `db.destroy()` sudah dipanggil.
- `loginRateLimiter.js` menggunakan `req.ip` (yang otomatis menghormati konfigurasi `app.set('trust proxy', ...)` Express) dan tidak mempercayai header `X-Forwarded-For` mentah dari klien langsung.

**3. Permasalahan yang ditemukan**  
- **Risiko pool deadlock pada konkurensi:** Jika 10 request `PUT /api/events/:id` dengan foto poster masuk bersamaan (`connectionLimit: 10`), semua 10 koneksi pool sudah terpakai untuk `transaction()`, lalu seluruhnya memanggil `stagePoster` -> `enqueuePoster(pool, ...)` yang menunggu koneksi ke-11 dari pool yang sama -> **self-deadlock hingga timeout**.
- **Kebocoran informasi pada error log:** Objek `error` mentah dari `mysql2` mengandung `sql` dan `sqlMessage` (bisa berisi data input/email) sehingga melanggar kriteria acceptance `P2.1`.
- **Double-cleanup koneksi pool:** Memanggil `db.release()` setelah `db.destroy()` berisiko memicu error/warning pool internal `mysql2`.
- **Bypass rate limiter login:** Penyerang cukup mengirim header `X-Forwarded-For: <IP acak>` pada setiap request `POST /api/auth/login` untuk melewati batas IP/akun.

**4. Bukti temuan**  
- `backend/src/controllers/eventController.js:239-255` (`stagePoster(req.file)` di dalam `transaction` sesudah `lockEvent`), dan `backend/src/services/posterCleanup.js:30-33` (`await enqueuePoster(pool, reference, 3600)`).
- `backend/src/config/database.js:8` (`connectionLimit: 10`).
- `backend/src/controllers/eventController.js:206, 227` (`console.error('Gagal menyimpan foto poster event:', error)` & `console.error('Gagal menyimpan event:', error)`).
- `backend/src/middleware/proposalDocumentUpload.js:78` (`console.error('Gagal membersihkan dokumen proposal:', error)`).
- `backend/src/services/eventTransaction.js:25-38` (`db.destroy()` diikuti `finally { db.release(); }`).
- `backend/src/middleware/loginRateLimiter.js:41-46` (`const forwarded = String(req.headers['x-forwarded-for'] || '')`).

**5. Akar penyebab**  
Implementasi `updateEvent` meletakkan `stagePoster` setelah `checkProposalStatus` agar file tidak ditulis bila validasi/guard gagal, namun tidak menyadari bahwa `stagePoster` memakai koneksi `pool` terpisah di dalam transaksi aktif. Bagian logging lama dari pra-Phase 2 di `eventController.js` juga belum seluruhnya diganti ke `logSafeServerError`.

**6. Mengapa perlu diperbaiki**  
- Menjamin stabilitas server saat banyak mahasiswa mengunggah/mengedit poster bersamaan maupun saat berpindah ke TiDB Cloud (`P6.2`) yang memiliki latensi jaringan lebih tinggi.
- Memenuhi standar keamanan `P2.1` secara konsisten di seluruh controller dan middleware.

**7. Dampak apabila tidak diperbaiki**  
- Server dapat hang/timeout akibat kehabisan koneksi pool pada beban unggah poster bersamaan.
- Log produksi berpotensi membocorkan detail SQL/email saat error DB.
- Brute-force login dapat melewati pembatasan IP dengan memalsukan header `X-Forwarded-For`.

**8. Solusi yang direkomendasikan**  
1. **Untuk `updateEvent` (`eventController.js`):** Validasi cepat konflik `req.file && Object.hasOwn(req.body, 'poster_event')` di awal, lalu panggil `uploadedPoster = await stagePoster(req.file)` **sebelum** `transaction(...)` (persis seperti pola `createEvent`!). Bila `lockEvent`, `checkProposalStatus`, atau `normalizeInput` gagal/rollback, blok `catch` di baris 271–275 sudah otomatis memanggil `enqueuePoster(pool, uploadedPoster)` + `drainPosterCleanup()` sehingga file batal tetap bersih! *(Alternatif lain: pass `db` ke `stagePoster` tidak disarankan karena tetap menahan row lock MySQL selama disk I/O 5 MiB dan job pemulihan akan ikut hilang bila transaksi di-rollback sebelum crash).*
2. **Untuk logging:** Ganti `console.error(..., error)` di `eventController.js:206,227` dan `proposalDocumentUpload.js:78` dengan `logSafeServerError(...)`.
3. **Untuk `eventTransaction.js`:** Tambahkan flag `let destroyed = false;` setiap kali `db.destroy()` dipanggil, dan jalankan `if (!destroyed) db.release();` di blok `finally`.
4. **Untuk `loginRateLimiter.js`:** Gunakan `req.ip || req.socket?.remoteAddress || 'unknown'` dan dokumentasikan pengaturan `TRUST_PROXY` opsional di `server.js` untuk deployment di balik reverse proxy (selaras dengan `docs/phase6/TIDB_RELEASE_GATE.md:47`).

**9. Rencana perubahan**  
- `backend/src/controllers/eventController.js` (`createEvent`, `updateEvent`).
- `backend/src/services/eventTransaction.js` (`transaction`).
- `backend/src/middleware/loginRateLimiter.js` (`resolveClientIp`).
- `backend/src/middleware/proposalDocumentUpload.js` (`removeProposalDocument` — 1 baris log sanitasi).
- Tambahan test di `backend/src/scripts/testPhase2AccountSecurity.js` dan `testPhase3Events.js` (uji `X-Forwarded-For` spoofing, sanitasi log error, dan `updateEvent` gagal guard tetap membersihkan file staged).

**10. Dampak terhadap pekerjaan anggota tim**  
- `eventTransaction.js` dipakai juga oleh `childMutation.js` (Modul 2 Dhyva): perbaikan guard `if (!destroyed) db.release()` justru **meningkatkan stabilitas** transaksi Modul 2 tanpa mengubah kontrak fungsi/HTTP sedikit pun.
- Perubahan 1 baris log di `proposalDocumentUpload.js` tidak mengubah perilaku upload/hapus PDF Dhyva.

**11. Kriteria keberhasilan**  
- Tidak ada pemanggilan `stagePoster` atau `pool.query` terpisah di dalam transaksi `updateEvent` yang sedang menahan `FOR UPDATE`.
- Uji `X-Forwarded-For` acak pada `POST /api/auth/login` tetap terkena `429 Too Many Requests` sesuai batas.
- Seluruh `test:modul1`, `test:phase2`, `test:phase3`, `test:phase4`, `test:phase5`, dan `test:readiness` lulus 100%.

**12. Prioritas dan penanggung jawab**  
**Prioritas: P1 (Tinggi — Wajib Sebelum Merge).** Penanggung jawab: **Anggun** (informasikan perubahan 1 baris log `proposalDocumentUpload.js` ke **Dhyva**).

---

### Temuan TEMUAN-05 – Sisa Data Dummy pada Seksi "Rekomendasi Sponsor" di `HomeScreen`, Badge Status Event Selalu Hijau, dan Refresh `ProfileScreen` Tidak Memanggil `/api/auth/me`

**1. Kondisi aktual**  
- Pada `HomeScreen._buildRekomendasiSponsorSection()` (`home_screen.dart:614-675`), daftar 4 sponsor (`Shopee Indonesia`, `Bank Nagari`, `Indofood Sukses Makmur`, `Ruangguru`) beserta persentase kecocokan (`100%`, `85%`, `70%`, `75%`) dan keterangan (`"3 dari 3 kriteria terpenuhi"`) masih **hardcoded** di dalam kode UI, sama sekali tidak membaca event milik pengguna maupun `MatchingCalculator`.
- Pada `HomeScreen._buildEventCard()` (`home_screen.dart:563-591`), badge status event selalu berwarna hijau (`0xFFE6F4EA` / `0xFF137333`) baik untuk `Draft`, `Aktif`, maupun `Selesai`.
- Pada `ProfileScreen._handleRefreshProfile()` (`profile_screen.dart:58-66`), aksi pull-to-refresh hanya memanggil `AuthStorage.getUser()` (membaca cache lokal) dan tidak memanggil `ApiService.getMe()`. Selain itu baris 76 (`ProposalScreen(events: widget.events ?? EventStore())`) berpotensi membuat `EventStore` yang tidak pernah di-`dispose()` bila `ProfileScreen` dibuka tanpa parameter `events`.

**2. Kondisi yang seharusnya**  
Sesuai kontrak `P2.4` ("Angka dummy hilang dari alur pengguna") dan konsistensi antarmuka Modul 1:
- Beranda tidak boleh menampilkan persentase kecocokan palsu (`100% — 3 dari 3 kriteria terpenuhi`) yang tidak dihitung dari event pengguna. Jika pengguna belum memiliki event, tampilkan katalog sponsor tanpa skor palsu atau ajakan *"Buat event terlebih dahulu untuk melihat skor kecocokan sponsor"*. Jika pengguna memiliki event aktif/terbaru, hitung skor nyata dari `SponsorRepository` + `MatchingCalculator` (menggunakan event terbaru pengguna dan kebutuhan yang tersedia) atau tampilkan katalog bersih dengan navigasi ke detail event/sponsor.
- Badge status event pada Beranda membedakan warna secara semantik (`Draft` abu-abu/netral, `Aktif` hijau, `Selesai` biru/slate).
- Pull-to-refresh pada `ProfileScreen` menyegarkan profil dari `ApiService.getMe()` lalu menyimpannya ke `AuthStorage.saveUser(user)` (dengan fallback aman bila offline), dan `ProfileScreen` tidak membocorkan instance `EventStore` baru.

**3. Permasalahan yang ditemukan**  
1. Akun baru yang memiliki **0 event** tetap melihat klaim kecocokan `"100% — 3 dari 3 kriteria terpenuhi"` di Beranda (melanggar prinsip zero-dummy `P2.4` dan bisa disalahpahami saat validasi akhir/demo dosen).
2. Status `Draft` dan `Selesai` di kartu Beranda tampil hijau seolah `Aktif`.
3. Perubahan data profil di server tidak muncul saat pull-to-refresh di `ProfileScreen` sampai aplikasi di-restart.

**4. Bukti temuan**  
- `mobile/lib/screens/home_screen.dart:614-675` (list `final sponsors = [...]` dengan skor hardcoded `'100%'`, `'85%'`, `'70%'`, `'75%'`).
- `mobile/lib/screens/home_screen.dart:563-591` (warna badge status hardcoded `Color(0xFFE6F4EA)` & `Color(0xFF137333)`).
- `mobile/lib/screens/profile_screen.dart:58-79` (`AuthStorage.getUser()` tanpa `ApiService.getMe()`, dan `widget.events ?? EventStore()`).

**5. Akar penyebab**  
Saat `P2.4` dikerjakan, fokus pembersihan dummy diarahkan pada kartu *Proposal Aktif* (`home_screen.dart:215-362`) dan kartu *Profil*, sedangkan seksi bawah *Rekomendasi Sponsor* di `home_screen.dart` berasal dari mockup awal sebelum integrasi `MatchingCalculator` dan terlewat dibersihkan.

**6. Mengapa perlu diperbaiki**  
- Menghilangkan seluruh data dummy yang masih terlihat oleh pengguna pada layar pertama aplikasi (Beranda).
- Memastikan pengguna langsung mengenali perbedaan status `Draft`, `Aktif`, dan `Selesai` di Beranda.
- Menjamin pull-to-refresh Profil benar-benar melakukan sinkronisasi dengan server.

**7. Dampak apabila tidak diperbaiki**  
- Reviewer atau penguji yang masuk dengan akun baru (0 event) akan langsung menemukan angka kecocokan `100%` palsu di halaman Beranda, menggagalkan kriteria validasi akhir (*"tidak ada data dummy"*).
- Pengguna keliru mengira event `Draft` sudah berstatus `Aktif`.

**8. Solusi yang direkomendasikan**  
- **Untuk Seksi Rekomendasi Sponsor di `HomeScreen`:**
  - *Opsi A (Direkomendasikan):* Bungkus `_buildRekomendasiSponsorSection()` di dalam `ListenableBuilder(listenable: widget.events, ...)`. Ambil daftar sponsor dari `SponsorRepository.instance.getAll()` (master data Modul 3). Jika `widget.events.items.isNotEmpty`, pilih event prioritas (event `aktif` terbaru atau event pertama) dan hitung skor nyata menggunakan `MatchingCalculator.calculateMatch(...)` (dengan keterangan event rujukan, mis. *"Berdasarkan event: <Judul>"*). Jika `widget.events.items.isEmpty`, tampilkan katalog sponsor **tanpa badge persentase skor palsu** disertai catatan singkat *"Buat event untuk menghitung skor kecocokan otomatis"*.
  - *Opsi B (Minimalis):* Hapus angka persentase skor dari Beranda sepenuhnya dan jadikan seksi *Jelajah Katalog Sponsor* (skor hanya tampil di dalam `EventDetailScreen`). Opsi A lebih kaya nilai produk sekaligus 100% jujur dan konsisten dengan `MatchingCalculator` Modul 3.
- **Untuk Badge Status Beranda:** Buat helper warna status (`draft` -> amber/slate netral, `aktif` -> hijau, `selesai` -> biru/muted) agar selaras dengan `EventDetailScreen`.
- **Untuk `ProfileScreen`:** Panggil `ApiService.getMe()` saat pull-to-refresh (bungkus `try/catch` agar saat offline tetap mempertahankan user lokal tanpa crash dan cek `sessionEpoch` sebelum `saveUser`), dan kelola fallback `EventStore` di `State` agar di-`dispose()` jika dibuat lokal.

**9. Rencana perubahan**  
- `mobile/lib/screens/home_screen.dart` (`_buildEventCard`, `_buildRekomendasiSponsorSection`).
- `mobile/lib/screens/profile_screen.dart` (`_handleRefreshProfile`, `_openProposalHistory`, `dispose`).
- Tambahan widget test pada `mobile/test/phase2_account_security_profile_test.dart` (verifikasi akun 0 event tidak menampilkan skor dummy `100%` di Beranda; verifikasi refresh Profil memanggil `/api/auth/me`).

**10. Dampak terhadap pekerjaan anggota tim**  
- Menggunakan `SponsorRepository.instance` dan `MatchingCalculator` milik Wanda secara **read-only** tanpa mengubah file Modul 3 sedikit pun.
- Menjaga seluruh key widget test yang sudah ada (`home-proposal-summary-card`, `home-active-proposal-count`, `home-event-*`, `profile-user-*`).

**11. Kriteria keberhasilan**  
- Akun baru (0 event) tidak menampilkan angka persentase dummy (`100%`/`85%`/`70%`/`75%`) di `HomeScreen`.
- Akun yang memiliki event menampilkan skor hasil perhitungan nyata `MatchingCalculator` dan terbarui saat event berubah.
- Badge status `Draft`, `Aktif`, `Selesai` memiliki warna berbeda yang konsisten.
- Pull-to-refresh `ProfileScreen` memperbarui nama/NIM/prodi dari server.

**12. Prioritas dan penanggung jawab**  
**Prioritas: P1 (Tinggi — Wajib Sebelum Merge).** Penanggung jawab: **Anggun** (konfirmasi ringan tampilan katalog/skor Beranda dengan **Wanda**).

---

### Temuan TEMUAN-06 – `android:usesCleartextTraffic="true"` Aktif Global di Manifest Utama dan `ApiConstants` Belum Memiliki Konfigurasi URL Release (`--dart-define`)

**1. Kondisi aktual**  
- `mobile/android/app/src/main/AndroidManifest.xml:14` menyetel `android:usesCleartextTraffic="true"` secara global sehingga terbawa pula ke build `release`.
- `mobile/lib/core/constants/api_constants.dart:10-36, 84-114` masih memakai IP LAN developer hardcoded (`defaultLocalIp = '10.44.51.182'`), default `_activeBaseUrl = 'http://127.0.0.1:5000/api'`, dan belum menyediakan `String.fromEnvironment('SPONTAN_API_BASE_URL')` untuk menyuntikkan URL HTTPS produksi saat build release.

**2. Kondisi yang seharusnya**  
- Build `release` Android menolak cleartext HTTP di level OS (`usesCleartextTraffic="false"` atau `network_security_config.xml` khusus release), sedangkan build `debug` tetap mengizinkan HTTP lokal/LAN untuk pengujian Laragon.
- `ApiConstants` mendukung konfigurasi build-time `--dart-define=SPONTAN_API_BASE_URL=https://...` sebagai default utama di mode release, dan tidak menampilkan preset IP developer HTTP yang memang ditolak oleh `validateBaseUrl(..., isRelease: true)`.

**3. Permasalahan yang ditemukan**  
1. Kebijakan HTTPS nonlokal saat ini hanya ditegakkan di lapisan Dart (`ApiConstants.validateBaseUrl`), belum diperkuat oleh konfigurasi Android OS pada APK release.
2. Pada APK release, `ApiConstants.init()` akan tetap mencoba `http://127.0.0.1:5000/api` dan `http://10.44.51.182:5000/api` bila belum ada `SPONTAN_API_BASE_URL`, menyebabkan kegagalan koneksi awal di perangkat pengguna akhir.

**4. Bukti temuan**  
- `mobile/android/app/src/main/AndroidManifest.xml:14` (`android:usesCleartextTraffic="true"`).
- `mobile/lib/core/constants/api_constants.dart:10-36, 84-114` (`defaultLocalIp = '10.44.51.182'`, `candidatePresets`, `init()`).

**5. Akar penyebab**  
Konfigurasi jaringan awal dibuat untuk kemudahan pengujian lokal Wi-Fi/USB di tahap development dan belum dipisahkan antara manifest `main` (release) dan `debug`.

**6. Mengapa perlu diperbaiki**  
Menyelaraskan proteksi transport layer di level Android OS dengan kebijakan HTTPS `P2.1` sekaligus membuat build release APK (`P6.1`–`P6.2`) siap diarahkan ke domain backend HTTPS tim tanpa mengedit kode sumber.

**7. Dampak apabila tidak diperbaiki**  
- APK release mengizinkan trafik HTTP tidak terenkripsi di level OS Android (mis. dari `Image.network` URL eksternal atau plugin pihak ketiga).
- Build release gagal terhubung ke backend produksi secara otomatis tanpa input manual URL oleh pengguna.

**8. Solusi yang direkomendasikan**  
1. Pindahkan `android:usesCleartextTraffic="true"` dari `src/main/AndroidManifest.xml` ke `src/debug/AndroidManifest.xml` (dan `src/phase5Qa/AndroidManifest.xml` / `src/phase4Probe/AndroidManifest.xml`), lalu set `android:usesCleartextTraffic="false"` di `src/main/AndroidManifest.xml`.
2. Tambahkan `static const String configuredReleaseBaseUrl = String.fromEnvironment('SPONTAN_API_BASE_URL');` di `ApiConstants`. Di `init()`, bila `configuredReleaseBaseUrl` tidak kosong (atau `kReleaseMode`), prioritaskan URL HTTPS tersebut; sembunyikan preset HTTP LAN developer dari `candidatePresets` saat `kReleaseMode == true`.

**9. Rencana perubahan**  
- `mobile/android/app/src/main/AndroidManifest.xml`, `mobile/android/app/src/debug/AndroidManifest.xml` (pastikan manifest QA/probe tetap mengizinkan cleartext lokal).
- `mobile/lib/core/constants/api_constants.dart`.
- Tambahan unit test pada `mobile/test/phase2_account_security_profile_test.dart`.

**10. Dampak terhadap pekerjaan anggota tim**  
Tidak merusak pengujian lokal Dhyva dan Wanda karena build `flutter run` / `flutter build apk --debug` memakai `src/debug/AndroidManifest.xml` yang tetap mengizinkan HTTP `127.0.0.1` / `10.0.2.2` / LAN.

**11. Kriteria keberhasilan**  
- APK debug utama & APK QA tetap dapat berkomunikasi ke backend HTTP lokal (`127.0.0.1:5000` / `5059`).
- Manifest gabungan untuk build `release` memiliki `usesCleartextTraffic="false"`.
- `ApiConstants.validateBaseUrl` & `init()` mendukung `--dart-define=SPONTAN_API_BASE_URL=https://...` dan menyembunyikan preset HTTP LAN pada `isRelease: true`.

**12. Prioritas dan penanggung jawab**  
**Prioritas: P1 (Penting Sebelum Release / PR P6.1).** Penanggung jawab: **Anggun** (koordinasi domain HTTPS produksi bersama **Dhyva**).

---

### Temuan TEMUAN-07 – 13 File Bersama/Modul 2–3 Termodifikasi (`+870/-333` Baris) Belum Ditinjau & Disetujui Dhyva (`P5.2`)

**1. Kondisi aktual**  
Untuk menutup celah keamanan, concurrency race (`deleteEvent` vs `submitProposal`), privasi PDF proposal, dan migrasi SQLite v3, working tree lokal memodifikasi **13 file** yang berada di area Modul 2 (Dhyva) dan Modul 3 (Wanda) sebanyak `+870` penambahan dan `-333` penghapusan, ditambah file baru `childMutation.js`, `proposalDocumentRoutes.js`, dan `proposal_document_service.dart`. Selain itu, `proposalRoutes.js:15-18` menonaktifkan `PATCH /api/proposals/:id/simulate-status` secara default (`404`) kecuali `ENABLE_TEST_TOOLS=true`.

**2. Kondisi yang seharusnya**  
Seluruh perubahan pada file milik/bersama Dhyva (`kebutuhanController.js`, `proposalController.js`, `proposalDocumentUpload.js`, `proposalRoutes.js`, `local_database.dart`, `kebutuhan_repository.dart`, `proposal_repository.dart`, `notification_repository.dart`, `daftar_kebutuhan_screen.dart`, `form_kebutuhan_screen.dart`, `form_proposal_screen.dart`, `proposal_pdf_preview_screen.dart`, `proposal_screen.dart`) wajib direview dan disetujui langsung oleh Dhyva agar tidak mematahkan alur kerja maupun branch aktif Dhyva.

**3. Permasalahan yang ditemukan**  
1. Belum ada sign-off formal dari Dhyva atas perubahan 13 file bersama tersebut (`P5.2`).
2. `backend/.env` saat ini tidak memiliki `ENABLE_TEST_TOOLS=true`, sehingga bila Dhyva menguji endpoint `/simulate-status` secara manual (via Postman/curl) di lingkungan lokal, endpoint akan mengembalikan `404` tanpa penjelasan jika belum disosialisasikan.
3. Potensi konflik merge tinggi apabila Dhyva juga melakukan perubahan baru di branch `progress5-dhyva` atau `main` di atas `4e22637`.

**4. Bukti temuan**  
- Output `git diff --stat HEAD` pada sesi audit ini: `13 files changed, 870 insertions(+), 333 deletions(-)`.
- `backend/src/routes/proposalRoutes.js:15-18` (guard `isTestToolsEnabled()`).
- Output pemeriksaan kunci `backend/.env` (tidak ada key `ENABLE_TEST_TOOLS`).
- `docs/MASTER_VERIFICATION.json:50` (`"team_review": "not signed off"`).

**5. Akar penyebab**  
Pengamanan lintas modul (parent-first locking, PDF privat, isolasi owner SQLite v3) memang secara teknis tidak bisa diselesaikan hanya di file Modul 1 karena tabel `events`, `kebutuhan_sponsorship`, `proposals`, dan `LocalDatabase` dipakai bersama.

**6. Mengapa perlu diperbaiki**  
Menghindari konflik merge destruktif dan memastikan tidak ada perilaku internal Modul 2 (CRUD kebutuhan, upload/edit/submit/cancel proposal, pratinjau PDF, popup FCM proposal) yang terganggu oleh pengamanan Modul 1.

**7. Dampak apabila tidak diperbaiki**  
- Konflik merge besar saat penggabungan ke `main`.
- Regresi tak terdeteksi pada skenario demo Modul 2 milik Dhyva.
- Gate `P5.2` dan `P6.1` tidak dapat ditutup.

**8. Solusi yang direkomendasikan**  
Lakukan sesi review terstruktur bersama Dhyva menggunakan daftar 13 file terdampak dan panduan resolusi konflik di `docs/phase6/PAKET_REVIEW_MODUL1.md`, jalankan seluruh skenario manual & otomatis Modul 2 (termasuk verifikasi `ENABLE_TEST_TOOLS=true` bila diperlukan saat demo simulasi sponsor), lalu catat sign-off resmi pada `docs/phase5/QA_ANDROID_INTEGRASI_PHASE5.md`.

**9. Rencana perubahan**  
Tidak ada perubahan paksa sebelum diskusi dengan Dhyva; penyesuaian (jika ada masukan Dhyva) didokumentasikan dan dieksekusi pada Tahap B Prompt 6 (`P5.2`).

**10. Dampak terhadap pekerjaan anggota tim**  
Secara langsung melindungi pekerjaan Dhyva agar seluruh perbaikan keamanan & concurrency terintegrasi mulus dengan branch Dhyva.

**11. Kriteria keberhasilan**  
- Dhyva meninjau dan menyetujui perubahan pada 13 file bersama + SQLite v3 + kontrak PDF privat + kontrak `/simulate-status`.
- Seluruh tes regresi Modul 2 (`modul2_api_sync_test.dart`, `modul2_kebutuhan_test.dart`, `modul2_proposal_upload_test.dart`, `test:phase5`) lulus setelah resolusi konflik.

**12. Prioritas dan penanggung jawab**  
**Prioritas: P0 (Kritis — Gate Merge).** Penanggung jawab: **Anggun bersama Dhyva**.

---

### Temuan TEMUAN-08 – Backend Bookmark (`sponsor_tersimpan`) & Integrasi Tracking Gabungan Modul 3 (`P5.3`) Belum Tersedia dari Wanda

**1. Kondisi aktual**  
`SponsorRepository` di Flutter (`mobile/lib/repositories/sponsor_repository.dart`) menyimpan bookmark secara **in-memory** dengan adapter opsional `remoteBookmarkFetcher` yang masih `null` pada runtime aplikasi. Pemeriksaan terhadap branch remote terakhir Wanda (`origin/progress1-wanda`, SHA `00ac205323ffbeb39c1256a52a2cb81c91d96429`) tidak menemukan tabel maupun endpoint API `sponsor_tersimpan`.

**2. Kondisi yang seharusnya**  
Sesuai kontrak `P2.4` -> `P5.3`, daftar *Sponsor Sasaran Tersimpan* pada `ProfileScreen` dan `SavedSponsorsScreen` terhubung ke sumber data persisten per akun dari backend Modul 3 (Wanda), terbarui saat refresh/perubahan, dan tidak hilang saat aplikasi di-restart.

**3. Permasalahan yang ditemukan**  
- Pada aplikasi nyata, setiap bookmark yang disimpan oleh akun login akan **hilang setelah aplikasi ditutup/restart** karena belum ada backend/persistensi `sponsor_tersimpan`.
- Gate `P5.3` dan pengujian integrasi lintas Modul 1–3 (`T5.3`) belum dapat dilaksanakan.

**4. Bukti temuan**  
- `mobile/lib/repositories/sponsor_repository.dart:19-28, 63-105` (`_savedSponsors` in-memory, `remoteBookmarkFetcher` belum di-wire di `main.dart`/`ApiService`).
- `docs/MASTER_VERIFICATION.json:46-48` (`"bookmark_backend_found_in_checked_branch": false`).
- `docs/phase6/TIDB_RELEASE_GATE.md:12`.

**5. Akar penyebab**  
Pengembangan backend bookmark `sponsor_tersimpan` merupakan ruang lingkup tanggung jawab Modul 3 (Wanda) yang belum dipush ke repository utama tim.

**6. Mengapa perlu diperbaiki**  
Menjamin integrasi penuh antara Profil Modul 1 (`Sponsor Sasaran Tersimpan`), penghapusan event Modul 1 (pruning bookmark untuk event yang dihapus), dan fitur bookmark/catatan Modul 3.

**7. Dampak apabila tidak diperbaiki**  
Data bookmark pengguna hilang setiap kali aplikasi di-restart, dan angka *"Sponsor Sasaran Tersimpan"* pada Profil hanya mencerminkan sesi memori saat ini (bukan data persisten server).

**8. Solusi yang direkomendasikan**  
- **Jangan mengambil alih pembuatan backend Modul 3 tanpa persetujuan Wanda.**
- Pertahankan adapter `SponsorRepository.remoteBookmarkFetcher` + guard owner/visibility yang sudah teruji di VM (`T5.3` stub).
- Minta Wanda menyediakan kontrak endpoint & schema `sponsor_tersimpan` (`GET/POST/PUT/DELETE` ber-JWT per `id_user` + `id_event` + `id_sponsor` + `catatan`), lalu sambungkan implementasi klien HTTP di `ApiService` -> `SponsorRepository.remoteBookmarkFetcher` dan jalankan uji integrasi `P5.3`.

**9. Rencana perubahan**  
Pasca backend Wanda tersedia: tambah method HTTP bookmark di `mobile/lib/core/services/api_service.dart`, wire `SponsorRepository.instance.remoteBookmarkFetcher` pada bootstrap/sesi, dan jalankan tes integrasi nyata `T5.3`.

**10. Dampak terhadap pekerjaan anggota tim**  
Menghormati batas kepemilikan Modul 3 milik Wanda; kontrak adapter sudah dirancang agar Wanda tidak perlu mengubah logika isolasi sesi Modul 1.

**11. Kriteria keberhasilan**  
Bookmark & catatan akun A persisten melewati restart aplikasi, tidak terlihat oleh akun B, otomatis ter-prune ketika event dihapus/tidak tersedia, dan angka di `ProfileScreen` sinkron dengan backend Wanda.

**12. Prioritas dan penanggung jawab**  
**Prioritas: P1 (Blocked Eksternal).** Penanggung jawab: **Wanda** (penyedia API & schema `sponsor_tersimpan`), **Anggun** (integrasi klien & verifikasi `ProfileScreen`/`EventReconciler`).

---

### Temuan TEMUAN-09 – Working Tree Git Masih Berisi `107` Entri Uncommitted, Churn Line-Ending 5 File Registrant Generated, dan Branch `main` Lokal Tertinggal

**1. Kondisi aktual**  
- Branch aktif `phase1-modul1-baseline` berdiri di atas `4e22637`, namun seluruh pekerjaan Phase 1–6 menumpuk belum di-commit (`65` file modified + `42` file/folder untracked = `107` entri `git status`).
- Lima file plugin registrant generated (`mobile/linux/flutter/generated_plugin_registrant.cc`, `generated_plugins.cmake`, `mobile/macos/Flutter/GeneratedPluginRegistrant.swift`, `mobile/windows/flutter/generated_plugin_registrant.cc`, `generated_plugins.cmake`) tampil `M` di `git status`, padahal `git diff --ignore-cr-at-eol` membuktikan **0 perubahan konten** (murni churn CRLF/LF).
- Branch `main` lokal masih menunjuk commit lama `13016ce` (tertinggal 8 commit dari `origin/main` `4e22637`).

**2. Kondisi yang seharusnya**  
Sebelum mengajukan Pull Request (`P6.1`), seluruh perubahan Modul 1 tersusun dalam commit yang bersih, terkelompok secara logis (tanpa churn CRLF/LF dan tanpa artefak sementara/rahasia), serta disinkronkan terhadap `origin/main` terbaru.

**3. Permasalahan yang ditemukan**  
1. Tidak ada riwayat commit terpisah untuk Phase 2, Phase 3, Phase 4, Phase 5, dan dokumentasi; seluruhnya masih berada di working tree mentah sehingga berisiko hilang jika terjadi kesalahan Git dan sulit direview oleh tim.
2. Churn 5 file registrant lintas OS akan memicu konflik merge tidak perlu pada mesin reviewer.
3. Fingerprint/bukti pengujian pada PR harus merujuk pada **commit SHA bersih yang benar-benar diuji**, bukan working tree uncommitted.

**4. Bukti temuan**  
- `git status --short` (107 entri: 65 modified, 42 untracked).
- `git diff --ignore-cr-at-eol --stat HEAD -- mobile/linux/ mobile/macos/ mobile/windows/` (output kosong — 0 diff konten).
- `git branch -vv` (`main` di `13016ce [origin/main: behind 8]`, `phase1-modul1-baseline` di `4e22637`).

**5. Akar penyebab**  
Proses pengembangan dan audit sebelumnya sengaja menahan seluruh aksi tulis Git (`commit`/`push`/`merge`) sampai seluruh temuan diverifikasi.

**6. Mengapa perlu diperbaiki**  
PR yang bersih, bebas churn, dan terstruktur per kelompok logis mempercepat review Dhyva & Wanda, menurunkan risiko konflik merge, dan membuat bukti pengujian dapat ditelusuri ke commit SHA spesifik.

**7. Dampak apabila tidak diperbaiki**  
- Reviewer kesulitan membedakan perubahan inti Modul 1 dari file uji/dokumen/churn.
- Risiko konflik merge dan risiko kehilangan pekerjaan lokal karena belum ter-commit.

**8. Solusi yang direkomendasikan**  
Setelah seluruh perbaikan Tahap B (Prompt 1–5) selesai dan lulus pengujian:
1. Kembalikan 5 file generated registrant yang tidak memiliki diff konten (`git checkout -- ...`).
2. Pastikan tidak ada file `.env`, dump DB, media upload, keystore, atau folder sementara yang ikut ter-stage.
3. Susun commit terstruktur di branch fitur Modul 1 (mis. `feat(modul1): ...`, `fix(modul1): ...`, `test(modul1): ...`, `docs(modul1): ...`), fetch `origin/main` terbaru, dan catat commit SHA final pada paket review.

**9. Rencana perubahan**  
Aksi Git terkontrol pada Task baru **`P6.0`** (hanya dilakukan pada Tahap B setelah persetujuan pengguna).

**10. Dampak terhadap pekerjaan anggota tim**  
Memudahkan Dhyva & Wanda melakukan code review serta menghindari konflik pada file platform desktop yang tidak relevan.

**11. Kriteria keberhasilan**  
- `git status` bersih pada branch fitur kandidat PR.
- 0 file churn line-ending dan 0 file rahasia/sementara di dalam diff commit.
- Seluruh tes otomatis lulus ulang pada commit SHA final yang diajukan.

**12. Prioritas dan penanggung jawab**  
**Prioritas: P1 (Wajib Sebelum Pengajuan PR `P6.1`).** Penanggung jawab: **Anggun**.

---

### Temuan TEMUAN-10 – Positive Release Signing APK, Backup/Restore Drill, Uji Ulang MySQL Lokal, dan Gate TiDB Cloud (`P6.1`/`P6.2`) Belum Dijalankan

**1. Kondisi aktual**  
- Pengaman kode sudah tersedia dan lulus uji lokal (`test:readiness` **7/7**): `databaseOptions.js` mewajibkan `TLSv1.2+` + `rejectUnauthorized: true` + `verifyIdentity: true` untuk host nonlokal, `initDb.js` mematikan seed demo default, dan `build.gradle.kts` menolak `assembleRelease` tanpa keystore eksternal.
- **Namun:** (a) belum ada positive release signing dengan keystore tim maupun uji update APK bertanda tangan rilis; (b) belum ada uji backup/restore DB+media berpasangan; (c) pada audit sesi ini MySQL Laragon sedang mati (`ECONNREFUSED 127.0.0.1:3306`) sehingga 5 suite HTTP+MySQL lokal belum diulang pada sesi ini; (d) seluruh penerimaan cluster TiDB Cloud (`P6.2`) belum pernah dijalankan.

**2. Kondisi yang seharusnya**  
- Sebelum pengajuan PR final: seluruh 5 suite HTTP+MySQL lokal (`test:smoke-phase1`, `test:phase2`, `test:phase3`, `test:phase4`, `test:phase5`) wajib lulus ulang di atas MySQL Laragon aktif.
- Sebelum rilis produksi bersama tim: positive release signing menggunakan keystore tim, backup/restore drill DB+media, dan seluruh checklist `docs/phase6/TIDB_RELEASE_GATE.md` (TLS handshake nyata + uji negatif CA/hostname, pessimistic `READ COMMITTED`, DDL/FK, full-flow A/B) wajib lulus dan ditandatangani tim.

**3. Permasalahan yang ditemukan**  
Lulusnya unit test konfigurasi (`7/7`) tidak membuktikan kompatibilitas runtime nyata dengan cluster TiDB Cloud (mis. perbedaan pessimistic lock, gap locking, CA bundle cloud, dan performa jaringan) maupun keberhasilan instalasi APK release bertanda tangan keystore tim.

**4. Bukti temuan**  
- Hasil eksekusi read-only audit sesi ini: `connect ECONNREFUSED 127.0.0.1:3306` (Laragon MySQL nonaktif).
- `docs/MASTER_VERIFICATION.json:18, 49-51, 71-75`.
- `docs/phase6/TIDB_RELEASE_GATE.md:9-16, 100-114`.

**5. Akar penyebab**  
Keystore rilis tim dan cluster TiDB Cloud berada di bawah koordinasi tim/Dhyva pasca-merge final, sedangkan Laragon MySQL lokal belum dijalankan saat sesi audit ini berlangsung.

**6. Mengapa perlu diperbaiki**  
Menghindari kegagalan fatal saat cutover ke cloud (error TLS/CA, DDL/FK ditolak TiDB, konflik transaksi, atau kegagalan build/update APK release).

**7. Dampak apabila tidak diperbaiki**  
Aplikasi berisiko gagal dijalankan pada lingkungan staging/produksi TiDB meskipun seluruh tes Laragon lokal lulus.

**8. Solusi yang direkomendasikan**  
1. **Pra-PR (`P5.1` / `P6.1`):** Nyalakan MySQL Laragon dan jalankan ulang seluruh 5 suite HTTP+MySQL lokal + `flutter test` + `flutter analyze` pada kandidat pasca-perbaikan.
2. **Pra-Rilis (`P6.1` / `P6.2`):** Koordinasikan dengan Dhyva untuk (a) uji positive release signing dengan keystore tim via env vars `SPONTAN_KEYSTORE_PATH` dkk., (b) simulasi backup/restore DB+media, dan (c) eksekusi checklist `docs/phase6/TIDB_RELEASE_GATE.md` pada cluster TiDB staging setelah baseline tim ter-merge.

**9. Rencana perubahan**  
Pengisian bukti hasil aktual pada `docs/phase6/TIDB_RELEASE_GATE.md`, `docs/phase6/PAKET_REVIEW_MODUL1.md`, dan `docs/MASTER_VERIFICATION.json` (plus penyesuaian kode minor jika ditemukan ketidakcocokan TiDB nyata saat pengujian).

**10. Dampak terhadap pekerjaan anggota tim**  
Memerlukan kepemimpinan Dhyva untuk provisioning cluster TiDB, role migrasi vs runtime, dan verifikasi bersama Wanda + Anggun untuk full-flow cloud.

**11. Kriteria keberhasilan**  
Seluruh kolom *"Form hasil target"* pada `docs/phase6/TIDB_RELEASE_GATE.md` terisi bukti nyata berstatus PASS dan mendapat persetujuan Anggun, Dhyva, serta Wanda.

**12. Prioritas dan penanggung jawab**  
**Prioritas: P1 (Wajib Pra-Rilis; Pasca-Merge untuk P6.2).** Penanggung jawab: **Dhyva (Lead TiDB & Signing)** bersama **Anggun & Wanda**.

---

## Bagian D – Analisis Dampak dan Perlindungan Antarmodul

### 1. Inventaris Shared Components & Kontrak Data Bersama

| Komponen / Aset Bersama | Lokasi | Pemilik Utama | Pemakai Lintas Modul | Risiko Utama |
|---|---|---|---|---|
| **Auth & Session Layer** | `authMiddleware.js`, `runtimeConfig.js`, `auth_storage.dart`, `session_data.dart`, `api_service.dart` | Anggun (M1) | Dhyva (M2), Wanda (M3) | Kegagalan 401/epoch memutus request M2/M3; perubahan format `req.user` merusak ownership check. |
| **Transaksi & Locking DB** | `eventTransaction.js`, `childMutation.js` | Anggun (M1) + Dhyva (M2) | M1 (`events`), M2 (`kebutuhan`, `proposals`) | Urutan lock berbeda (child dulu vs parent dulu) memicu deadlock saat `DELETE event` vs `submit proposal`. |
| **Schema MySQL Bersama** | `initDb.js`, `migratePhase3.js`, `migratePhase4.js` (6 tabel, 5 FK) | Bersama (M1–M3) | M1 (`users`, `events`, `event_target_audiences`, `event_poster_cleanup`), M2 (`kebutuhan_sponsorship`, `proposals`), M3 (`proposals`, rencana `sponsor_tersimpan`) | Perubahan FK `proposals_ibfk_1` (`CASCADE` vs archive) berdampak langsung pada histori M2/M3. |
| **Media & Upload** | `eventPosterUpload.js`, `posterCleanup.js`, `proposalDocumentUpload.js`, `proposalDocumentRoutes.js`, `proposal_document_service.dart` | Anggun (Poster) & Dhyva (PDF) | M1 (poster event), M2/M3 (PDF proposal) | Cleanup keliru bisa menghapus file aktif; origin/auth header keliru bisa membocorkan JWT. |
| **SQLite Lokal & Notifikasi** | `local_database.dart` (v3), `notification_repository.dart`, `notification_service.dart`, `notification_screen.dart` | Dhyva (fondasi) + Anggun (H-7 & isolasi) | M1 (event H-7/status), M2 (proposal), M3 (tracking/cancel) | Downgrade versi SQLite merusak data lama; urutan init salah mengosongkan riwayat. |
| **Model & Navigasi** | `event_model.dart`, `user_model.dart`, `route_generator.dart`, `main_navigation_screen.dart`, `event_store.dart`, `event_reconciler.dart` | Anggun (M1) | M1, M2 (`EventDetailScreen`), M3 (`MatchingCalculator`, `SponsorRepository`) | Penghapusan/perubahan field JSON atau parameter route mematahkan navigasi antarmodul. |

### 2. Matriks Dampak Perbaikan dan Perlindungan Antarmodul

| ID Perbaikan | Rencana Perubahan | Modul Anggun (M1) | Modul Dhyva (M2) | Modul Wanda (M3) | Risiko Regresi | Strategi Pencegahan | Pengujian Wajib |
|---|---|---|---|---|---|---|---|
| **`TEMUAN-01` (Bagian 1 — Cepat)** | Tambah `enqueuePoster` + `drainPosterCleanup` pada `eventController.deleteEvent` | Bersihkan poster yatim saat event dihapus | Tidak menyentuh tabel/file PDF M2 | Tidak terdampak | Rendah (hanya namespace `event-posters/`) | Worker selalu memverifikasi referensi DB via koneksi baru & hanya menghapus prefix `event-posters/` | `test:phase3`, `test:phase5`, cek file disk sebelum/sesudah DELETE |
| **`TEMUAN-01` (Bagian 2 — P3.3)** | Implementasi kebijakan retensi `Rejected`/`Cancelled` (usulan: soft archive `archived_at` atau kesepakatan tim) | Filter event aktif, disposition `archived` vs `deleted` | Query `proposals` & `kebutuhan_sponsorship` tetap mempertahankan histori | Layar tracking & alasan pembatalan tetap terbaca | **Tinggi** (menyentuh FK/schema bersama) | **Jangan ubah FK/schema sebelum 3 pemilik modul menandatangani tabel keputusan P3.3**; buat migrasi aditif non-destruktif | `test:phase3`, `test:phase4`, `test:phase5`, regresi tracking M2/M3 |
| **`TEMUAN-03`** | Urutan `ensureInitialized()` di `NotificationRepository`, sinkronisasi `EventStore` pada rute notifikasi, badge `event_unavailable` di `NotificationScreen` | Tap notifikasi event sinkron ke daftar event & UX lebih jelas | Menjaga seluruh fungsi `notifyProposalSubmitted`/`StatusChanged` tetap utuh | Tidak terdampak | Sedang (menyentuh file bersama Dhyva) | Pertahankan seluruh signature publik `NotificationRepository`; koordinasi diff pada `P5.2` | `phase4_notifications_test.dart`, `modul2_api_sync_test.dart`, cold-start tap Android |
| **`TEMUAN-04`** | Pindahkan `stagePoster` keluar transaksi `updateEvent`, guard `destroyed` di `eventTransaction.js`, sanitasi log `eventController.js` & `proposalDocumentUpload.js`, `req.ip` di `loginRateLimiter.js` | Cegah pool deadlock saat edit poster & tutup celah log/rate limit | Stabilisasi koneksi transaksi `childMutation.js` & sanitasi log hapus PDF | Tidak terdampak | Rendah–Sedang (jalur transaksi bersama) | Pertahankan perilaku rollback, `COMMIT_UNCERTAIN` (503), dan kode HTTP `409/403/400`; uji konkurensi | `test:phase2`, `test:phase3`, `test:phase4`, `test:phase5`, `test:readiness` |
| **`TEMUAN-05`** | Ganti seksi dummy *Rekomendasi Sponsor* di `HomeScreen` dengan `MatchingCalculator` / state jujur; warna badge status; `ProfileScreen` refresh via `ApiService.getMe()` & fix lifecycle `EventStore` | Beranda & Profil 100% bebas dummy & sinkron server | Tidak terdampak (hanya memakai `ProposalRepository.currentItems` read-only) | Memakai `SponsorRepository` & `MatchingCalculator` secara **read-only** tanpa mengubah kode Wanda | Rendah | Jangan ubah rumus `MatchingCalculator` atau `SponsorRepository`; pertahankan seluruh `ValueKey` widget test | `phase2_account_security_profile_test.dart`, `modul3_matching_and_proposal_test.dart`, `widget_test.dart` |
| **`TEMUAN-06`** | Pindahkan `usesCleartextTraffic="true"` ke manifest debug/QA; tambah `--dart-define=SPONTAN_API_BASE_URL` di `ApiConstants` | Release APK aman HTTPS secara OS & siap diarahkan ke server produksi | Debug lokal Dhyva tetap bisa akses `http://127.0.0.1:5000` / LAN | Debug lokal Wanda tetap bisa akses HTTP lokal | Sedang (bila manifest debug terlewat, dev lokal gagal HTTP) | Uji eksplisit build APK debug utama, APK QA, dan manifest merged `release` | Build debug + QA APK, uji koneksi HTTP lokal di debug, cek `merged_manifest` release |
| **`TEMUAN-07`** | Review gabungan 13 file Modul 2/bersama & sosialisasi `ENABLE_TEST_TOOLS` bersama Dhyva | Menutup gate integrasi M1–M2 | Memastikan tidak ada regresi fitur internal M2 | Menjaga kompatibilitas model proposal M3 | Sedang–Tinggi jika konflik branch | Review diff 13 file bersama Dhyva sebelum merge; jangan reset versi SQLite v3 | Seluruh suite M2 (`modul2_*_test.dart`), `test:phase5`, smoke UI proposal + PDF |
| **`TEMUAN-08`** | Wiring `SponsorRepository.remoteBookmarkFetcher` ke backend `sponsor_tersimpan` Wanda (setelah tersedia) | Angka *Sponsor Sasaran* di Profil & pruning hapus event persisten | Tidak terdampak | Mengaktifkan persistensi penuh Modul 3 | Sedang (bergantung kontrak API Wanda) | Pertahankan guard owner & `EventCacheScope.isVisible`; jangan buat backend M3 sepihak tanpa Wanda | `phase5_integration_contract_test.dart`, uji E2E bookmark A/B + restart |

### 3. Pemilahan Asal Masalah Lintas Modul
1. **Masalah murni di dalam Modul 1 (tanggung jawab langsung Anggun):** `TEMUAN-01` (bagian orphan poster pada `deleteEvent`), `TEMUAN-02`, `TEMUAN-04` (kecuali 1 baris log PDF), `TEMUAN-05`, `TEMUAN-06`, `TEMUAN-09`.
2. **Masalah integrasi lintas modul (butuh koordinasi Modul 1 + Modul 2/3):** `TEMUAN-01` (bagian kebijakan retensi `P3.3`), `TEMUAN-03` (urutan init `NotificationRepository` & UI `NotificationScreen`), `TEMUAN-07` (review 13 file bersama Dhyva), `TEMUAN-10` (signing & TiDB gate bersama Dhyva/Wanda).
3. **Keterbatasan yang berasal dari modul anggota tim lain (bukan kesalahan Modul 1, jangan diambil alih sepihak):** `TEMUAN-08` (backend & tabel `sponsor_tersimpan` belum tersedia di branch Wanda `progress1-wanda`), serta penyediaan cluster TiDB & keystore rilis tim (lead Dhyva).
4. **Potensi regresi yang wajib dicegah saat rekomendasi diterapkan:**
   - Memindahkan `usesCleartextTraffic="true"` keluar dari `src/main/AndroidManifest.xml` tanpa menambahkannya ke `src/debug/AndroidManifest.xml` dan `src/phase5Qa/AndroidManifest.xml` akan memutus koneksi HTTP lokal saat development/QA.
   - Mengubah urutan init atau struktur penyimpanan `NotificationRepository` tidak boleh merusak notifikasi proposal Modul 2 yang tidak memiliki `event_id`.
   - Mengubah seksi *Rekomendasi Sponsor* di `HomeScreen` tidak boleh memicu request jaringan tambahan tak terkontrol di dalam `build()` atau mematahkan tes widget `HomeScreen`.

---

## Bagian E – Master Task Checklist Terbaru

Susunan checklist mempertahankan seluruh ID Phase 1–6 dan ID Task `P1.1`–`P6.2` agar keterlacakan 100% terjaga, dengan **2 penyesuaian berbasis hasil audit**:
- Menambahkan **`P2.5`** untuk menampung 4 celah hardening keamanan/konfigurasi release yang baru ditemukan (`TEMUAN-04`, `TEMUAN-06`) agar tidak mengaburkan status `P2.1`.
- Menambahkan **`P6.0`** untuk merapikan working tree Git (`107` entri uncommitted + churn 5 file registrant generated — `TEMUAN-09`) sebelum pengajuan PR `P6.1`.

### Phase 1 – Baseline Gabungan dan Kontrak Uji *(SELESAI — TIDAK PERLU DIULANG)*

**Tujuan Phase**  
Menetapkan satu baseline Git, lingkungan toolchain, kontrak aturan Modul 1, dan fixture validasi otomatis yang dapat direproduksi tim.

**Task Checklist**
- [x] `P1.1` – Tetapkan baseline gabungan yang dapat diulang (`phase1-modul1-baseline` di atas `4e22637`).
- [x] `P1.2` – Kunci kontrak produk Modul 1 (`DEC-M1-01` s.d. `DEC-M1-09`).
- [x] `P1.3` – Stabilkan fixture multi-clock dan jalur tes validasi Modul 1 (`167/167` lulus pada audit ini).
- [x] `P1-DoD` – Validasi Definition of Done Phase 1.

**Dependensi:** Tidak ada (sudah terpenuhi).  
**Risiko:** Tidak ada selama perubahan baru tidak merusak guard fixture lokal.  
**Definition of Done:** Baseline, kontrak, dan validator multi-clock lulus (sudah terpenuhi).  
**Output yang Diharapkan:** Manifest & kontrak Phase 1 (sudah tersedia di `docs/phase1/`).

---

### Phase 2 – Akun, Keamanan, Profil, dan Pembersihan UI Beranda

**Tujuan Phase**  
Menutup celah hardening keamanan/release yang tersisa, membersihkan sisa data dummy pada `HomeScreen`, menyinkronkan refresh `ProfileScreen` ke server, dan menyiapkan verifikasi Android.

**Task Checklist**
- [x] `P2.1` – Tutup akses debug lintas akun dan amankan konfigurasi inti auth.
- [x] `P2.2` – Lengkapi alur registrasi sesuai kontrak identitas (`nim`, `program_studi`, `confirm_password`, kompatibilitas legacy).
- [x] `P2.3` – Serialkan pemulihan sesi, logout (marker persisten + Keystore), dan isolasi cache antar akun.
- [ ] `P2.4` – Bersihkan sisa data dummy seksi *Rekomendasi Sponsor* di `HomeScreen`, bedakan warna badge status event Beranda, dan sambungkan pull-to-refresh `ProfileScreen` ke `ApiService.getMe()` + perbaiki lifecycle `EventStore` (`TEMUAN-05`).
- [ ] `P2.5` *(Baru Hasil Audit)* – Tutup celah hardening: sanitasi log error (`eventController.js`, `proposalDocumentUpload.js`), proteksi `X-Forwarded-For` (`loginRateLimiter.js`), batasi `usesCleartextTraffic="true"` khusus debug/QA, dan tambah dukungan `--dart-define=SPONTAN_API_BASE_URL` di `ApiConstants` (`TEMUAN-04`, `TEMUAN-06`).
- [ ] `P2-DoD` – Validasi DoD Phase 2 pada perangkat Android fisik kandidat terbaru (`TEMUAN-02`).

**Dependensi:** Phase 1 (selesai). `P2-DoD` dieksekusi bersama QA perangkat pada Phase 5 (`P5.1`).  
**Risiko:** Pembatasan `usesCleartextTraffic` bisa memutus koneksi HTTP debug bila tidak dipasang di manifest `debug`/`phase5Qa`. Perubahan `HomeScreen` tidak boleh mengubah `MatchingCalculator` milik Wanda.  
**Definition of Done:** Nol data dummy di Beranda/Profil; `usesCleartextTraffic="false"` pada manifest release & HTTP debug tetap lancar; log error bebas detail SQL/email; spoofing `X-Forwarded-For` gagal melewati rate limiter; seluruh tes Flutter & backend Phase 2 lulus.  
**Output yang Diharapkan:** UI Beranda/Profil 100% berbasis data aktual, konfigurasi release siap HTTPS, dan lapisan keamanan auth bersih dari temuan audit.

---

### Phase 3 – Kontrak Event, Poster, Transaksi, dan Integritas Penghapusan

**Tujuan Phase**  
Menghilangkan risiko pool starvation pada edit poster, memastikan tidak ada file poster yatim saat `DELETE /api/events/:id`, mengunci kebijakan retensi `P3.3` bersama tim, dan membuktikan rekonsiliasi di perangkat.

**Task Checklist**
- [x] `P3.1` – Selaraskan kontrak CRUD, kalender `Asia/Jakarta`, status manual `draft -> aktif -> selesai`, dan refresh matching.
- [ ] `P3.2` – Perbaiki arsitektur staging poster pada `updateEvent` (pindahkan `stagePoster` keluar dari row lock transaksi) dan perbaiki `db.release()` setelah `db.destroy()` di `eventTransaction.js` (`TEMUAN-04`).
- [ ] `P3.3` – Kunci tabel keputusan hapus & retensi berdasarkan status proposal (`Rejected`/`Cancelled`/non-draft) bersama **Anggun, Dhyva, dan Wanda** (`TEMUAN-01`).
- [ ] `P3.4` – Tambahkan `enqueuePoster` + `drainPosterCleanup` pada `deleteEvent` (mandiri cepat), lalu terapkan revisi FK/arsip/cleanup PDF sesuai keputusan final `P3.3` (`TEMUAN-01`).
- [ ] `P3.5` – Buktikan rekonsiliasi event dan data turunan (kebutuhan, proposal, bookmark, notifikasi) secara end-to-end pada perangkat Android nyata (`TEMUAN-02`).
- [ ] `P3-DoD` – Validasi DoD Phase 3 (lulus seluruh uji transaksi/cleanup/retensi pada MySQL Laragon & Android).

**Dependensi:** `P3.2` dan cleanup poster cepat `P3.4` dapat dikerjakan mandiri segera; bagian revisi FK/arsip `P3.4` bergantung penuh pada keputusan tim `P3.3`; `P3.5` bergantung pada pemasangan APK QA di perangkat (`P5.1`).  
**Risiko:** Perubahan FK/arsip pada `P3.4` berdampak langsung pada query `proposals` (Dhyva) dan layar tracking (Wanda).  
**Definition of Done:** Edit poster tidak memegang DB lock saat disk I/O; hapus event tidak menyisakan poster yatim; seluruh 9 kasus tabel keputusan `P3.3` disetujui tim dan terverifikasi otomatis; rekonsiliasi terbukti di HP nyata.  
**Output yang Diharapkan:** Kontrak transaksi event/poster tahan beban tinggi, nol orphan media saat DELETE, dan kebijakan retensi histori terintegrasi lintas modul.

---

### Phase 4 – Notifikasi Modul 1 & Stabilitas Integrasi Lokal

**Tujuan Phase**  
Menutup 3 celah kode pada inisialisasi/navigasi/tampilan notifikasi dan menyelesaikan pembuktian perangkat native (cold-start tap & uji perilaku OEM) untuk pengingat H-7 dan status event.

**Task Checklist**
- [x] `P4.1` – Tetapkan kontrak delivery (jadwal lokal Android + REST, H-7 09.00 WIB, Draft/Aktif, catch-up sekali).
- [x] `P4.4` – Picu notifikasi setelah perubahan status server terkonfirmasi (`schedule_version`, `status_version`, `status_changed_at`).
- [ ] `P4.2` – Perbaiki urutan `ensureInitialized()` di `NotificationRepository.initLocalStorage()`, sinkronkan `EventStore` saat membuka `EventDetailScreen` dari tap notifikasi, tampilkan penanda visual `event_unavailable` di `NotificationScreen`, dan buktikan cold-start tap native di perangkat Android (`TEMUAN-03`).
- [ ] `P4.3` – Buktikan perilaku jadwal & rekonsiliasi H-7 pada perangkat Android (termasuk dokumentasi jujur uji mode baterai *Unrestricted* vs default OEM `power_pending`) (`TEMUAN-03`).
- [ ] `P4-DoD` – Validasi DoD Phase 4.

**Dependensi:** Phase 2 & 3 (untuk alur event/sesi stabil). Pembuktian native `P4.2`/`P4.3` dilakukan bersama sesi perangkat Android `P5.1`.  
**Risiko:** Menyentuh `NotificationRepository` & `NotificationScreen` milik bersama Dhyva — wajib menjaga kompatibilitas penuh notifikasi proposal Modul 2.  
**Definition of Done:** Seluruh 3 perbaikan kode lulus tes unit/widget baru; cold-start tap native terbukti di perangkat fisik; hasil & batasan OEM terdokumentasi objektif tanpa klaim palsu.  
**Output yang Diharapkan:** Pipeline notifikasi Modul 1 tangguh terhadap urutan startup, sinkron dengan `EventStore`, informatif pada event terhapus, dan terverifikasi di Android.

---

### Phase 5 – QA Android Fisik dan Integrasi Antarmodul

**Tujuan Phase**  
Membuktikan seluruh fungsionalitas Modul 1 secara end-to-end pada perangkat Android fisik, mengesahkan 13 file bersama dengan Dhyva, dan mengintegrasikan backend bookmark nyata dengan Wanda.

**Task Checklist**
- [ ] `P5.1` – Bangun ulang APK QA pasca-perbaikan, pasang di HP fisik Android 16 (API 36), jalankan ulang 5 suite backend MySQL Laragon + seluruh matriks QA UI Android (login A/B, kamera/galeri, CRUD + poster, restart + SQLite, JWT expiry UI, offline/reconnect) (`TEMUAN-02`, `TEMUAN-10`).
- [ ] `P5.2` – Lakukan review gabungan & verifikasi regresi 13 file bersama/Modul 2 (kebutuhan, proposal, PDF privat, transaksi parent-first, SQLite v3, notifikasi, `/simulate-status`) bersama **Dhyva** (`TEMUAN-07`).
- [ ] `P5.3` – Sambungkan `SponsorRepository.remoteBookmarkFetcher` ke backend `sponsor_tersimpan` dan verifikasi matching/bookmark/tracking gabungan bersama **Wanda** (`TEMUAN-08`).
- [ ] `P5-DoD` – Validasi DoD Phase 5 (sign-off tiga pemilik modul pada skenario terintegrasi).

**Dependensi:** `P5.1` membutuhkan selesai perbaikan kode mandiri (`P2.4`, `P2.5`, `P3.2`, `P3.4` bagian poster, `P4.2` bagian kode) + MySQL Laragon aktif + HP uji. `P5.2` membutuhkan ketersediaan Dhyva. `P5.3` terblokir sampai backend bookmark Wanda tersedia.  
**Risiko:** Ditemukan bug spesifik API 36 (kamera/Keystore/izin) atau konflik branch dengan Dhyva/Wanda.  
**Definition of Done:** Matriks QA Android lulus lengkap dengan bukti tersanitasi; Dhyva menandatangani review 13 file Modul 2; Wanda menandatangani integrasi bookmark/tracking; seluruh 5 suite HTTP+MySQL lokal lulus ulang.  
**Output yang Diharapkan:** Laporan QA Android & integrasi lintas modul yang tervalidasi nyata.

---

### Phase 6 – Rapikan Git/PR, Release Signing, dan Serah Terima TiDB

**Tujuan Phase**  
Menghasilkan PR Modul 1 yang bersih dan dapat direproduksi, membuktikan positive release signing & backup/restore drill, lalu mengeksekusi penerimaan cluster TiDB Cloud pasca-merge tim.

**Task Checklist**
- [ ] `P6.0` *(Baru Hasil Audit)* – Bersihkan working tree Git: buang churn CRLF/LF 5 file registrant generated, pastikan nol file rahasia/sementara, susun commit bersih terstruktur, dan sinkronkan terhadap `origin/main` terbaru (`TEMUAN-09`).
- [ ] `P6.1` – Finalisasi paket PR Modul 1 dari commit SHA bersih, lakukan positive release signing dengan keystore tim, uji backup/restore DB+media berpasangan, dan ajukan PR setelah gate Phase 5 disetujui (`TEMUAN-09`, `TEMUAN-10`).
- [ ] `P6.2` – Eksekusi serah terima & uji penerimaan cluster TiDB Cloud (`TLSv1.2+` positif + negatif CA/hostname, pessimistic `READ COMMITTED`, DDL/FK, full-flow A/B) bersama **Dhyva (Lead)** dan **Wanda** setelah merge final (`TEMUAN-10`).
- [ ] `P6-DoD` – Validasi DoD Phase 6 (gate pengajuan PR untuk `P6.1` dan gate rilis cloud untuk `P6.2`).

**Dependensi:** `P6.0` & `P6.1` bergantung pada penutupan Phase 2–5 (`P5.1`–`P5.2` wajib; `P3.3`/`P5.3` sesuai kesepakatan gate tim). `P6.2` bergantung pada merge final ke baseline tim dan ketersediaan cluster TiDB Dhyva.  
**Risiko:** Konflik merge lintas branch, ketidaksesuaian perilaku TiDB vs MySQL 8.4, atau kegagalan upgrade APK release bila signing key berbeda.  
**Definition of Done:** Working tree bersih, PR ter-merge tanpa regresi, release APK bertanda tangan tim teruji, backup/restore teruji, dan seluruh tabel `TIDB_RELEASE_GATE.md` berstatus PASS dengan persetujuan tiga anggota tim.  
**Output yang Diharapkan:** Kandidat rilis SPONTAN siap produksi di atas TiDB Cloud.

---

## Bagian F – Rencana Pengujian

### 1. Ringkasan Status Pengujian pada Sesi Audit Ini (10 Desember 2026)

| Kelompok Pengujian | Perintah / Target | Status Eksekusi Audit Ini | Hasil Aktual | Catatan Keterbatasan |
|---|---|---|---|---|
| **Static Analysis Flutter** | `cd mobile; flutter analyze --no-pub` | **DIJALANKAN (Audit Ini)** | **PASS** — `No issues found! (139.7s)` | Seluruh source & 16 file test bersih. |
| **Flutter Unit & Widget VM** | `cd mobile; flutter test --no-pub --concurrency=1` | **DIJALANKAN (Audit Ini)** | **PASS** — **103/103 lulus (1m15s)** | Lingkungan VM (mock channel/HTTP), bukan Android fisik. |
| **Backend Validasi Murni** | `cd backend; npm run test:modul1` | **DIJALANKAN (Audit Ini)** | **PASS** — **167/167 lulus** | Tanpa koneksi MySQL; mencakup 5 clock kalender. |
| **Backend Security Readiness** | `cd backend; npm run test:readiness` | **DIJALANKAN (Audit Ini)** | **PASS** — **7/7 lulus** | Uji konfigurasi TLS/seed/DDL/fixture lokal, bukan cluster TiDB nyata. |
| **Backend HTTP + MySQL Lokal (5 Suite)** | `test:smoke-phase1`, `test:phase2`, `test:phase3`, `test:phase4`, `test:phase5` | **TIDAK DIJALANKAN (Audit Ini)** | **UNVERIFIED (Sesi Ini)** — *MySQL Laragon `ECONNREFUSED 127.0.0.1:3306`* | Memiliki bukti historis 9 Des 2026 (`18/18`, `15/15`, `36/36`, `42/42`, `35/35`) di `MASTER_VERIFICATION.json`; **wajib dijalankan ulang di Tahap B saat Laragon aktif**. |
| **Android Fisik E2E, OEM Notifikasi, Wanda Bookmark, Signing Positif, TiDB** | APK QA API 36, Backend Wanda, Keystore Tim, TiDB Cloud | **BELUM DIJALANKAN** | **NOT RUN** | Menjadi fokus pengujian wajib Tahap B. |

### 2. Matriks Rencana Pengujian Pasca-Implementasi (Tahap B)

| ID Test | Modul | Fitur | Skenario Pengujian | Expected Result | Jenis Pengujian | Prioritas |
|---|---|---|---|---|---|---|
| **T-NEW-01** | M1 + M3 (Read-only) | Beranda *Rekomendasi Sponsor* (`TEMUAN-05`) | Buka `HomeScreen` dengan akun baru (0 event), lalu tambahkan 1 event dan buka ulang Beranda | Akun 0 event tidak menampilkan persentase dummy (`100%`/`85%`); akun dengan event menampilkan skor hasil `MatchingCalculator` yang akurat & berubah saat kategori/audiens diedit | Widget / Unit Test | P1 |
| **T-NEW-02** | M1 | Warna Badge Status & Refresh Profil (`TEMUAN-05`) | Render kartu event `draft`, `aktif`, `selesai` di `HomeScreen`; lakukan pull-to-refresh di `ProfileScreen` saat data user di server berubah | Setiap status memiliki warna badge berbeda; `ProfileScreen` memanggil `GET /api/auth/me` dan memperbarui UI + `AuthStorage` tanpa restart; tidak ada kebocoran `EventStore` | Widget / Integration Test | P1 |
| **T-NEW-03** | M1 | Keamanan Log Error & Rate Limiter (`TEMUAN-04`) | Picu error DB pada `createEvent`/`updateEvent`/`removeProposalDocument`; kirim >8 login salah dengan header `X-Forwarded-For` berbeda-beda tanpa `trust proxy` | Stderr hanya mencatat scope & kode error (tanpa email/JWT/SQL mentah); request ke-9 tetap ditolak `429 Too Many Requests` | Security / API Test | P1 |
| **T-NEW-04** | M1 | Upload Poster `PUT /api/events/:id` & Pool Concurrency (`TEMUAN-04`) | Jalankan ≥12 request `PUT /api/events/:id` dengan foto poster bersamaan + uji kasus rollback/guard `403` saat ganti poster | Tidak terjadi pool deadlock/timeout; jika `PUT` ditolak `403`/`400`, file poster baru terhapus dan poster lama tetap utuh; `db.release()` tidak dipanggil pasca `db.destroy()` | API / Concurrency / DB Test | P1 |
| **T-NEW-05** | M1 | Cleanup Poster Saat `DELETE /api/events/:id` (`TEMUAN-01`) | Buat event dengan foto poster terunggah lokal, verifikasi file ada di disk, lalu panggil `DELETE /api/events/:id` (tanpa proposal) | Respons `200`, baris event terhapus, job masuk `event_poster_cleanup`, dan file fisik terhapus dari `uploads/event-posters/` setelah drain; URL eksternal tidak disentuh | API / DB / Storage Test | P0 |
| **T-NEW-06** | M1 + M2 + M3 | Kebijakan Retensi `P3.3`/`P3.4` (`TEMUAN-01`) | Uji seluruh 9 kombinasi status proposal saat `DELETE /api/events/:id` sesuai keputusan final tim (Pending/Accepted, Draft, Rejected, Cancelled, campuran, tanpa proposal) | Pending/Accepted selalu `403`; histori `Rejected`/`Cancelled` & `alasan_pembatalan` terlindungi sesuai kebijakan; file poster/PDF mengikuti aturan retensi | Integration / DB Validation | P0 |
| **T-NEW-07** | M1 + M2 | Urutan Init Notifikasi & Route Deep Link (`TEMUAN-03`) | Panggil `NotificationRepository.initLocalStorage()` mandiri sebelum repo lain; buka `EventDetailScreen` via `AppRoutes.eventDetail` lalu edit/hapus event; render item `event_unavailable: true` | Notifikasi akun nyata tetap termuat (`_owner != 'demo'`); edit/hapus langsung memperbarui `EventStore`; UI menampilkan penanda *"Event tidak tersedia"* | Unit / Widget Test | P1 |
| **T-NEW-08** | M1 | Build Release Manifest & `--dart-define` URL (`TEMUAN-06`) | Build debug APK, QA APK, dan periksa merged manifest release; uji `ApiConstants.init()` dengan `isRelease: true` & `SPONTAN_API_BASE_URL` | Merged manifest release punya `usesCleartextTraffic="false"`; debug & QA tetap bisa akses HTTP lokal; preset HTTP LAN disembunyikan di release | Android Build / Security Test | P1 |
| **T-E2E-01** | M1 | QA Android Fisik Penuh (`P5.1`, `P2-DoD`, `P3.5`) | Pada HP fisik API 36 + APK QA + Laragon: register/login A & B, kamera/galeri + izin ditolak/diterima, create/edit/status/ganti-lepas poster/delete event, restart app + cek SQLite v3 & Keystore, JWT expired di UI, offline/reconnect | Seluruh 10 alur berjalan mulus tanpa crash, data tersinkron ke MySQL, nol kebocoran lintas akun A/B, bukti tersimpan tersanitasi | End-to-End Android Test | P0 |
| **T-E2E-02** | M1 | Notifikasi Native Cold-Start & OEM (`P4.2`, `P4.3`) | Tap notifikasi event dari keadaan app terminated (cold start); uji jadwal H-7 pada mode baterai *Unrestricted* vs default OEM | Cold-start tap membuka detail event milik owner & menandai dibaca setelah sesi siap; hasil delivery OEM & batasannya tercatat jujur | End-to-End Android Test | P1 |
| **T-REG-M2** | M2 (Dhyva) | Regresi 13 File Bersama + PDF Privat (`P5.2`) | Jalankan `modul2_*_test.dart`, `test:phase5`, serta uji manual bersama Dhyva: CRUD kebutuhan, buat/edit/submit/cancel proposal + upload/preview PDF privat + cek `/simulate-status` dengan/tanpa `ENABLE_TEST_TOOLS=true` | Seluruh fungsi Modul 2 berjalan tanpa regresi; PDF akun A ditolak untuk akun B (`404`) dan anonymous (`401`) | Regression / Joint Integration Test | P0 |
| **T-REG-M3** | M3 (Wanda) | Integrasi Bookmark Server & Tracking (`P5.3`) | Sambungkan `remoteBookmarkFetcher` ke backend `sponsor_tersimpan` Wanda; uji bookmark/catatan akun A/B, restart app, hapus event terkait, dan refresh `ProfileScreen` | Bookmark persisten melewati restart, terisolasi per akun, ter-prune saat event dihapus, angka Profil akurat | Integration / Regression Test | P1 |
| **T-REL-01** | Tim (M1–M3) | Positive Release Signing, Restore Drill & TiDB Cloud (`P6.1`, `P6.2`) | Build APK release dengan keystore tim; simulasi backup/restore DB+media; jalankan checklist `TIDB_RELEASE_GATE.md` (TLS positif + negatif CA/hostname, pessimistic RC, DDL/FK, full-flow A/B) | APK release terpasang & ter-update normal; restore menjaga integritas hash DB+media; seluruh checklist TiDB lulus | Release / Cloud Acceptance Test | P1 |

---

## Bagian G – Peta Prompt AI untuk Implementasi Bertahap

Seluruh prompt AI yang siap dijalankan secara bertahap telah disusun lengkap pada dokumen pendamping **[`PROMPT_IMPLEMENTASI_BERTAHAP_MODUL_1_SPONTAN.md`](./PROMPT_IMPLEMENTASI_BERTAHAP_MODUL_1_SPONTAN.md)**. Phase 1 tidak dibuatkan prompt karena sudah berstatus **DONE**.

| Nomor Prompt | Phase & Task Target | ID Temuan Terkait | Sifat Pengerjaan |
|---|---|---|---|
| **Prompt 1** | Phase 2A — `P2.4` & `P2.5` (Frontend & Android Manifest) | `TEMUAN-05`, `TEMUAN-06` | Mandiri Anggun |
| **Prompt 2** | Phase 2B & 3A — `P2.5` (Backend), `P3.2`, & `P3.4` (Poster Cleanup DELETE) | `TEMUAN-04`, `TEMUAN-01` (bagian poster) | Mandiri Anggun |
| **Prompt 3** | Phase 4 — `P4.2` & `P4.3` (Perbaikan Kode Notifikasi + Verifikasi Native) | `TEMUAN-03` | Mandiri Anggun (Review ringan Dhyva) |
| **Prompt 4** | Phase 3B — `P3.3` & `P3.4` (Kebijakan Retensi `Rejected`/`Cancelled` & FK/Arsip) | `TEMUAN-01` (bagian retensi) | **Menunggu Keputusan Tim (Anggun + Dhyva + Wanda)** |
| **Prompt 5** | Phase 5A — `P5.1`, `P2-DoD`, `P3.5`, `P4-DoD` (Uji Ulang MySQL Laragon & QA Android Fisik) | `TEMUAN-02`, `TEMUAN-03`, `TEMUAN-10` (lokal) | Mandiri Anggun (Butuh HP fisik + Laragon) |
| **Prompt 6** | Phase 5B — `P5.2` & `P5.3` (Integrasi Gabungan Dhyva & Backend Bookmark Wanda) | `TEMUAN-07`, `TEMUAN-08` | **Koordinasi Wajib Dhyva & Wanda** |
| **Prompt 7** | Phase 6 — `P6.0`, `P6.1`, & `P6.2` (Rapikan Git/PR, Signing, Restore, & TiDB Gate) | `TEMUAN-09`, `TEMUAN-10` | Mandiri (`P6.0`), Koordinasi Tim (`P6.1`–`P6.2`) |

---

## Bagian H – Referensi Prompt AI untuk Validasi Akhir

Prompt khusus validasi akhir (**Prompt 8 – Audit Final & Penentuan Kesiapan Merge Modul 1**) tersedia pada bagian penutup dokumen **[`PROMPT_IMPLEMENTASI_BERTAHAP_MODUL_1_SPONTAN.md`](./PROMPT_IMPLEMENTASI_BERTAHAP_MODUL_1_SPONTAN.md)**. Prompt tersebut dirancang agar AI validator secara objektif:
- Memeriksa ulang seluruh Master Task Checklist terbaru (`P1.1`–`P6.2`) dan membandingkan kondisi proyek sebelum vs sesudah perbaikan.
- Menjalankan ulang seluruh suite uji otomatis Modul 1 dan regresi Modul 2/3.
- Memverifikasi konsistensi kontrak API/DB, ketiadaan data dummy, kebersihan Git/secret, serta kelengkapan bukti perangkat & sign-off tim.
- **Menolak menyatakan `SIAP MERGE`** apabila masih ada temuan P0 terbuka atau pengujian wajib yang belum dijalankan.

---

## Bagian I – Rekomendasi Urutan Pengerjaan

### 1. Tabel Urutan Eksekusi Prompt Bertahap

| Urutan | Phase / Prompt | Fokus Pengerjaan | Alasan Urutan | Dependensi | Output | Gate Validasi |
|---|---|---|---|---|---|---|
| **1** | **Prompt 2** *(Phase 2B & 3A: `P2.5` BE, `P3.2`, `P3.4` poster)* | Hardening backend: pindahkan `stagePoster` keluar lock, perbaiki `eventTransaction.js`, sanitasi log error, tutup spoofing `X-Forwarded-For`, tambah cleanup poster di `deleteEvent` | Backend adalah fondasi bersama semua modul; risiko paling rendah terhadap konflik UI dan langsung menutup celah keamanan/concurrency kritis | Persetujuan user memulai Tahap B; MySQL Laragon aktif untuk uji ulang | Backend Modul 1 bebas risiko pool deadlock, log bersih, nol orphan poster saat DELETE | `test:modul1`, `test:readiness`, `test:phase2`, `test:phase3`, `test:phase4`, `test:phase5` **100% PASS** |
| **2** | **Prompt 1** *(Phase 2A: `P2.4` & `P2.5` FE/Manifest)* | Bersihkan dummy *Rekomendasi Sponsor* di `HomeScreen`, warna badge status, refresh `ProfileScreen` ke `/api/auth/me`, batasi `usesCleartextTraffic` khusus debug & tambah `--dart-define` URL release | Menyelesaikan seluruh sisa kualitas UI & konfigurasi release Flutter sebelum membangun ulang APK QA | Prompt 2 selesai (opsional paralel, tapi lebih aman berurutan agar diff terkontrol) | Beranda & Profil 100% bebas dummy; manifest release aman HTTPS | `flutter analyze` bersih, `flutter test` lulus termasuk `T-NEW-01`, `T-NEW-02`, `T-NEW-08` |
| **3** | **Prompt 3** *(Phase 4: `P4.2` & `P4.3` kode)* | Perbaiki urutan `ensureInitialized()` di `NotificationRepository`, sinkronisasi `EventStore` dari rute notifikasi, dan tampilan `event_unavailable` | Menutup seluruh sisa perbaikan kode Flutter agar APK QA yang dibangun di Langkah 4 sudah memuat semua perbaikan final | Prompt 1 selesai | Pipeline notifikasi siap diuji penuh di perangkat fisik | `flutter analyze` bersih, `phase4_notifications_test.dart` & `modul2_api_sync_test.dart` lulus |
| **4** | **Prompt 5** *(Phase 5A: `P5.1`, `P2-DoD`, `P3.5`, `P4-DoD`)* | Bangun ulang APK QA & APK utama, pasang di HP fisik Android 16, jalankan QA end-to-end (termasuk cold-start tap notifikasi & uji OEM) serta ulangi 5 suite MySQL Laragon | Membuktikan seluruh perbaikan mandiri bekerja nyata di perangkat fisik sebelum dibawa ke review tim | Prompt 1, 2, 3 selesai; Laragon aktif; HP fisik terhubung & APK QA terpasang manual | Bukti QA Android fisik & hasil re-run seluruh suite lokal | Seluruh `T-E2E-01`, `T-E2E-02`, dan 5 suite HTTP+MySQL lulus & terdokumentasi |
| **—** | **TITIK BERHENTI KOORDINASI TIM** | Diskusi dengan **Dhyva & Wanda** untuk mengunci keputusan retensi `P3.3`, meninjau 13 file Modul 2 (`P5.2`), dan memastikan status backend bookmark Wanda (`P5.3`) | Perubahan FK/arsip dan integrasi backend bookmark tidak boleh dilakukan sepihak | Bukti Prompt 1–5 siap dipresentasikan ke tim | Keputusan tertulis `P3.3`, catatan review Dhyva, dan kontrak API bookmark Wanda | Persetujuan eksplisit Anggun + Dhyva + Wanda |
| **5** | **Prompt 4** *(Phase 3B: `P3.3` & `P3.4` retensi)* | Terapkan kebijakan retensi `Rejected`/`Cancelled` hasil kesepakatan tim (revisi FK/arsip + cleanup media/PDF) | Dikerjakan tepat setelah keputusan tim dikunci agar tidak ada bongkar-pasang schema | Keputusan resmi `P3.3` dari 3 pemilik modul | Kontrak hapus/arsip event final & migrasi aditif teruji | `T-NEW-06` & seluruh suite M1–M2 lulus |
| **6** | **Prompt 6** *(Phase 5B: `P5.2` & `P5.3`)* | Terapkan penyesuaian hasil review Dhyva pada 13 file Modul 2 dan sambungkan `SponsorRepository.remoteBookmarkFetcher` ke backend Wanda | Menutup seluruh integrasi lintas modul sebelum pembekuan PR | Review Dhyva (`P5.2`) & ketersediaan API `sponsor_tersimpan` Wanda (`P5.3`) | Sign-off lintas modul M1–M2–M3 | `T-REG-M2` & `T-REG-M3` lulus + sign-off tertulis tim |
| **7** | **Prompt 7** *(Phase 6: `P6.0`, `P6.1`, `P6.2`)* | Rapikan Git/buang churn CRLF/LF, susun commit bersih PR Modul 1, lakukan positive release signing + restore drill, dan (pasca-merge) jalankan TiDB Gate bersama Dhyva | Pembekuan commit & uji rilis cloud hanya valid sesudah seluruh kode & integrasi final | Prompt 1–6 selesai; keystore tim & cluster TiDB Dhyva tersedia untuk `P6.1`/`P6.2` | PR Modul 1 bersih siap merge & laporan `TIDB_RELEASE_GATE.md` | `git status` bersih, `T-REL-01` lulus |
| **8** | **Prompt 8** *(Bagian H — Validasi Akhir)* | Audit final menyeluruh sebelum merge ke `main` | Memastikan nol regresi, nol dummy, dan seluruh DoD objektif terpenuhi | Seluruh prompt relevan (minimal 1–6 + `P6.0`) selesai | Laporan Keputusan Akhir (`SIAP MERGE` / `HOLD`) | 0 temuan P0 terbuka & seluruh pengujian wajib PASS |

### 2. Pemisahan Pekerjaan Mandiri vs Koordinasi / Pasca-Merge Tim
- **Dapat diselesaikan Anggun secara mandiri sekarang (tanpa menunggu Dhyva/Wanda):** **Prompt 2** (backend hardening + poster cleanup DELETE), **Prompt 1** (pembersihan dummy Beranda + refresh Profil + manifest/URL release), **Prompt 3** (perbaikan kode notifikasi), **Prompt 5** (QA Android fisik + re-run 5 suite MySQL Laragon), dan **Prompt 7 bagian `P6.0`** (membersihkan churn & menyusun commit rapi).
- **Membutuhkan koordinasi tim sebelum/saat implementasi:** **Prompt 4** (keputusan retensi `P3.3` oleh Anggun + Dhyva + Wanda) dan **Prompt 6** (review 13 file Modul 2 bersama Dhyva; backend bookmark `sponsor_tersimpan` dari Wanda).
- **Hanya dapat diselesaikan setelah integrasi/merge bersama tim:** **Prompt 7 bagian `P6.1` (positive signing keystore tim & restore drill)** dan **`P6.2` (penerimaan cluster TiDB Cloud dipimpin Dhyva)**.

---

## Bagian J – Kesimpulan dan Keputusan yang Membutuhkan Persetujuan

### 1. Penilaian Objektif Status Tanggung Jawab Modul 1
1. **Apakah tanggung jawab Anggun (Modul 1) sebenarnya sudah selesai?**  
   **Belum sepenuhnya selesai, tetapi sudah mendekati final (~80%–85% di level implementasi kode lokal).** Seluruh fondasi utama Phase 1–4 sudah terbangun solid dan lulus 100% pengujian otomatis non-DB pada audit ini (`flutter analyze` 0 issue, Flutter VM `103/103`, backend validasi `167/167`, security readiness `7/7`). Namun masih tersisa beberapa perbaikan kode penting yang benar-benar nyata (`TEMUAN-01`, `TEMUAN-03`, `TEMUAN-04`, `TEMUAN-05`, `TEMUAN-06`) serta gate pembuktian perangkat dan koordinasi tim yang belum tertutup.
2. **Pekerjaan yang MASIH WAJIB diselesaikan sebelum merge:**
   - Menutup celah hardening backend (`stagePoster` keluar row lock, `eventTransaction.js`, sanitasi log, `X-Forwarded-For`, cleanup poster di `deleteEvent` — **Prompt 2**).
   - Menghilangkan sisa data dummy seksi *Rekomendasi Sponsor* di `HomeScreen`, memperbaiki warna badge status, refresh `ProfileScreen` ke `/api/auth/me`, dan mengamankan `usesCleartextTraffic`/URL release (**Prompt 1**).
   - Memperbaiki urutan init `NotificationRepository`, sinkronisasi `EventStore` pada rute notifikasi, dan tampilan `event_unavailable` (**Prompt 3**).
   - Menjalankan QA end-to-end pada HP fisik Android 16 + mengulang 5 suite MySQL Laragon saat Laragon aktif (**Prompt 5**).
   - Mengunci keputusan retensi `P3.3` + review gabungan 13 file Modul 2 bersama Dhyva (**Prompt 4 & 6**).
   - Merapikan working tree Git & membuang churn 5 file registrant sebelum PR (**Prompt 7 bagian `P6.0`**).
3. **Pekerjaan yang bersifat penyempurnaan opsional:**
   - Menambahkan badge/tampilan indikator visual `event_unavailable` pada `NotificationScreen` (secara fungsional tap sudah aman fail-closed, namun indikator visual sangat meningkatkan kejelasan UX).
   - Menambahkan dukungan `TRUST_PROXY` env var di `server.js` bila kelak deployment memakai Nginx/Cloudflare/Railway reverse proxy.
4. **Pekerjaan yang TIDAK PERLU dilakukan kembali:**
   - Seluruh **Phase 1 (`P1.1`, `P1.2`, `P1.3`)**, alur registrasi identitas (`P2.2`), arsitektur enkripsi Keystore & serialisasi sesi (`P2.3`), kontrak CRUD/kalender Jakarta/status manual (`P3.1`), kontrak waktu H-7 (`P4.1`), dan mekanisme versi transisi status server (`P4.4`). Semuanya sudah tervalidasi dan tidak perlu ditulis ulang.

### 2. Keputusan yang Membutuhkan Persetujuan Anda (Anggun)
1. **Persetujuan memulai Tahap B (Implementasi Bertahap):** Apakah Anda menyetujui rencana 7 prompt implementasi + 1 prompt validasi akhir ini?
2. **Pendekatan pembersihan seksi *Rekomendasi Sponsor* pada `HomeScreen` (`TEMUAN-05`):** Apakah memilih **Opsi A (Direkomendasikan)** — menghitung skor nyata dari event terbaru menggunakan `MatchingCalculator` & menampilkan katalog tanpa skor saat 0 event — atau **Opsi B** — menampilkan katalog sponsor tanpa persentase skor di Beranda?
3. **Kesiapan sesi uji HP fisik (`TEMUAN-02`):** Konfirmasi kesiapan menyalakan Laragon MySQL dan memasang APK QA manual (atau mengaktifkan *Install via USB*) saat masuk ke Prompt 5.

### 3. Keputusan yang Membutuhkan Koordinasi Bersama Dhyva dan Wanda
1. **Keputusan Retensi Hapus Event `P3.3` (`TEMUAN-01` — Anggun + Dhyva + Wanda):** Memilih satu kebijakan final untuk event dengan histori `Rejected`/`Cancelled` (rekomendasi audit: **Opsi A — Soft Archive `archived_at`** untuk event berhistori, hard delete + cleanup poster untuk event tanpa proposal).
2. **Review Gabungan 13 File Modul 2 (`TEMUAN-07` — Anggun + Dhyva):** Menyetujui perubahan parent-first lock, PDF privat, SQLite v3, dan konfirmasi kebijakan `ENABLE_TEST_TOOLS=true` untuk simulasi sponsor saat demo/pengujian.
3. **Jadwal & Kontrak Backend Bookmark `sponsor_tersimpan` (`TEMUAN-08` — Wanda + Anggun):** Menentukan apakah `P5.3` diselesaikan sebelum merge Modul 1 atau dicatat sebagai fase integrasi terpisah sesudah Wanda mem-push backend Modul 3.
4. **Keystore Rilis Tim & Cluster TiDB Cloud (`TEMUAN-10` — Dhyva Lead + Anggun + Wanda):** Menetapkan jadwal eksekusi `P6.1` (positive signing & restore drill) dan `P6.2` (TiDB Gate) pasca-merge.

### 4. Keterbatasan Audit Sesi Ini
- **MySQL Laragon sedang tidak berjalan (`ECONNREFUSED 127.0.0.1:3306`):** Audit tidak menyalakan service maupun mengubah database demi menjaga aturan ketat read-only Tahap A. Akibatnya, struktur tabel live `spontan_db` dan eksekusi ulang 5 suite HTTP+MySQL lokal tidak dapat diverifikasi langsung pada sesi ini (hanya merujuk pada bukti historis 9 Desember 2026 di `docs/MASTER_VERIFICATION.json` dan `docs/phase6/LOCAL_SCHEMA_REVIEW.json`).
- **Perangkat Android fisik & cluster TiDB Cloud:** Tidak diakses selama Tahap A. Seluruh pengujian Android/TiDB tetap berstatus `UNVERIFIED` / `NOT RUN` hingga dijalankan pada Tahap B.

### 5. Rekomendasi Prompt Pertama untuk Dijalankan
Setelah Anda menyetujui hasil audit ini, jalankan **Prompt 2 (`Phase 2B & 3A — Hardening Backend Modul 1 & Cleanup Poster DELETE`)** terlebih dahulu sebagai langkah awal Tahap B, dilanjutkan berurutan ke **Prompt 1** dan **Prompt 3**, sebelum masuk ke pengujian perangkat fisik di **Prompt 5**.
