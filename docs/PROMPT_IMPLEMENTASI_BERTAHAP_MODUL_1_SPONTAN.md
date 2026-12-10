# Kumpulan Prompt Implementasi Bertahap & Validasi Akhir Modul 1 SPONTAN

**Tanggal Penyusunan:** 10 Desember 2026  
**Dokumen Acuan Utama:** [`AUDIT_LANJUTAN_DAN_RENCANA_FINALISASI_MODUL_1_SPONTAN.md`](./AUDIT_LANJUTAN_DAN_RENCANA_FINALISASI_MODUL_1_SPONTAN.md)  
**Catatan Penggunaan:**  
- Gunakan prompt di bawah ini **satu per satu secara bertahap** setelah Tahap A (audit) disetujui.
- **Phase 1 tidak memiliki prompt implementasi** karena `P1.1`, `P1.2`, `P1.3`, dan `P1-DoD` telah berstatus **DONE** dan tervalidasi.
- **Urutan eksekusi yang direkomendasikan:** **Prompt 2** → **Prompt 1** → **Prompt 3** → **Prompt 5** → *(Titik Berhenti Koordinasi Tim: P3.3, P5.2, P5.3)* → **Prompt 4** → **Prompt 6** → **Prompt 7** → **Prompt 8 (Validasi Akhir)**.
- Seluruh ID Phase, ID Task (`P2.4`–`P6.2`), ID Temuan (`TEMUAN-01`–`TEMUAN-10`), dan ID Test (`T-NEW-01`–`T-REL-01`) konsisten 100% dengan dokumen audit utama.

---

## PROMPT 1 – Phase 2A (`P2.4` & `P2.5` Frontend/Manifest): Pembersihan Data Dummy Beranda, Refresh Profil, dan Konfigurasi Release HTTPS

```markdown
### 1. Judul Prompt
Implementasi Phase 2A (Task P2.4 & P2.5 Frontend/Manifest) – Pembersihan Data Dummy Rekomendasi Beranda, Warna Badge Status Event, Refresh Profil ke Server, dan Konfigurasi Cleartext/Release Base URL

### 2. Konteks Pengerjaan
Berdasarkan audit lanjutan pada `docs/AUDIT_LANJUTAN_DAN_RENCANA_FINALISASI_MODUL_1_SPONTAN.md`, fondasi autentikasi (`P2.1`–`P2.3`) dan kartu *Proposal Aktif* pada Beranda/Profil sudah berfungsi dan lulus uji VM (`103/103`). Namun ditemukan dua celah di sisi Flutter/Android:
- **`TEMUAN-05` (`P2.4`):** Seksi "Rekomendasi Sponsor" di `HomeScreen` (`home_screen.dart:614-675`) masih menampilkan 4 sponsor dengan skor hardcoded dummy (`100%`, `85%`, `70%`, `75%` — "3 dari 3 kriteria terpenuhi") bahkan untuk akun baru yang memiliki 0 event. Badge status event di `HomeScreen` (`home_screen.dart:563-591`) selalu berwarna hijau untuk semua status (`Draft`, `Aktif`, `Selesai`). Pull-to-refresh `ProfileScreen` (`profile_screen.dart:58-66`) belum memanggil `ApiService.getMe()`, dan baris 76 (`ProposalScreen(events: widget.events ?? EventStore())`) berpotensi membuat `EventStore` tanpa `dispose()`.
- **`TEMUAN-06` (`P2.5`):** `mobile/android/app/src/main/AndroidManifest.xml:14` menyetel `android:usesCleartextTraffic="true"` secara global (terbawa ke build release), dan `ApiConstants` (`api_constants.dart:10-36, 84-114`) belum mendukung `--dart-define=SPONTAN_API_BASE_URL` serta masih mencantumkan preset IP LAN HTTP developer saat mode release.

### 3. Referensi
- Dokumen Audit: `docs/AUDIT_LANJUTAN_DAN_RENCANA_FINALISASI_MODUL_1_SPONTAN.md` (`TEMUAN-05`, `TEMUAN-06`, Bagian D & F: `T-NEW-01`, `T-NEW-02`, `T-NEW-08`).
- Kontrak Keamanan: `docs/phase2/KONTRAK_KEAMANAN_SESI_PHASE2.md`.
- File target:
  - `mobile/lib/screens/home_screen.dart` (`_buildEventCard`, `_buildRekomendasiSponsorSection`)
  - `mobile/lib/screens/profile_screen.dart` (`_handleRefreshProfile`, `_openProposalHistory`, `dispose`)
  - `mobile/lib/core/constants/api_constants.dart` (`defaultLocalIp`, `candidatePresets`, `init`, `validateBaseUrl`)
  - `mobile/android/app/src/main/AndroidManifest.xml`
  - `mobile/android/app/src/debug/AndroidManifest.xml` (dan periksa `src/phase5Qa/AndroidManifest.xml` serta `src/phase4Probe/AndroidManifest.xml`)
  - `mobile/test/phase2_account_security_profile_test.dart`

### 4. Tujuan Implementasi
1. Menghilangkan 100% data/skor dummy dari `HomeScreen` sehingga pengguna 0 event melihat katalog jujur tanpa persentase palsu, dan pengguna dengan event melihat skor nyata hasil `MatchingCalculator`.
2. Membedakan warna badge status event (`Draft`, `Aktif`, `Selesai`) di `HomeScreen`.
3. Menyinkronkan pull-to-refresh `ProfileScreen` dengan `ApiService.getMe()` secara aman terhadap `sessionEpoch` & offline, serta menghilangkan potensi leak `EventStore`.
4. Membatasi `android:usesCleartextTraffic="true"` khusus build `debug`/QA dan mendukung konfigurasi URL HTTPS release melalui `--dart-define=SPONTAN_API_BASE_URL`.

### 5. Lingkup Pengerjaan
- Ubah `_buildRekomendasiSponsorSection()` dan `_buildEventCard()` pada `mobile/lib/screens/home_screen.dart`.
- Ubah `_handleRefreshProfile()`, `_openProposalHistory()`, dan `dispose()` pada `mobile/lib/screens/profile_screen.dart`.
- Perbarui `mobile/lib/core/constants/api_constants.dart` untuk mendukung `String.fromEnvironment('SPONTAN_API_BASE_URL')` dan pemisahan preset release vs debug.
- Pindahkan `android:usesCleartextTraffic="true"` ke manifest debug/QA dan set `android:usesCleartextTraffic="false"` di `src/main/AndroidManifest.xml`.
- Tambahkan unit & widget test (`T-NEW-01`, `T-NEW-02`, `T-NEW-08`) di `mobile/test/phase2_account_security_profile_test.dart`.

### 6. Bagian yang Tidak Boleh Diubah
- Jangan mengubah kode backend (`backend/**`), schema MySQL, atau `LocalDatabase`.
- Jangan mengubah rumus/kode `MatchingCalculator`, `SponsorRepository`, atau file screen milik Modul 2 (Dhyva) dan Modul 3 (Wanda).
- Jangan menghapus atau mengubah `ValueKey` yang sudah dipakai tes (`home-proposal-summary-card`, `home-active-proposal-count`, `home-event-*`, `profile-user-*`, `profile-tile-*`).
- Jangan menjalankan `git commit`, `git push`, atau `git merge`.

### 7. Instruksi Implementasi
1. **Periksa ulang isi file target** sebelum menyunting, termasuk `mobile/android/app/src/debug/AndroidManifest.xml`, `src/phase5Qa/AndroidManifest.xml`, dan `src/phase4Probe/AndroidManifest.xml`.
2. **Perbarui `home_screen.dart`:**
   - Pada `_buildEventCard(EventModel event)`, buat pemetaan warna semantik untuk `draft` (netral/amber), `aktif` (hijau), dan `selesai` (biru/slate).
   - Pada `_buildRekomendasiSponsorSection()`, bungkus agar reaktif terhadap `widget.events` (`ListenableBuilder`) dan ambil daftar sponsor dari `SponsorRepository.instance` (read-only).
   - Jika `widget.events.items.isNotEmpty`, pilih event rujukan (prioritaskan event berstatus `aktif` terbaru, atau item pertama bila belum ada yang `aktif`), hitung skor kecocokan menggunakan `MatchingCalculator` (dengan kebutuhan lokal yang sudah ada di memori tanpa memicu spam HTTP di `build()`), urutkan dari skor tertinggi, dan tampilkan label event rujukan.
   - Jika `widget.events.items.isEmpty`, tampilkan daftar sponsor dari katalog dengan filter jenis sponsorship **tanpa menampilkan persentase skor palsu (`100%`, `85%`, dst.)** serta tampilkan banner/catatan singkat *"Buat event terlebih dahulu untuk melihat skor kecocokan sponsor"*.
3. **Perbarui `profile_screen.dart`:**
   - Pada `_handleRefreshProfile()`, catat `epoch = AuthStorage.sessionEpoch` dan `token = AuthStorage.cachedToken`. Bila token ada, panggil `ApiService.getMe()` di dalam `try/catch`; jika sukses dan `AuthStorage.isCurrentSession(epoch: epoch, token: token)`, simpan hasil lewat `AuthStorage.saveUser(freshUser)`. Jika offline/error jaringan, pertahankan data lokal tanpa crash (dan biarkan 401 ditangani jalur sesi).
   - Untuk `_openProposalHistory()`, jika `widget.events == null`, simpan instance fallback `EventStore` di field state `_ownedEvents` dan pastikan `_ownedEvents?.dispose()` dipanggil pada `dispose()`.
4. **Perbarui `api_constants.dart` dan Manifest Android:**
   - Tambahkan `static const String configuredBaseUrl = String.fromEnvironment('SPONTAN_API_BASE_URL');`.
   - Pada `candidatePresets` (tambahkan parameter opsional `{bool isRelease = kReleaseMode}` atau getter aware release), sembunyikan preset HTTP LAN developer saat `isRelease == true`.
   - Pada `init()`, jika `configuredBaseUrl.isNotEmpty`, validasi dan jadikan default utama (dan pada `kReleaseMode` jangan fallback ke HTTP `127.0.0.1` bila URL HTTPS terkonfigurasi).
   - Pada `mobile/android/app/src/main/AndroidManifest.xml`, ubah `android:usesCleartextTraffic="true"` menjadi `android:usesCleartextTraffic="false"`. Pastikan `mobile/android/app/src/debug/AndroidManifest.xml`, `src/phase5Qa/AndroidManifest.xml`, dan `src/phase4Probe/AndroidManifest.xml` menetapkan `android:usesCleartextTraffic="true"` (dengan `tools:replace="android:usesCleartextTraffic"` jika diperlukan oleh manifest merger) agar pengujian HTTP lokal debug & QA tetap bekerja.
5. **Tambahkan Pengujian Baru:**
   - Uji `T-NEW-01`: akun 0 event di `HomeScreen` tidak menampilkan teks `100%` / `3 dari 3 kriteria terpenuhi`; akun dengan 1 event menampilkan skor hasil `MatchingCalculator`.
   - Uji `T-NEW-02`: pull-to-refresh `ProfileScreen` menyinkronkan profil dari `/api/auth/me` (menggunakan `MockClient` / test override) dan badge status `draft`/`aktif`/`selesai` memiliki warna berbeda.
   - Uji `T-NEW-08`: `ApiConstants` pada `isRelease: true` menolak HTTP LAN dan menerima HTTPS dari konfigurasi.

### 8. Ketentuan Integrasi
- Pemakaian `SponsorRepository.instance` dan `MatchingCalculator` bersifat **read-only**; kontrak Modul 3 Wanda tidak berubah.
- Seluruh pengujian Modul 2 (`modul2_*_test.dart`) dan Modul 3 (`modul3_matching_and_proposal_test.dart`) wajib tetap lulus 100%.
- Mode debug (`flutter run` / `flutter build apk --debug`) tetap mengizinkan HTTP `127.0.0.1:5000`, `10.0.2.2:5000`, dan LAN lokal untuk Dhyva & Wanda.

### 9. Instruksi Pengujian
Jalankan secara berurutan dari `D:\proyektb\tbpmobindividu\mobile`:
1. `flutter analyze --no-pub` (harus `No issues found!`).
2. `flutter test --no-pub --concurrency=1` (seluruh test lama + test baru `T-NEW-01`, `T-NEW-02`, `T-NEW-08` harus lulus 100%).
3. Uji manifest merger debug (`flutter build apk --debug --no-pub --target lib/main.dart` jika toolchain Android tersedia) untuk memastikan debug APK tidak gagal merge manifest dan masih memiliki `usesCleartextTraffic="true"` pada debug serta `"false"` pada `src/main/AndroidManifest.xml`.

### 10. Definition of Done
- Nol angka/skor dummy di `HomeScreen` maupun `ProfileScreen`.
- Warna badge status `Draft`, `Aktif`, `Selesai` berbeda jelas di `HomeScreen`.
- Pull-to-refresh `ProfileScreen` memanggil `ApiService.getMe()` dengan proteksi `sessionEpoch` dan nol kebocoran `EventStore`.
- `src/main/AndroidManifest.xml` menetapkan `usesCleartextTraffic="false"` sementara build debug/QA tetap mengizinkan HTTP lokal, dan `ApiConstants` mendukung `SPONTAN_API_BASE_URL`.
- `flutter analyze --no-pub` bersih dan seluruh `flutter test --no-pub --concurrency=1` PASS.

### 11. Format Output Implementasi
Berikan laporan terstruktur memuat:
- Daftar file yang diubah.
- Ringkasan perubahan yang dilakukan per file.
- Alasan setiap perubahan (merujuk `TEMUAN-05` & `TEMUAN-06`).
- Hasil pengujian aktual (command + angka pass/fail).
- Dampak terhadap Modul 2 (Dhyva) dan Modul 3 (Wanda).
- Pekerjaan yang masih tersisa.
- Pembaruan status Master Task Checklist untuk `P2.4` dan `P2.5` (bagian FE/Manifest).

### 12. Batasan Pengerjaan
- Hanya kerjakan **Phase 2A (`P2.4` & `P2.5` FE/Manifest)**. Jangan langsung melanjutkan ke Prompt 2, Prompt 3, atau fase berikutnya.
- Jika menemukan masalah di luar lingkup (mis. pada backend atau Modul 2/3), cukup dokumentasikan sebagai temuan tambahan tanpa langsung mengubahnya.
```

---

## PROMPT 2 – Phase 2B & 3A (`P2.5` Backend, `P3.2`, & `P3.4` Poster DELETE): Hardening Transaksi, Keamanan Log/Rate-Limit, dan Cleanup Poster saat Hapus Event

```markdown
### 1. Judul Prompt
Implementasi Phase 2B & 3A (Task P2.5 Backend, P3.2, & P3.4 Bagian Poster DELETE) – Pemindahan `stagePoster` Keluar Row Lock, Perbaikan `eventTransaction.js`, Sanitasi Log Error, Proteksi `X-Forwarded-For`, dan Cleanup Poster pada `DELETE /api/events/:id`

### 2. Konteks Pengerjaan
Berdasarkan audit lanjutan pada `docs/AUDIT_LANJUTAN_DAN_RENCANA_FINALISASI_MODUL_1_SPONTAN.md`, ditemukan 5 celah konkret pada backend Modul 1 yang dapat diperbaiki secara mandiri tanpa mengubah schema/FK bersama:
1. **`TEMUAN-04a` (`P3.2`):** `backend/src/controllers/eventController.js:239-255` (`updateEvent`) memanggil `stagePoster(req.file)` (disk I/O ≤ 5 MiB + `enqueuePoster(pool, ...)`) **di dalam** `transaction(...)` **sesudah** `lockEvent` menahan `FOR UPDATE`, berisiko menimbulkan **connection-pool deadlock** pada konkurensi ≥ `connectionLimit` (`10`) dan memperpanjang row lock DB.
2. **`TEMUAN-04b` (`P2.5`):** `backend/src/controllers/eventController.js:206, 227` dan `backend/src/middleware/proposalDocumentUpload.js:78` masih mencetak objek `error` mentah dengan `console.error(...)` alih-alih `logSafeServerError(...)`.
3. **`TEMUAN-04c` (`P3.2`):** `backend/src/services/eventTransaction.js:25-38` memanggil `db.destroy()` saat commit tak pasti / rollback gagal, tetapi blok `finally` baris 37 tetap memanggil `db.release()`.
4. **`TEMUAN-04d` (`P2.5`):** `backend/src/middleware/loginRateLimiter.js:41-46` selalu mempercayai header mentah `req.headers['x-forwarded-for']`, memungkinkan spoofing IP untuk melewati pembatasan login brute-force.
5. **`TEMUAN-01` bagian cepat (`P3.4`):** `backend/src/controllers/eventController.js:282-291` (`deleteEvent`) tidak menjadwalkan cleanup poster terkelola (`enqueuePoster` + `drainPosterCleanup`), sehingga menghapus event berposter (termasuk Draft tanpa proposal) selalu meninggalkan file yatim (orphan) di `uploads/event-posters/`.

### 3. Referensi
- Dokumen Audit: `docs/AUDIT_LANJUTAN_DAN_RENCANA_FINALISASI_MODUL_1_SPONTAN.md` (`TEMUAN-01` bagian cepat, `TEMUAN-04`, Bagian D & F: `T-NEW-03`, `T-NEW-04`, `T-NEW-05`).
- Kontrak Phase 2 & 3: `docs/phase2/KONTRAK_KEAMANAN_SESI_PHASE2.md`, `docs/phase3/KONTRAK_EVENT_POSTER_PHASE3.md`.
- File target:
  - `backend/src/controllers/eventController.js` (`createEvent`, `updateEvent`, `deleteEvent`)
  - `backend/src/services/eventTransaction.js` (`transaction`)
  - `backend/src/middleware/loginRateLimiter.js` (`resolveClientIp`)
  - `backend/src/middleware/proposalDocumentUpload.js` (baris 78 — sanitasi 1 baris log saja)
  - `backend/src/server.js` (opsional konfigurasi `TRUST_PROXY` jika disetel via env)
  - `backend/src/scripts/testPhase2AccountSecurity.js`, `backend/src/scripts/testPhase3Events.js`

### 4. Tujuan Implementasi
1. Menghilangkan risiko connection-pool starvation & row lock panjang saat edit poster (`PUT /api/events/:id`).
2. Menutup kebocoran detail SQL/internal pada error log dan mencegah `db.release()` setelah `db.destroy()`.
3. Menutup celah bypass IP rate limiter melalui spoofing header `X-Forwarded-For`.
4. Memastikan `DELETE /api/events/:id` yang berhasil selalu menjadwalkan pembersihan poster terkelola melalui `event_poster_cleanup` dan membersihkan file yatim setelah commit, tanpa menyentuh URL eksternal atau mengubah FK `proposals`.

### 5. Lingkup Pengerjaan
- Refactor urutan `stagePoster(req.file)` di `updateEvent` (`eventController.js`) agar berjalan sebelum `transaction(...)` (mengikuti pola `createEvent`).
- Tambahkan `enqueuePoster(db, current.poster_event)` dalam transaksi `deleteEvent` dan `await drainPosterCleanup()` sesudah commit.
- Ganti `console.error(..., error)` pada `eventController.js:206,227` dan `proposalDocumentUpload.js:78` dengan `logSafeServerError(...)`.
- Tambahkan guard `destroyed` di `eventTransaction.js` sebelum memanggil `db.release()`.
- Ubah `resolveClientIp` di `loginRateLimiter.js` agar menggunakan `req.ip || req.socket?.remoteAddress || 'unknown'` (hanya mempercayai proxy jika Express `trust proxy` diaktifkan lewat env `TRUST_PROXY`).
- Tambahkan kasus uji `T-NEW-03`, `T-NEW-04`, dan `T-NEW-05`.

### 6. Bagian yang Tidak Boleh Diubah
- **JANGAN mengubah FK `proposals_ibfk_1` (`ON DELETE CASCADE`), tabel `proposals`, atau menambah endpoint arsip** — keputusan retensi `P3.3` dikerjakan terpisah pada Prompt 4 setelah persetujuan tim!
- Jangan mengubah kode Flutter (`mobile/**`).
- Jangan mengubah kontrak respons HTTP (`200`, `201`, `400`, `401`, `403`, `404`, `409`, `413`, `429`, `503 COMMIT_UNCERTAIN`).
- Jangan mereset database development `spontan_db`.
- Jangan menjalankan `git commit`, `git push`, atau `git merge`.

### 7. Instruksi Implementasi
1. **Perbaiki `backend/src/services/eventTransaction.js`:**
   - Tambahkan `let destroyed = false;` sebelum `try`.
   - Setiap kali `db.destroy()` dipanggil (saat `committing` gagal atau `rollback()` melempar error), set `destroyed = true`.
   - Di blok `finally`, panggil `if (!destroyed) db.release();`.
2. **Perbaiki `backend/src/controllers/eventController.js`:**
   - Impor `logSafeServerError` dari `../config/runtimeConfig`.
   - Ganti `console.error('Gagal menyimpan foto poster event:', error)` (baris 206) dan `console.error('Gagal menyimpan event:', error)` (baris 227) dengan `logSafeServerError('EventPosterStage', error)` dan `logSafeServerError('EventCreate', error)`.
   - Pada `updateEvent`:
     - Sebelum `transaction(...)`: jika `req.file && Object.hasOwn(req.body || {}, 'poster_event')`, lempar `invalid('Pilih satu perubahan poster: foto atau URL/null.')`.
     - Jika `req.file`, jalankan `uploadedPoster = await stagePoster(req.file)` di dalam `try/catch` (dengan `logSafeServerError('EventPosterStage', error)` -> `EventError(503, ...)`) **sebelum** membuka `transaction(...)`.
     - Di dalam `transaction(async (db) => ...)`, setelah `lockEvent`, `checkProposalStatus`, dan `normalizeInput`: jika `uploadedPoster` ada, set `fields.poster_event = uploadedPoster` dan panggil `await adoptPoster(db, uploadedPoster)`.
     - Pastikan blok `catch` di luar transaksi tetap menjalankan `enqueuePoster(pool, uploadedPoster)` + `drainPosterCleanup()` apabila `!error.commitUncertain` (termasuk ketika `lockEvent` 404, `checkProposalStatus` 403, atau `normalizeInput` 400 gagal!).
   - Pada `deleteEvent`:
     - Tangkap `const current = await lockEvent(db, userId, id);`
     - Setelah `checkProposalStatus(db, id, true)` dan `DELETE FROM events ...`, panggil `await enqueuePoster(db, current.poster_event);` (aman karena `isManagedPoster` mengabaikan `null` & URL eksternal).
     - Setelah `transaction(...)` terkomit sukses, panggil `await drainPosterCleanup();`.
3. **Sanitasi 1 baris log di `backend/src/middleware/proposalDocumentUpload.js`:**
   - Ganti `console.error('Gagal membersihkan dokumen proposal:', error)` (baris 78) dengan `logSafeServerError('ProposalDocCleanup', error)`.
4. **Perbaiki `backend/src/middleware/loginRateLimiter.js`:**
   - Pada `resolveClientIp(req)`, hapus pembacaan mentah `req.headers['x-forwarded-for']` dan gunakan `req.ip || req.socket?.remoteAddress || 'unknown'`.
   - (Opsional) di `server.js`, dukung `if (process.env.TRUST_PROXY) app.set('trust proxy', ...)` secara eksplisit dan terdokumentasi di `.env.example`.
5. **Tambahkan Kasus Uji:**
   - `T-NEW-03`: uji `POST /api/auth/login` dengan header `X-Forwarded-For` acak per request tetap terkena `429` setelah batas percobaan.
   - `T-NEW-04`: uji `PUT /api/events/:id` dengan foto poster saat ditolak `403` (proposal accepted) atau `400` tetap membersihkan file baru dari disk dan menjaga poster lama.
   - `T-NEW-05`: uji `DELETE /api/events/:id` pada event berposter lokal menghapus file fisik dari direktori media uji setelah commit, dan tidak menyentuh event dengan URL eksternal.

### 8. Ketentuan Integrasi
- `childMutation.js` (Modul 2 Dhyva) menggunakan `eventTransaction.js`; pastikan seluruh perilaku transaksi kebutuhan/proposal dan race `DELETE event` vs `submit proposal` tetap identik dan lulus 100%.
- Jangan mengubah perilaku `proposalController.js` atau `proposalDocumentRoutes.js`.

### 9. Instruksi Pengujian
Pastikan MySQL Laragon aktif (gunakan DB uji terisolasi bawaan script, **jangan** reset `spontan_db`), lalu jalankan dari `D:\proyektb\tbpmobindividu\backend`:
1. `npm run test:modul1` (target: 167/167 PASS).
2. `npm run test:readiness` (target: 7/7 PASS).
3. `npm run test:phase2` (target: 100% PASS termasuk `T-NEW-03`).
4. `npm run test:phase3` (target: 100% PASS termasuk `T-NEW-04` dan `T-NEW-05`).
5. `npm run test:phase4` (target: 100% PASS).
6. `npm run test:phase5` (target: 100% PASS).
7. `npm run test:smoke-phase1` (target: 100% PASS).

### 10. Definition of Done
- `stagePoster` pada `updateEvent` dieksekusi di luar transaksi/row lock tanpa risiko pool starvation.
- `eventTransaction.js` tidak pernah memanggil `db.release()` pada koneksi yang sudah di-destroy.
- Tidak ada lagi `console.error(..., error)` mentah di `eventController.js` dan `proposalDocumentUpload.js`.
- Spoofing `X-Forwarded-For` gagal melewati `loginRateLimiter`.
- `DELETE /api/events/:id` membersihkan file poster terkelola setelah commit tanpa meninggalkan file yatim.
- Seluruh 7 suite backend di atas lulus 100%.

### 11. Format Output Implementasi
Berikan laporan terstruktur memuat:
- Daftar file yang diubah.
- Ringkasan perubahan yang dilakukan per file.
- Alasan setiap perubahan (merujuk `TEMUAN-04` & `TEMUAN-01` bagian cepat).
- Hasil pengujian aktual seluruh 7 suite backend (angka pass/fail).
- Dampak terhadap Modul 2 (Dhyva) dan Modul 3 (Wanda).
- Pekerjaan yang masih tersisa (khususnya keputusan retensi `P3.3` untuk Prompt 4).
- Pembaruan status Master Task Checklist untuk `P2.5` (Backend), `P3.2`, dan `P3.4` (bagian poster).

### 12. Batasan Pengerjaan
- Hanya kerjakan **Phase 2B & 3A**. Jangan ubah FK `proposals`, jangan ubah kode Flutter, dan jangan lanjut ke Prompt 1 atau Prompt 3 sebelum disetujui.
- Dokumentasikan bila menemukan masalah di luar lingkup tanpa mengubahnya.
```

---

## PROMPT 3 – Phase 4 (`P4.2` & `P4.3` Kode): Perbaikan Urutan Init Notifikasi, Sinkronisasi `EventStore` Deep Link, dan Indikator `event_unavailable`

```markdown
### 1. Judul Prompt
Implementasi Phase 4 (Task P4.2 & P4.3 Bagian Kode) – Perbaikan Urutan `ensureInitialized()` di `NotificationRepository`, Sinkronisasi `EventStore` pada Route Notifikasi, dan Indikator Visual `event_unavailable`

### 2. Konteks Pengerjaan
Audit lanjutan (`TEMUAN-03`) menemukan 3 celah kode pada lapisan notifikasi Modul 1:
1. `mobile/lib/repositories/notification_repository.dart:77-85` (`initLocalStorage`): memanggil `await getStoredOwnerIdAsync()` sebelum `await LocalDatabase.instance.ensureInitialized()`. Jika dipanggil sebelum repo lain membuka SQLite, `LocalDatabase.instance.isReady` masih `false`, sehingga `_owner` jatuh ke `'demo'` dan notifikasi akun nyata tersaring keluar.
2. `mobile/lib/routes/route_generator.dart:64-72`: ketika pengguna mengetuk notifikasi event (`AppRoutes.eventDetail`), `EventDetailScreen(eventId: id)` dibuka tanpa referensi `EventStore` aktif milik `MainNavigationScreen`, sehingga edit/hapus event dari rute notifikasi tidak langsung menyegarkan daftar event di Beranda/Daftar Event sampai resume berikutnya.
3. `mobile/lib/screens/notification_screen.dart:89-220`: field `event_unavailable` yang sudah dipersist ke SQLite v2/v3 oleh `EventReconciler.deleted()` tidak ditampilkan secara visual di UI kartu notifikasi.

### 3. Referensi
- Dokumen Audit: `docs/AUDIT_LANJUTAN_DAN_RENCANA_FINALISASI_MODUL_1_SPONTAN.md` (`TEMUAN-03`, Bagian D & F: `T-NEW-07`).
- Kontrak Notifikasi: `docs/phase4/KONTRAK_NOTIFIKASI_MODUL1_PHASE4.md`.
- File target:
  - `mobile/lib/repositories/notification_repository.dart` (`initLocalStorage`)
  - `mobile/lib/core/services/event_store.dart` (opsional registry `activeSessionStore` ringan yang dipasang/dilepas `MainNavigationScreen`)
  - `mobile/lib/screens/main_navigation_screen.dart`
  - `mobile/lib/routes/route_generator.dart` (`AppRoutes.eventDetail`)
  - `mobile/lib/screens/notification_screen.dart`
  - `mobile/test/phase4_notifications_test.dart`

### 4. Tujuan Implementasi
1. Membuat `NotificationRepository.initLocalStorage()` aman dan deterministik terlepas dari urutan inisialisasi repository di `main.dart`.
2. Memastikan edit/hapus event yang dibuka dari tap notifikasi langsung menyinkronkan `EventStore` aktif di `MainNavigationScreen`.
3. Menampilkan penanda visual jelas pada item notifikasi yang event-nya sudah dihapus (`event_unavailable == true`).

### 5. Lingkup Pengerjaan
- Perbaiki urutan inisialisasi SQLite sebelum baca `storedOwner` di `notification_repository.dart`.
- Hubungkan `RouteGenerator` (`AppRoutes.eventDetail`) ke `EventStore` aktif milik `MainNavigationScreen` secara aman (dilepas pada `dispose` & `signOut`).
- Tambahkan indikator visual (badge/teks muted *"Event tidak tersedia"*) pada kartu notifikasi di `notification_screen.dart` saat `notif['event_unavailable'] == true`.
- Tambahkan tes unit & widget `T-NEW-07` pada `mobile/test/phase4_notifications_test.dart`.

### 6. Bagian yang Tidak Boleh Diubah
- Jangan mengubah versi schema SQLite (`LocalDatabase.dbVersion = 3`) atau struktur tabel `notifications_local`.
- Jangan mengubah proyek Firebase tim (`notifikasi-2411521001`) atau menghapus metode notifikasi proposal Modul 2 (`notifyProposalSubmitted`, `notifyProposalStatusChanged`).
- Jangan mengubah aturan teks popup privat (`NotificationVisibility.private`) atau kontrak H-7 `09.00 Asia/Jakarta`.
- Jangan mengubah backend (`backend/**`) atau menjalankan aksi tulis Git.

### 7. Instruksi Implementasi
1. **Perbaiki `mobile/lib/repositories/notification_repository.dart` (`initLocalStorage`):**
   - Pindahkan pemanggilan `final useSqlite = prefs == null && await LocalDatabase.instance.ensureInitialized();` **sebelum** `final storedOwner = await getStoredOwnerIdAsync();`.
   - Pertahankan seluruh logika normalisasi owner, migrasi satu kali dari `SharedPreferences`, dan isolasi akun (`user != null && storedOwner == '${user.idUser}'`).
2. **Sinkronkan `EventStore` untuk rute `AppRoutes.eventDetail`:**
   - Tambahkan mekanisme binding sesi aktif yang bersih pada `EventStore` (mis. `static EventStore? activeInstance;` yang dipasang di `MainNavigationScreen.initState()` dan hanya dibersihkan pada `MainNavigationScreen.dispose()` bila `identical(EventStore.activeInstance, _events)` serta dibersihkan saat `SessionData.signOut()`).
   - Pada `RouteGenerator.onGenerateRoute` kasus `AppRoutes.eventDetail`, teruskan `events: EventStore.activeInstance` ke `EventDetailScreen(eventId: id, events: EventStore.activeInstance)`.
3. **Tampilkan status `event_unavailable` di `mobile/lib/screens/notification_screen.dart`:**
   - Baca `final isEventUnavailable = notif['event_unavailable'] == true;`.
   - Jika `true`, tampilkan chip/badge kecil bertuliskan `'Event tidak tersedia'` (warna muted/abu-abu) di bawah pesan notifikasi agar pengguna langsung mengetahui statusnya, sambil tetap menjaga handler `onTap` fail-closed.
4. **Tambahkan Pengujian (`T-NEW-07`) di `mobile/test/phase4_notifications_test.dart`:**
   - Uji `NotificationRepository.initLocalStorage()` dipanggil langsung ketika `LocalDatabase` belum terbuka namun `ensureInitialized()` berhasil / terpasang mock DB, memastikan notifikasi milik `owner` tidak jatuh ke `'demo'`.
   - Uji navigasi `AppRoutes.eventDetail` meneruskan `EventStore.activeInstance` dan mutasi `saved`/`deleted` langsung memperbarui store.
   - Uji widget `NotificationScreen` menampilkan indikator `'Event tidak tersedia'` untuk item dengan `event_unavailable: true`.

### 8. Ketentuan Integrasi
- Karena menyentuh `notification_repository.dart` dan `notification_screen.dart` (shared dengan Dhyva), pastikan seluruh metode publik & tampilan notifikasi proposal (`accepted`, `rejected`, `submitted`) tidak berubah dan seluruh tes Modul 2 lulus.

### 9. Instruksi Pengujian
Jalankan dari `D:\proyektb\tbpmobindividu\mobile`:
1. `flutter analyze --no-pub` (harus 0 issue).
2. `flutter test --no-pub --concurrency=1` (seluruh test termasuk `phase4_notifications_test.dart` dan `modul2_*_test.dart` harus 100% PASS).

### 10. Definition of Done
- `NotificationRepository.initLocalStorage()` memanggil `ensureInitialized()` sebelum `getStoredOwnerIdAsync()`.
- Edit/hapus event dari jalur tap notifikasi langsung memperbarui `EventStore` aktif tanpa menunggu resume.
- Kartu notifikasi menampilkan penanda `'Event tidak tersedia'` untuk event terhapus.
- `flutter analyze` bersih dan seluruh `flutter test` PASS.
- Catat secara jujur bahwa pembuktian cold-start tap native & OEM perangkat (`T-E2E-02`) masih akan dieksekusi pada Prompt 5 (jangan centang `P4-DoD` sebelum diuji di HP fisik).

### 11. Format Output Implementasi
Berikan laporan terstruktur memuat:
- Daftar file yang diubah.
- Ringkasan perubahan yang dilakukan.
- Alasan perubahan (`TEMUAN-03`).
- Hasil pengujian aktual.
- Dampak terhadap Modul 2 (Dhyva) dan Modul 3 (Wanda).
- Pekerjaan yang masih tersisa (bukti native cold-start tap & OEM di Prompt 5).
- Pembaruan status Master Task Checklist untuk `P4.2` (bagian kode selesai, bagian native menunggu Prompt 5).

### 12. Batasan Pengerjaan
- Hanya kerjakan perbaikan kode Phase 4 (`TEMUAN-03`). Jangan langsung menjalankan QA perangkat (Prompt 5) atau mengubah kebijakan retensi (Prompt 4).
```

---

## PROMPT 4 – Phase 3B (`P3.3` & `P3.4` Retensi): Implementasi Kebijakan Hapus & Retensi Event Setelah Keputusan Tim

> **PRASYARAT WAJIB:** Jangan jalankan prompt ini sebelum **Anggun, Dhyva, dan Wanda** menyepakati keputusan final tabel 9 kasus `P3.3` (rekomendasi audit: **Opsi A — Soft Archive `archived_at` untuk event berhistori `Rejected`/`Cancelled`, hard delete untuk event tanpa proposal**). Sisipkan keputusan resmi tim pada bagian `[KEPUTUSAN_TIM_P3_3]` sebelum menjalankan prompt.

```markdown
### 1. Judul Prompt
Implementasi Phase 3B (Task P3.3 & P3.4 Bagian Retensi) – Penerapan Keputusan Retensi Hapus/Arsip Event (`Rejected`/`Cancelled`), Migrasi Aditif, dan Cleanup Media/PDF Terkoordinasi

### 2. Konteks Pengerjaan
Pada `docs/AUDIT_LANJUTAN_DAN_RENCANA_FINALISASI_MODUL_1_SPONTAN.md` (`TEMUAN-01`), penghapusan event pada `DELETE /api/events/:id` masih bergantung pada `FOREIGN KEY (id_event) REFERENCES events(id_event) ON DELETE CASCADE` di tabel `proposals`, sehingga menghapus event berhistori `Rejected`/`Cancelled` ikut menghapus permanen riwayat dan `alasan_pembatalan`.
Keputusan resmi tim (Anggun, Dhyva, Wanda) untuk `P3.3` adalah:
`[KEPUTUSAN_TIM_P3_3: misal Opsi A — Soft Archive (archived_at) untuk event dengan proposal Rejected/Cancelled (disposition: 'archived'), Hard Delete + cleanup poster untuk event Draft tanpa proposal (disposition: 'deleted'), tetap tolak 403 untuk Pending/Accepted]`

### 3. Referensi
- Dokumen Audit: `docs/AUDIT_LANJUTAN_DAN_RENCANA_FINALISASI_MODUL_1_SPONTAN.md` (`TEMUAN-01`, Bagian D & F: `T-NEW-06`).
- Tabel Keputusan P3.3: `docs/phase3/KONTRAK_EVENT_POSTER_PHASE3.md:63-85`.
- File target (sesuaikan dengan keputusan final tim):
  - `backend/src/scripts/initDb.js` & skrip migrasi aditif baru (mis. `backend/src/scripts/migratePhase3Retention.js`)
  - `backend/src/controllers/eventController.js` (`readEvents`, `deleteEvent`, `updateEvent`)
  - `backend/src/controllers/proposalController.js` & `backend/src/controllers/kebutuhanController.js` (pastikan event arsip tidak menerima mutasi baru namun histori tetap terbaca)
  - `mobile/lib/core/services/event_reconciler.dart` & `mobile/lib/repositories/proposal_repository.dart` (bedakan `disposition: 'archived'` vs `'deleted'`)
  - `backend/src/scripts/testPhase3Events.js`, `testPhase5Integration.js`, `mobile/test/phase3_event_contract_test.dart`
  - `docs/phase3/KONTRAK_EVENT_POSTER_PHASE3.md`

### 4. Tujuan Implementasi
Menerapkan kebijakan retensi `P3.3` yang disetujui Anggun, Dhyva, dan Wanda secara atomik di backend, migrasi DB aditif, dan rekonsiliasi Flutter sehingga tidak ada histori proposal wajib (`Rejected`/`Cancelled` + `alasan_pembatalan`) yang hilang saat event dihapus/diarsipkan.

### 5. Lingkup Pengerjaan
- Dokumentasikan keputusan final 9 kasus pada `docs/phase3/KONTRAK_EVENT_POSTER_PHASE3.md`.
- Tambahkan migrasi aditif non-destruktif dan integrasikan ke `initDb.js` (tanpa mengubah runtime auth release melakukan `ALTER`).
- Terapkan logika `disposition: 'archived'` vs `'deleted'` pada `DELETE /api/events/:id` dan proteksi mutasi pada event terarsip.
- Selaraskan `EventReconciler` Flutter agar histori proposal dari event terarsip tetap muncul di tab Proposal/Tracking sementara event hilang dari daftar aktif.
- Tambahkan tes otomatis menyeluruh (`T-NEW-06`) untuk seluruh 9 kombinasi status proposal.

### 6. Bagian yang Tidak Boleh Diubah
- Pertahankan guard `403` untuk proposal `Pending`/`Accepted` dan fail-closed `503` jika tabel `proposals` hilang.
- Pertahankan protokol transaksi parent-first locking (`READ COMMITTED`) dan `COMMIT_UNCERTAIN` (`503`).
- Jangan menghapus data nyata di `spontan_db` atau menjalankan migrasi destruktif yang menghapus baris histori eksisting.
- Jangan mengubah kontrak auth/session Phase 2 atau notifikasi H-7 Phase 4 (pastikan event terarsip juga membatalkan jadwal H-7).

### 7. Instruksi Implementasi
1. Catat seluruh 9 baris keputusan final beserta pemilik persetujuan pada `docs/phase3/KONTRAK_EVENT_POSTER_PHASE3.md`.
2. Bila memakai **Opsi A (Soft Archive)**:
   - Tambahkan kolom nullable `archived_at DATETIME(3) NULL` pada tabel `events` melalui skrip migrasi aditif idempoten dan `initDb.js`.
   - Perbarui `readEvents` (`GET /api/events`) agar mengecualikan `archived_at IS NOT NULL` dari daftar aktif (serta cegah `updateEvent`/mutasi `kebutuhan`/`proposal` baru pada event terarsip dengan `404`/`409` yang konsisten).
   - Pada `deleteEvent`: tetap jalankan `lockEvent` & `checkProposalStatus(db, id, true)` (`Pending`/`Accepted` -> `403`). Cek apakah event memiliki histori proposal yang wajib diretensi (`Rejected`/`Cancelled` atau sesuai tabel keputusan):
     - Jika wajib diretensi: set `archived_at = UTC_TIMESTAMP(3)`, kembalikan `200` dengan `data: { id_event: id, disposition: 'archived' }`, dan pertahankan baris `proposals` + PDF histori.
     - Jika diizinkan hard delete: hapus baris `events`, jadwalkan `enqueuePoster(db, current.poster_event)`, dan jalankan `drainPosterCleanup()` sesudah commit.
   - Di Flutter (`ApiService.deleteEvent`, `EventStore.deleted`, `EventReconciler.deleted`): terima `disposition` dari server; bila `'archived'`, batalkan jadwal H-7 & keluarkan dari daftar event aktif namun **jangan** menghapus histori `Rejected`/`Cancelled` di `ProposalRepository`!
3. Bila tim memilih opsi lain (`Opsi B` atau `Opsi C`), ikuti spesifikasi persetujuan tertulis tim secara persis.
4. Tambahkan tes otomatis `T-NEW-06` yang memverifikasi seluruh 9 baris tabel keputusan di backend & Flutter.

### 8. Ketentuan Integrasi
- Query `GET /api/proposals` (Dhyva/Wanda) tetap menampilkan `event_name` dan `alasan_pembatalan` untuk proposal pada event terarsip.
- `GET /api/proposal-documents/:filename` tetap dapat membuka PDF milik owner pada proposal historis yang diretensi.
- Kompatibel dengan TiDB Cloud (tidak memakai trigger MySQL, DDL standar InnoDB/utf8mb4).

### 9. Instruksi Pengujian
Jalankan seluruh suite dengan MySQL Laragon aktif:
1. Backend: `npm run test:modul1`, `npm run test:readiness`, `npm run test:phase2`, `npm run test:phase3`, `npm run test:phase4`, `npm run test:phase5`, `npm run test:smoke-phase1`.
2. Flutter: `flutter analyze --no-pub`, `flutter test --no-pub --concurrency=1`.
3. Verifikasi eksplisit: 9 kasus tabel keputusan `T-NEW-06` lulus, 0 file poster yatim untuk hard delete, dan histori `Cancelled` + `alasan_pembatalan` + PDF tetap utuh untuk kasus retensi.

### 10. Definition of Done
- Tabel keputusan `P3.3` disetujui 3 anggota tim dan terdokumentasi.
- Seluruh 9 kasus `T-NEW-06` lulus di backend & Flutter.
- Tidak ada histori proposal wajib yang hilang maupun file poster yatim saat DELETE/Archive.
- Tidak ada regresi pada Modul 2 dan Modul 3.

### 11. Format Output Implementasi
Berikan laporan terstruktur memuat:
- Daftar file yang diubah.
- Ringkasan perubahan DDL/API/Flutter.
- Alasan perubahan (`TEMUAN-01`).
- Hasil pengujian aktual seluruh suite backend & Flutter.
- Dampak terhadap Modul 2 (Dhyva) dan Modul 3 (Wanda).
- Pekerjaan yang masih tersisa.
- Pembaruan Master Task Checklist untuk `P3.3` dan `P3.4`.

### 12. Batasan Pengerjaan
- Hanya kerjakan **Phase 3B (`P3.3` & `P3.4`)**. Jangan lanjut ke fase lain sebelum disetujui.
```

---

## PROMPT 5 – Phase 5A (`P5.1`, `P2-DoD`, `P3.5`, `P4-DoD`): Uji Ulang MySQL Laragon & QA End-to-End Android Fisik

```markdown
### 1. Judul Prompt
Implementasi & Verifikasi Phase 5A (Task P5.1, P2-DoD, P3.5, P4-DoD) – Uji Ulang Seluruh Suite Backend MySQL Laragon dan Eksekusi QA End-to-End pada Perangkat Android Fisik

### 2. Konteks Pengerjaan
Setelah perbaikan kode mandiri pada Prompt 1, Prompt 2, dan Prompt 3 selesai, masih terdapat dua kekosongan bukti kritis:
- **`TEMUAN-02` (`P5.1`, `P2-DoD`, `P3.5`):** Belum ada bukti eksekusi QA UI end-to-end pada perangkat fisik Android 16 (`2602DPT53G`, API 36) untuk APK kandidat terbaru (`com.spontan.spontan.phase5qa`).
- **`TEMUAN-03` (`P4.2`, `P4.3`):** Cold-start notification tap native dan verifikasi perilaku alarm H-7 di perangkat OEM belum tuntas.
- **`TEMUAN-10` (lokal):** 5 suite backend HTTP+MySQL lokal perlu dijalankan ulang di atas MySQL Laragon aktif pasca-perbaikan Prompt 2.

### 3. Referensi
- Dokumen Audit: `docs/AUDIT_LANJUTAN_DAN_RENCANA_FINALISASI_MODUL_1_SPONTAN.md` (`TEMUAN-02`, `TEMUAN-03`, `TEMUAN-10`, Bagian F: `T-E2E-01`, `T-E2E-02`).
- Panduan QA Phase 5: `docs/phase5/QA_ANDROID_INTEGRASI_PHASE5.md`.
- Kontrak Notifikasi Phase 4: `docs/phase4/KONTRAK_NOTIFIKASI_MODUL1_PHASE4.md`.
- Script & tools: `backend/src/scripts/phase5QaServer.js`, `mobile/tool/phase5_android_ui.ps1`, `mobile/tool/phase5_candidate.ps1`.

### 4. Tujuan Implementasi
Mendapatkan bukti pengujian nyata (bukan mock) yang lengkap dan tersanitasi pada MySQL Laragon + perangkat Android fisik API 36 untuk menutup `P2-DoD`, `P3.5`, `P4-DoD`, dan `P5.1`.

### 5. Lingkup Pengerjaan
- Verifikasi MySQL Laragon aktif dan jalankan ulang seluruh 7 suite backend (`test:modul1`, `test:readiness`, `test:smoke-phase1`, `test:phase2`, `test:phase3`, `test:phase4`, `test:phase5`) tanpa menyentuh `spontan_db`.
- Bangun ulang APK debug utama (`com.spontan.spontan`) dan APK QA (`com.spontan.spontan.phase5qa`), verifikasi `applicationId` dan checksum SHA-256.
- Pasang APK QA di perangkat fisik Android 16 (via ADB jika *Install via USB* aktif, atau pandu pemasangan manual dari `/sdcard/Download/spontan-phase5-qa.apk`).
- Jalankan server QA terisolasi (`phase5QaServer.js` port `5059`, `adb reverse tcp:5059 tcp:5059`) dan eksekusi seluruh matriks QA (`T-E2E-01` & `T-E2E-02`).
- Perbarui dokumen bukti `docs/phase5/QA_ANDROID_INTEGRASI_PHASE5.md`, `docs/phase4/KONTRAK_NOTIFIKASI_MODUL1_PHASE4.md`, dan `docs/MASTER_VERIFICATION.json` (tanpa menyimpan JWT, password, atau data pribadi).

### 6. Bagian yang Tidak Boleh Diubah
- Jangan mereset atau menulis data QA ke `spontan_db` (hanya gunakan `spontan_phase5_android_test` dan DB temporer `*_test`).
- Jangan mengubah fitur/source code kecuali jika ditemukan bug runtime nyata saat pengujian HP (bila ada bug, laporkan dulu atau perbaiki minimal dengan uji regresi penuh).
- Jangan memalsukan status PASS untuk skenario OEM yang dibatasi OS (catat jujur kondisi baterai *Unrestricted* vs default OEM).
- Jangan merekam screenshot berisi token, password, atau aplikasi pribadi pengguna.

### 7. Instruksi Implementasi
1. **Jalankan seluruh suite otomatis backend & Flutter:**
   - Pastikan `127.0.0.1:3306` aktif; jalankan seluruh 7 script uji backend + `flutter analyze --no-pub` + `flutter test --no-pub --concurrency=1`.
2. **Build ulang APK kandidat terbaru:**
   - Build APK utama (`ORG_GRADLE_PROJECT_PHASE5QA=false`, `ORG_GRADLE_PROJECT_PHASE4PROBE=false`, target `lib/main.dart`) dan APK QA (`ORG_GRADLE_PROJECT_PHASE5QA=true`, target `lib/main_qa_phase5.dart`).
   - Catat checksum SHA-256 ke `docs/phase5/APK_ARTIFACTS.json`.
3. **Eksekusi Matriks QA Android Fisik (`T-E2E-01`):**
   - Akun sintetis A (`qa.phase5.a@test.invalid`) & B (`qa.phase5.b@test.invalid`):
     1. Login A -> cek Beranda (0 dummy score) & Profil (identitas aktual + pull-to-refresh).
     2. Buat Event + uji izin kamera ditolak lalu diizinkan -> ambil foto kamera / pilih galeri -> simpan -> cek poster tampil & file ada di folder media QA.
     3. Edit Event (judul, kategori/audiens, status `Draft -> Aktif`, ganti poster, lepas poster) -> verifikasi matching P1/P2/P3 berubah & file poster lama dibersihkan.
     4. Restart penuh aplikasi (swipe away & buka ulang) -> verifikasi Android Keystore memulihkan sesi A dan SQLite v3 mempertahankan riwayat/read-state.
     5. Offline (hentikan server QA / matikan reverse sejenak) -> verifikasi pesan/snapshot jujur -> reconnect & refresh.
     6. Uji JWT expiry di UI -> verifikasi logout otomatis satu kali ke Login dengan pesan aman.
     7. Logout A -> Login B -> verifikasi nol data/event/proposal/notifikasi akun A muncul di B.
     8. Hapus event berposter -> verifikasi hilang di UI, hilang di MySQL QA, file poster terhapus dari disk, dan notifikasi terkait menampilkan penanda *"Event tidak tersedia"*.
4. **Eksekusi Verifikasi Notifikasi Native (`T-E2E-02`):**
   - Uji cold-start tap notifikasi event dari keadaan app terminated -> pastikan membuka detail event akun aktif dan menandai dibaca setelah sesi siap.
   - Uji jadwal H-7 pada mode baterai *Unrestricted* (dan catat perbedaan dengan default OEM `power_pending` secara objektif).
5. **Perbarui dokumen bukti tersanitasi** (`QA_ANDROID_INTEGRASI_PHASE5.md`, `KONTRAK_NOTIFIKASI_MODUL1_PHASE4.md`, `MASTER_VERIFICATION.json`).

### 8. Ketentuan Integrasi
- Gunakan package terpisah `com.spontan.spontan.phase5qa` agar aplikasi utama tim & proyek Firebase bersama tidak tercemar data sintetis.
- Verifikasi pula dari UI bahwa alur Modul 2 (tambah kebutuhan, buat draft proposal + PDF, preview PDF privat) dan Modul 3 (matching di detail event) berjalan mulus dari event yang dibuat di Modul 1.

### 9. Instruksi Pengujian
- Seluruh 7 suite backend + `flutter analyze` + `flutter test` + seluruh 8 skenario `T-E2E-01` + 2 skenario `T-E2E-02`.

### 10. Definition of Done
- Seluruh 7 suite backend & seluruh Flutter test lulus 100% pada kandidat pasca-perbaikan.
- APK QA terpasang dan seluruh skenario `T-E2E-01` lulus di HP fisik API 36 dengan bukti agregat DB & media tersanitasi.
- Cold-start tap native terbukti (`P4.2`), dan perilaku/batasan OEM `P4.3` tercatat jujur.
- Tidak ada kebocoran token/password/data pribadi pada dokumen bukti.

### 11. Format Output Implementasi
Berikan laporan terstruktur memuat:
- Daftar file bukti/kode (jika ada bugfix) yang diubah.
- Ringkasan hasil eksekusi 7 suite backend + Flutter + QA perangkat.
- Alasan setiap perubahan.
- Tabel hasil PASS/FAIL per skenario `T-E2E-01` & `T-E2E-02` (beserta temuan bug perangkat bila ada).
- Dampak terhadap Modul 2 dan Modul 3.
- Pekerjaan yang masih tersisa (koordinasi tim `P3.3`, `P5.2`, `P5.3`).
- Pembaruan Master Task Checklist (`P2-DoD`, `P3.5`, `P4.2`, `P4.3`, `P4-DoD`, `P5.1`).

### 12. Batasan Pengerjaan
- Fokus pada eksekusi QA lokal & perangkat fisik (`Phase 5A`). Jangan mengklaim `P5.2`, `P5.3`, atau `P6.2` lulus. Jangan lakukan `git push`/`merge`.
```

---

## PROMPT 6 – Phase 5B (`P5.2` & `P5.3`): Integrasi Gabungan Modul 2 (Dhyva) & Backend Bookmark Modul 3 (Wanda)

> **PRASYARAT WAJIB:** Jalankan prompt ini setelah (a) catatan review Dhyva terhadap 13 file Modul 2/bersama tersedia (`P5.2`), dan/atau (b) endpoint + schema `sponsor_tersimpan` dari branch Wanda tersedia (`P5.3`). Bisa dijalankan terpisah (bagian Dhyva dulu bila backend Wanda belum siap).

```markdown
### 1. Judul Prompt
Implementasi & Integrasi Phase 5B (Task P5.2 & P5.3) – Penyelarasan Hasil Review 13 File Modul 2 Bersama Dhyva dan Integrasi Backend Bookmark `sponsor_tersimpan` Bersama Wanda

### 2. Konteks Pengerjaan
Audit lanjutan mencatat dua gate integrasi antarmodul yang masih terbuka:
- **`TEMUAN-07` (`P5.2` — Bersama Dhyva):** 13 file Modul 2/bersama (`kebutuhanController.js`, `proposalController.js`, `proposalDocumentUpload.js`, `proposalRoutes.js`, `kebutuhan_repository.dart`, `notification_repository.dart`, `proposal_repository.dart`, `sponsor_repository.dart`, `daftar_kebutuhan_screen.dart`, `form_kebutuhan_screen.dart`, `form_proposal_screen.dart`, `proposal_pdf_preview_screen.dart`, `proposal_screen.dart`) berubah `+870/-333` baris dan `/simulate-status` default `404`. Diperlukan verifikasi gabungan, penanganan masukan Dhyva, dan pencatatan sign-off.
- **`TEMUAN-08` (`P5.3` — Bersama Wanda):** `SponsorRepository.remoteBookmarkFetcher` masih stub in-memory karena backend `sponsor_tersimpan` belum ada pada `origin/progress1-wanda` (`00ac205`). Setelah Wanda menyediakan kontrak endpoint & schema, klien Flutter perlu disambungkan dan diuji lintas akun.

Masukkan masukan spesifik tim sebelum eksekusi:
- Catatan review Dhyva (`P5.2`): `[ISI_CATATAN_REVIEW_DHYVA]`
- Kontrak API / branch Wanda (`P5.3`): `[ISI_KONTRAK_API_BOOKMARK_WANDA_ATAU_TULIS_BELUM_TERSEDIA]`

### 3. Referensi
- Dokumen Audit: `docs/AUDIT_LANJUTAN_DAN_RENCANA_FINALISASI_MODUL_1_SPONTAN.md` (`TEMUAN-07`, `TEMUAN-08`, Bagian D & F: `T-REG-M2`, `T-REG-M3`).
- Paket Review & Matriks Kepemilikan: `docs/phase6/PAKET_REVIEW_MODUL1.md:33-50`.
- File terkait:
  - 13 file bersama Modul 2/3 (lihat `git diff --stat HEAD`)
  - `mobile/lib/core/services/api_service.dart`
  - `mobile/lib/repositories/sponsor_repository.dart`
  - `mobile/lib/screens/profile_screen.dart`, `saved_sponsors_screen.dart`
  - `mobile/test/phase5_integration_contract_test.dart`, `mobile/test/modul2_*_test.dart`, `mobile/test/modul3_matching_and_proposal_test.dart`

### 4. Tujuan Implementasi
1. Menyelesaikan seluruh penyesuaian hasil review Dhyva pada 13 file bersama tanpa menurunkan jaminan keamanan (parent-first lock, PDF privat, SQLite v3, isolasi owner).
2. Jika backend bookmark Wanda sudah tersedia, menyambungkan `SponsorRepository.remoteBookmarkFetcher` (serta mutasi bookmark/catatan) ke API `sponsor_tersimpan` Wanda sehingga data bookmark persisten lintas restart dan terisolasi per akun.

### 5. Lingkup Pengerjaan
- Terapkan penyesuaian yang disepakati dengan Dhyva pada area Modul 2/bersama (dan verifikasi dokumentasi `ENABLE_TEST_TOOLS=true` untuk pengujian simulasi sponsor).
- Jika backend Wanda tersedia: tambahkan method HTTP bookmark di `ApiService`, hubungkan `SponsorRepository.instance.remoteBookmarkFetcher` pada inisialisasi aplikasi/sesi, dan perbarui tes `T-REG-M3`.
- Jalankan uji regresi lengkap Modul 1, Modul 2, dan Modul 3, lalu catat hasil sign-off pada `docs/phase5/QA_ANDROID_INTEGRASI_PHASE5.md`.

### 6. Bagian yang Tidak Boleh Diubah
- Jangan melemahkan proteksi PDF privat (`/api/proposal-documents/:filename` tetap wajib JWT + owner match), parent-first locking (`childMutation.js`), atau isolasi sesi (`sessionEpoch` + `owner_user_id`).
- Jangan menurunkan versi SQLite lokal (`dbVersion = 3`).
- Jangan membuat backend Modul 3 secara sepihak jika Wanda belum menyediakan kontrak/endpoint resminya.

### 7. Instruksi Implementasi
1. **Bagian P5.2 (Bersama Dhyva):**
   - Tinjau setiap poin `[ISI_CATATAN_REVIEW_DHYVA]` terhadap 13 file terdampak.
   - Terapkan penyesuaian yang disetujui sambil mempertahankan seluruh uji keamanan (`test:phase5`, `phase5_integration_contract_test.dart`, `modul2_*_test.dart`).
   - Pastikan dokumentasi penggunaan `ENABLE_TEST_TOOLS=true` (khusus dev/test lokal) jelas di `backend/.env.example` dan catatan QA.
2. **Bagian P5.3 (Bersama Wanda — hanya jika backend Wanda sudah tersedia):**
   - Baca kontrak endpoint `sponsor_tersimpan` dari Wanda (path, payload JSON, auth Bearer JWT, status HTTP).
   - Tambahkan fungsi API bookmark di `mobile/lib/core/services/api_service.dart` dengan pengecekan `sessionEpoch` & `401` seperti endpoint lainnya.
   - Sambungkan `SponsorRepository.instance.remoteBookmarkFetcher` pada bootstrap/sesi (`main.dart` / `SessionData`), pastikan guard `item.idUser == uid && EventCacheScope.isVisible(item.idEvent)` tetap aktif.
   - Uji skenario bookmark akun A -> restart app -> bookmark tetap muncul di `ProfileScreen` & `SavedSponsorsScreen` -> logout -> login B -> bookmark A tidak muncul -> hapus event -> bookmark terkait ter-prune.
   - Jika backend Wanda belum tersedia, tandai jujur `P5.3` tetap `BLOCKED` dan jangan menulis kode tiruan/dummy.

### 8. Ketentuan Integrasi
- Seluruh shared contracts (`AuthStorage`, `SessionData`, `EventCacheScope`, `LocalDatabase`, `eventTransaction.js`) harus tetap kompatibel untuk ketiga modul secara simultan.

### 9. Instruksi Pengujian
1. Backend: `npm run test:modul1`, `npm run test:readiness`, `npm run test:phase2`, `npm run test:phase3`, `npm run test:phase4`, `npm run test:phase5`, `npm run test:smoke-phase1`.
2. Flutter: `flutter analyze --no-pub`, `flutter test --no-pub --concurrency=1` (termasuk `T-REG-M2` dan `T-REG-M3`).
3. Uji integrasi manual lintas modul pada perangkat/emulator bersama Dhyva & Wanda.

### 10. Definition of Done
- Dhyva menandatangani review 13 file bersama (`P5.2` = DONE) dan seluruh suite Modul 2 lulus 100%.
- (Jika backend Wanda tersedia) integrasi bookmark persisten & tracking lulus `T-REG-M3` dan ditandatangani Wanda (`P5.3` = DONE); jika belum tersedia, status `BLOCKED` dicatat objektif.
- Dokumen `docs/phase5/QA_ANDROID_INTEGRASI_PHASE5.md` diperbarui dengan bukti hasil uji.

### 11. Format Output Implementasi
Berikan laporan terstruktur memuat:
- Daftar file yang diubah.
- Perubahan yang dilakukan untuk P5.2 dan/atau P5.3.
- Alasan perubahan (`TEMUAN-07`, `TEMUAN-08`).
- Hasil pengujian aktual (`T-REG-M2`, `T-REG-M3`, dan seluruh suite regresi).
- Dampak terhadap Modul 1, Modul 2, dan Modul 3.
- Pekerjaan yang masih tersisa.
- Pembaruan Master Task Checklist untuk `P5.2`, `P5.3`, dan `P5-DoD`.

### 12. Batasan Pengerjaan
- Hanya kerjakan ruang lingkup integrasi **Phase 5B (`P5.2` & `P5.3`)**. Jangan lanjut ke pembersihan Git/PR (Prompt 7) sebelum disetujui.
```

---

## PROMPT 7 – Phase 6 (`P6.0`, `P6.1`, & `P6.2`): Pembersihan Git/Commit PR, Positive Release Signing, Restore Drill, dan TiDB Gate

> **CATATAN PENTING:** Prompt ini memiliki dua gerbang berurutan:
> - **Sub-tahap 7A (`P6.0` & persiapan `P6.1` — Mandiri Anggun sebelum merge):** Bersihkan working tree Git, buang churn CRLF/LF 5 file registrant, susun commit rapi di branch fitur Modul 1, dan perbarui paket review.
> - **Sub-tahap 7B (`P6.1` signing/restore & `P6.2` TiDB Gate — Bersama Dhyva/Tim):** Hanya dijalankan ketika keystore rilis tim dan cluster TiDB Cloud Dhyva sudah disediakan.

```markdown
### 1. Judul Prompt
Implementasi Phase 6 (Task P6.0, P6.1, & P6.2) – Pembersihan Working Tree & Commit PR Modul 1, Positive Release Signing, Backup/Restore Drill, dan Gate Penerimaan TiDB Cloud

### 2. Konteks Pengerjaan
Berdasarkan audit lanjutan (`TEMUAN-09` & `TEMUAN-10`):
- Working tree `phase1-modul1-baseline` saat ini menumpuk `107` entri uncommitted di atas `4e22637`, termasuk 5 file plugin registrant desktop (`linux/`, `macos/`, `windows/`) yang tidak memiliki diff konten (hanya churn CRLF/LF), sementara branch `main` lokal masih di `13016ce`.
- Guard negatif release signing dan unit test konfigurasi TLS TiDB (`test:readiness` 7/7) sudah lulus, namun **positive release signing dengan keystore tim**, **backup/restore drill DB+media**, dan **penerimaan cluster TiDB Cloud (`TIDB_RELEASE_GATE.md`)** belum pernah dijalankan.

Tentukan mode eksekusi sebelum memulai: `[MODE: 7A_GIT_DAN_PR_ONLY | 7B_SIGNING_RESTORE_DAN_TIDB]`

### 3. Referensi
- Dokumen Audit: `docs/AUDIT_LANJUTAN_DAN_RENCANA_FINALISASI_MODUL_1_SPONTAN.md` (`TEMUAN-09`, `TEMUAN-10`, Bagian F: `T-REL-01`).
- Paket Review & Runbook: `docs/phase6/PAKET_REVIEW_MODUL1.md`, `docs/phase6/DRAFT_PR_MODUL1.md`, `docs/phase6/KONTRAK_DAN_PEMULIHAN.md`, `docs/phase6/TIDB_RELEASE_GATE.md`.

### 4. Tujuan Implementasi
- **Mode 7A (`P6.0` + pra-PR `P6.1`):** Menghasilkan branch PR Modul 1 dengan commit bersih, bebas churn CRLF/LF, bebas file rahasia/sementara, sinkron terhadap `origin/main`, dan seluruh bukti uji merujuk langsung pada commit SHA final.
- **Mode 7B (`P6.1` rilis + `P6.2` TiDB):** Membuktikan APK release bertanda tangan keystore tim, prosedur backup/restore DB+media, dan seluruh checklist `TIDB_RELEASE_GATE.md` pada cluster TiDB Cloud nyata.

### 5. Lingkup Pengerjaan
- **Mode 7A:**
  - Pulihkan 5 file registrant desktop yang hanya mengalami churn line-ending (`mobile/linux/flutter/generated_*`, `mobile/macos/Flutter/GeneratedPluginRegistrant.swift`, `mobile/windows/flutter/generated_*`).
  - Audit seluruh file untracked/modified agar tidak ada `.env`, kunci privat, dump DB, APK, log debug, atau folder `filepunyague/`/`.phase4-build/` yang ikut ter-stage.
  - Susun commit terstruktur per kelompok logis pada branch fitur Modul 1 (setelah konfirmasi eksplisit user sebelum setiap `git commit`/`push`).
  - Perbarui `docs/phase6/DRAFT_PR_MODUL1.md`, `PAKET_REVIEW_MODUL1.md`, dan `MASTER_VERIFICATION.json` dengan commit SHA aktual.
- **Mode 7B (hanya bila keystore tim & cluster TiDB tersedia):**
  - Bangun APK release bertanda tangan keystore tim via env vars `SPONTAN_KEYSTORE_PATH`, `SPONTAN_STORE_PASSWORD`, `SPONTAN_KEY_ALIAS`, `SPONTAN_KEY_PASSWORD` (jangan pernah menyimpan atau mencetak rahasia ke repo/log).
  - Lakukan uji instalasi + update APK release pada perangkat uji dan simulasi backup/restore DB+media.
  - Jalankan seluruh matriks uji `docs/phase6/TIDB_RELEASE_GATE.md` (TLS positif + negatif CA/hostname, schema/FK/kolasi, pessimistic `READ COMMITTED`, full-flow A/B) dan isi *"Form hasil target"*.

### 6. Bagian yang Tidak Boleh Diubah
- Jangan pernah melakukan `git push --force`, menulis secret/keystore/credential ke repo atau log, atau menghapus data produksi/pengguna.
- Jangan mengarahkan script uji destruktif lokal (`test:phase2`–`5`, `test:reset-db`) ke cluster TiDB Cloud (guard `assertLocalTestHost` wajib tetap aktif).
- Jangan menimpa dokumen audit historis sebelumnya.

### 7. Instruksi Implementasi
1. **Mode 7A (`P6.0` & persiapan `P6.1`):**
   - Jalankan `git status --short` dan `git diff --ignore-cr-at-eol --stat HEAD -- mobile/linux/ mobile/macos/ mobile/windows/`.
   - Kembalikan 5 file registrant yang memiliki 0 diff konten.
   - Periksa `.gitignore` agar `.env`, `uploads/`, `.phase4-build/`, `.phase6-review/`, `filepunyague/`, dan keystore (`*.jks`, `*.keystore`, `*.p12`) pasti terabaikan.
   - Fetch `origin/main` untuk mengecek apakah ada commit baru dari Dhyva/Wanda; bila ada, laporkan terlebih dahulu sebelum rebase/merge.
   - Susun daftar rencana commit (1. Backend auth/event/poster/transaction, 2. Flutter auth/profile/event/notifications, 3. Automated tests, 4. Docs/review package), minta konfirmasi user, lalu eksekusi commit.
   - Jalankan ulang seluruh suite uji pada commit SHA bersih tersebut dan perbarui `MASTER_VERIFICATION.json` + `DRAFT_PR_MODUL1.md`.
2. **Mode 7B (`P6.1` rilis & `P6.2` TiDB):**
   - Verifikasi ketersediaan env vars signing & cluster TiDB target dari Dhyva.
   - Uji `flutter build apk --release --no-pub --dart-define=SPONTAN_API_BASE_URL=<HTTPS_URL>` dan verifikasi signature dengan `apksigner verify` (tanpa mencetak password).
   - Jalankan simulasi backup/restore DB+media berpasangan pada lingkungan terkontrol dan verifikasi kecocokan hash berkas.
   - Jalankan pengujian positif & negatif TLS (`CA tidak dipercaya`, `hostname tidak cocok`, `DB_SSL_ENABLED=false` ditolak), cek `SHOW CREATE TABLE`, mode transaksi pessimistic `READ COMMITTED`, dan full-flow 7 langkah pada `TIDB_RELEASE_GATE.md`.
   - Isi tabel hasil aktual di `docs/phase6/TIDB_RELEASE_GATE.md`.

### 8. Ketentuan Integrasi
- Pada Mode 7A, jangan push atau buka PR tanpa persetujuan eksplisit user.
- Pada Mode 7B, koordinasikan role migrasi vs role aplikasi TiDB dan jendela pengujian bersama Dhyva dan Wanda.

### 9. Instruksi Pengujian
- Mode 7A: seluruh 7 suite backend (Laragon) + `flutter analyze --no-pub` + `flutter test --no-pub --concurrency=1` + `git status` bersih + verifikasi secret scan.
- Mode 7B: `T-REL-01` (signing verify, install/update APK release, restore hash check, dan seluruh baris uji `TIDB_RELEASE_GATE.md`).

### 10. Definition of Done
- **Mode 7A:** Working tree bersih pada commit SHA terverifikasi, 0 file churn, 0 secret di diff, seluruh suite lokal lulus ulang di atas commit tersebut.
- **Mode 7B:** Release APK bertanda tangan tim terpasang & ter-update normal, restore drill lulus, dan seluruh baris `TIDB_RELEASE_GATE.md` terisi bukti PASS serta ditandatangani Anggun, Dhyva, dan Wanda.

### 11. Format Output Implementasi
Berikan laporan terstruktur memuat:
- Daftar commit / file yang diubah.
- Perubahan yang dilakukan.
- Alasan perubahan (`TEMUAN-09`, `TEMUAN-10`).
- Hasil pengujian aktual (beserta commit SHA / fingerprint yang diuji).
- Dampak terhadap modul lain.
- Pekerjaan yang masih tersisa.
- Pembaruan Master Task Checklist (`P6.0`, `P6.1`, `P6.2`, `P6-DoD`).

### 12. Batasan Pengerjaan
- Hanya kerjakan mode yang dipilih (`7A` atau `7B`). Jangan mengklaim `P6.2` lulus hanya dari hasil Laragon lokal.
```

---

## PROMPT 8 (Bagian H) – Prompt AI untuk Validasi Akhir & Penentuan Kesiapan Merge Modul 1

Gunakan prompt ini **hanya setelah seluruh fase implementasi yang ditargetkan selesai** untuk melakukan audit final independen sebelum merge ke `main`.

```markdown
### Judul Prompt
Audit Validasi Akhir (Final Merge Readiness Gate) – Modul 1 SPONTAN

### Peran & Prinsip Audit
Bertindaklah sebagai auditor kualitas & integrasi independen untuk proyek SPONTAN (`D:\proyektb\tbpmobindividu`). Audit ini bersifat **read-only** (jangan mengubah source code, schema DB, dependency, atau melakukan commit/merge/push). Bersikaplah 100% objektif dan berbasis bukti langsung dari source code, Git, dan eksekusi pengujian aktual.

**Aturan Keras Penentuan Keputusan:**
- **DILARANG** menyatakan proyek `SIAP MERGE` apabila masih terdapat satu pun temuan P0 yang terbuka, pengujian wajib yang gagal, atau pengujian wajib yang belum dijalankan.
- **DILARANG** memberi status `PASS` untuk pengujian yang tidak benar-benar dieksekusi atau tidak memiliki bukti terverifikasi.

### Referensi Utama
1. `docs/AUDIT_LANJUTAN_DAN_RENCANA_FINALISASI_MODUL_1_SPONTAN.md` (Master Task Checklist & `TEMUAN-01` s.d. `TEMUAN-10`).
2. `docs/MASTER_VERIFICATION.json`, `docs/phase5/QA_ANDROID_INTEGRASI_PHASE5.md`, `docs/phase6/PAKET_REVIEW_MODUL1.md`, `docs/phase6/TIDB_RELEASE_GATE.md`.
3. `prd_spontan_v1.1.md` dan `docs/phase1/KEPUTUSAN_KONTRAK_MODUL1_PHASE1.md`.

### Langkah Validasi Wajib
1. **Audit Ulang Master Task Checklist (`P1.1` – `P6.2`):**
   - Periksa satu per satu seluruh task pada `Bagian E` dokumen audit utama beserta Definition of Done masing-masing phase.
   - Verifikasi penutupan seluruh 10 temuan (`TEMUAN-01` s.d. `TEMUAN-10`) secara langsung pada source code dan dokumen bukti.
2. **Perbandingan Kondisi Sebelum vs Sesudah Perbaikan:**
   - Susun tabel perbandingan konkret sebelum vs sesudah untuk: keamanan backend (log, rate limiter, transaksi `updateEvent`, cleanup poster `deleteEvent`), UI Beranda/Profil (nol dummy, warna badge, refresh `/api/auth/me`), manifest & release URL, notifikasi (`NotificationRepository` init, deep link `EventStore`, `event_unavailable`), retensi `P3.3`, bukti Android fisik, kebersihan Git, dan integrasi M2/M3.
3. **Verifikasi Ketiadaan Data Dummy & Integritas Kontrak:**
   - Pindai layar Modul 1 (`home_screen.dart`, `profile_screen.dart`, `event_list_screen.dart`, `event_detail_screen.dart`, `notification_screen.dart`) untuk memastikan tidak ada angka/skor dummy yang menyembunyikan kegagalan integrasi.
   - Verifikasi konsistensi kontrak API & schema MySQL (`initDb.js`, migrasi, controller, model Flutter).
   - Verifikasi tidak ada secret, kredensial, `.env`, atau file churn yang masuk ke diff Git kandidat merge.
4. **Eksekusi Ulang Pengujian Wajib:**
   - Backend (pastikan MySQL Laragon aktif, gunakan DB uji terisolasi tanpa menyentuh `spontan_db`):
     - `npm run test:modul1`
     - `npm run test:readiness`
     - `npm run test:smoke-phase1`
     - `npm run test:phase2`
     - `npm run test:phase3`
     - `npm run test:phase4`
     - `npm run test:phase5`
   - Flutter:
     - `flutter analyze --no-pub`
     - `flutter test --no-pub --concurrency=1` (verifikasi khusus regresi Modul 1, Modul 2 Dhyva `modul2_*_test.dart`, dan Modul 3 Wanda `modul3_matching_and_proposal_test.dart`).
   - Jika salah satu layanan (mis. MySQL Laragon) tidak aktif, nyatakan jujur sebagai `UNVERIFIED` dan **tahan status `SIAP MERGE`**.
5. **Pemeriksaan Regresi & Perlindungan Fitur Anggota Tim:**
   - Pastikan tidak ada fitur Modul 1, Modul 2 (kebutuhan, proposal, PDF privat, notifikasi proposal), maupun Modul 3 (matching P1–P3, katalog, bookmark, tracking/cancel) yang hilang atau rusak akibat perubahan.
   - Verifikasi keberadaan sign-off tertulis Dhyva (`P5.2`), status integrasi Wanda (`P5.3`), dan keputusan retensi 3 pemilik modul (`P3.3`).

### Format Laporan Validasi Akhir
Sajikan laporan terstruktur dalam bahasa Indonesia yang memuat:
1. **Keputusan Akhir Kesiapan Merge:** pilih tegas salah satu — **`SIAP MERGE`**, **`SIAP MERGE BERSYARAT (Dengan Gate Pasca-Merge Terdokumentasi)`**, atau **`BELUM SIAP MERGE (HOLD)`** — disertai alasan berbasis bukti.
2. **Tabel Perbandingan Sebelum vs Sesudah Perbaikan** (untuk `TEMUAN-01` s.d. `TEMUAN-10`).
3. **Status Akhir Master Task Checklist** (`P1.1` – `P6.2` + seluruh DoD).
4. **Hasil Eksekusi Pengujian Aktual** (bedakan tegas: lulus pada audit final ini vs bukti perangkat/eksternal vs belum dijalankan).
5. **Hasil Pemeriksaan Regresi Modul Dhyva (M2) & Wanda (M3)** serta konsistensi kontrak API/DB.
6. **Daftar Celah/Blocker Tersisa** (jika ada) beserta langkah penutupannya.
7. **Daftar Pekerjaan Bersama Pasca-Merge** (mis. provisioning TiDB Cloud `P6.2`, positive release signing keystore tim, sinkronisasi lanjutan dengan Wanda jika disepakati pasca-merge).
```
