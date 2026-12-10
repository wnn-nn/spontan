# Audit dan Rencana Penyempurnaan Branding, Copywriting, serta UX Notifikasi SPONTAN

- **Tanggal Audit:** 10 Desember 2026
- **Direktori Proyek:** `D:\proyektb\tbpmobindividu`
- **Branch / Commit Acuan:** `phase1-modul1-baseline` (`5a8f0c7`)
- **Ruang Lingkup:** Branding identitas aplikasi, ikon notifikasi resmi SPONTAN, standardisasi copywriting seluruh notifikasi aktual, kategori prioritas/channel Android, serta kualitas UX notifikasi (heads-up, notification shade, in-app, navigasi).
- **Status Dokumen:** **TAHAP AUDIT & PERENCANAAN (BELUM ADA PERUBAHAN SOURCE CODE)** — Menunggu persetujuan sebelum implementasi.

---

## Pemisahan Status Temuan (Terverifikasi vs Membutuhkan Konfirmasi)

| Kategori | Status | Penjelasan |
|---|---|---|
| **Temuan Terverifikasi (Bukti Kode & Uji Perangkat)** | Terkonfirmasi 100% | Seluruh analisis nama aplikasi (`SPONTAN QA Phase 5`), aset `logo.png`, `ic_stat_spontan.xml`, copywriting aktual, channel tunggal, routing, bug minor `joined_event_name`, dan pemetaan PRD v1.1 telah diverifikasi langsung dari source code serta hasil uji HP fisik Android 16. |
| **Butir Konfirmasi #1 — `largeIcon` Berwarna pada Notifikasi Android** | Perlu Konfirmasi | Apakah pada kartu notifikasi Android ingin menampilkan **`largeIcon` logo SPONTAN berwarna** (turunan langsung `assets/images/logo.png`) di sisi kanan selain **`smallIcon` monokrom resmi** di status bar & header? (Rekomendasi: **Ya**, agar identitas visual SPONTAN langsung dikenali pengguna di light maupun dark mode). |
| **Butir Konfirmasi #2 — Saluran Notifikasi Berjenjang (2 Channel)** | Perlu Konfirmasi | Apakah pembaruan status event biasa (`Draft`/`Aktif`/`Selesai`) dipindahkan ke channel prioritas default (`spontan_general_updates`, `IMPORTANCE_DEFAULT` — muncul di panel notifikasi tanpa memaksa pop-up mengganggu), sementara **keputusan proposal & pengingat H-7** tetap di channel prioritas tinggi (`spontan_high_importance`, heads-up)? (Rekomendasi: **Ya**, sejalan dengan prinsip prioritas wajar). |
| **Butir Konfirmasi #3 — Deep-Link Rekomendasi Sponsor (`sponsor_matching`)** | Perlu Konfirmasi | Saat notifikasi `sponsor_matching` (yang memiliki `eventId`) ditekan, saat ini `EventDetailScreen` membuka tab pertama (**Info**). Apakah disetujui menambahkan parameter opsional `initialTabIndex: 2` agar langsung membuka tab **Sponsor** (Rekomendasi Sponsor)? (Rekomendasi: **Ya**, non-breaking). |
| **Butir Konfirmasi #4 — Notifikasi In-App saat Mahasiswa Membatalkan Proposal** | Perlu Konfirmasi | Backend (`proposalController.js:340`) mengirim push FCM saat proposal dibatalkan (`cancelled`), namun Flutter `ProposalRepository.cancelProposal` (`proposal_repository.dart:458-502`) belum mencatat riwayat lokal in-app dan `NotificationService._recordScopedMessage` (`notification_service.dart:661-665`) hanya memproses `accepted`/`rejected`. Apakah pembatalan proposal cukup tampil lewat SnackBar + FCM (atau ikut dicatat rapi ke riwayat notifikasi)? |

---

## 1. Ringkasan Kondisi Sistem Notifikasi Saat Ini

Secara teknis, fondasi sistem notifikasi SPONTAN sudah berfungsi end-to-end di perangkat Android 16 (`2602DPT53G`, API 36):

1. **Lapisan Android Native & Izin:**
   - `mobile/android/app/src/main/kotlin/com/spontan/spontan/MainActivity.kt:68-148` menyediakan `MethodChannel('com.spontan.spontan/notification_settings')` untuk membaca status izin aplikasi, status channel Android (`getNotificationStatus`), serta membuka Setelan Notifikasi Aplikasi dan Setelan Channel Android.
   - Permintaan izin notifikasi bersifat kontekstual (tidak lagi memaksa di layar Login/Splash) dan status izin otomatis diperbarui saat aplikasi kembali aktif (`AppLifecycleState.resumed` di `mobile/lib/screens/main_navigation_screen.dart:106-116`).
2. **Lapisan Local Notification, H-7, dan FCM:**
   - `mobile/lib/services/notification_service.dart:140-1190` mengelola `flutter_local_notifications` (channel `spontan_high_importance`), jadwal H-7 `zonedSchedule` (WIB `Asia/Jakarta`), `firebase_messaging`, sinkronisasi token perangkat ke backend (`POST /api/notifications/device-token`), dan revoke token saat logout.
   - `mobile/lib/services/event_notification_coordinator.dart:57-367` mengatur kalkulasi H-7, deteksi perubahan status event, pencegahan duplikasi berbasis `business_key`, dan isolasi `owner_user_id`.
   - `backend/src/services/fcmPushService.js:1-361` menyediakan pengiriman push FCM data-only secara fail-safe (proyek Firebase tim `notifikasi-2411521001`) dengan hook pasca-commit pada `eventController.js:294` dan `proposalController.js:309,340,371`.
3. **Lapisan In-App & Navigasi:**
   - `mobile/lib/repositories/notification_repository.dart:15-454` menyimpan riwayat notifikasi per akun di SQLite (`LocalDatabase`), menyediakan `unreadCount` reaktif untuk Badge di tab **Notifikasi**, serta `claimPresentation()` untuk mencegah popup ganda.
   - `mobile/lib/screens/notification_screen.dart:11-583` menampilkan riwayat terurut terbaru ke lama, waktu relatif dinamis (`3 menit lalu`, `2 jam lalu`), tombol **Tandai semua dibaca**, banner izin ramah, dan indikator `Event tidak tersedia`.
   - `mobile/lib/routes/route_generator.dart:65-76,173-186` dan `notification_service.dart:802-885` memverifikasi token & kepemilikan akun sebelum membuka halaman tujuan (termasuk dari kondisi *cold-start* / aplikasi mati).

**Kesenjangan utama yang ditemukan dalam audit ini** bukan pada kelayakan teknis pengiriman, melainkan pada **kualitas branding, identitas visual ikon, profesionalisme copywriting, kategorisasi prioritas channel, dan konsistensi sapaan/detail produk**.

---

## 2. Penyebab Munculnya Nama `SPONTAN QA Phase 5`

**Status:** Terverifikasi langsung dari konfigurasi Gradle dan AndroidManifest.

### Akar Penyebab Aktual
1. **Aplikasi utama pengguna (`com.spontan.spontan`) sebenarnya SUDAH bernama `SPONTAN`:**
   - `mobile/android/app/src/main/AndroidManifest.xml:8-11`:
     ```xml
     <application
         android:label="SPONTAN"
         android:name="${applicationName}"
         android:icon="@mipmap/ic_launcher" ...>
     ```
   - `mobile/lib/main.dart:49`: `MaterialApp(title: 'SPONTAN', ...)`
2. **Nama `SPONTAN QA Phase 5` berasal dari manifest paket pengujian terisolasi `phase5Qa`:**
   - `mobile/android/app/build.gradle.kts:14-16,42-44,57-61`:
     ```kotlin
     val phase5Qa = providers.gradleProperty("phase5Qa")... == "true"
     if (phase5Qa) {
         sourceSets.getByName("debug").manifest.srcFile("src/phase5Qa/AndroidManifest.xml")
     }
     applicationId = when {
         phase4Probe -> "com.spontan.spontan.phase4probe"
         phase5Qa -> "com.spontan.spontan.phase5qa"
         else -> "com.spontan.spontan"
     }
     ```
   - `mobile/android/app/src/phase5Qa/AndroidManifest.xml:3-6`:
     ```xml
     <application
         android:label="SPONTAN QA Phase 5"
         android:usesCleartextTraffic="true"
         tools:replace="android:label,android:usesCleartextTraffic">
     ```
   - Ketika pengujian fisik Android dilakukan menggunakan APK QA terisolasi (`com.spontan.spontan.phase5qa`, agar tidak menghapus sesi/data aplikasi utama), sistem Android menampilkan `android:label` milik paket QA tersebut (**`SPONTAN QA Phase 5`**) pada header heads-up notification, notification shade, launcher, dan Setelan Android.
3. **Temuan konsistensi penamaan lainnya pada versi pengguna:**
   - Belum tersedia `mobile/android/app/src/main/res/values/strings.xml` dengan `<string name="app_name">SPONTAN</string>`; label masih ditulis langsung sebagai string literal di `AndroidManifest.xml:9`.
   - `mobile/ios/Runner/Info.plist:10,18` masih memakai `Spontan` (`CFBundleDisplayName`) dan `spontan` (`CFBundleName`).
   - `mobile/web/index.html:26,32` dan `mobile/web/manifest.json:2-3` masih memakai huruf kecil `spontan`.
4. **Asal kata `QA` pada judul event `"Konferensi Cloud Unand QA"`:**
   - Terverifikasi **bukan berasal dari source code produksi** (`Select-String` di `mobile/lib/**` dan `backend/src/{controllers,services,routes,middleware}` menghasilkan **0 kemunculan** kata `QA`/`Phase 5`).
   - Kata `QA` tersebut murni berasal dari data uji sintetis yang disuntikkan ke database uji terisolasi `spontan_phase5_android_test` (`phase5QaServer.js` & skrip scratch QA). Nama event pengguna nyata tidak diubah dan tetap diambil dinamis dari database.

### Solusi yang Direkomendasikan
- **Pertahankan** `phase5Qa` (`com.spontan.spontan.phase5qa`) dan `phase4Probe` (`com.spontan.spontan.phase4probe`) secara utuh untuk pengujian internal terisolasi (tidak menghapus konfigurasi QA maupun mengubah `applicationId`).
- Definisikan sumber tunggal `<string name="app_name">SPONTAN</string>` di `mobile/android/app/src/main/res/values/strings.xml` dan referensikan `android:label="@string/app_name"` di `mobile/android/app/src/main/AndroidManifest.xml:9`.
- Samakan kapitalisasi `SPONTAN` pada `Info.plist`, `web/index.html`, dan `web/manifest.json` agar konsisten di seluruh platform.
- Saat verifikasi tampilan akhir di HP fisik pasca-implementasi, bangun dan uji menggunakan **build aplikasi pengguna (`com.spontan.spontan`)** tanpa flag `-Pphase5Qa=true` agar nama `SPONTAN` terverifikasi penuh di heads-up, notification shade, launcher, dan Setelan Android.

---

## 3. Hasil Identifikasi Aset Logo Resmi SPONTAN

**Status:** Terverifikasi langsung melalui inspeksi visual file gambar & struktur resource Android.

| Aset | Lokasi File | Dimensi / Ukuran | Kondisi Aktual |
|---|---|---|---|
| **Logo Resmi SPONTAN (Sumber Utama)** | `mobile/assets/images/logo.png` | `343 × 345 px` (66.8 KB, PNG) | Dipakai di `login_screen.dart:368`, `home_screen.dart:170`, dan `proposal_screen.dart:268`. Menampilkan **monogram huruf "S" berujung membulat warna biru royal (`#2A60DF`) dengan panah/chevron oranye (`#F97316`) mengarah ke kanan** di tengah lekukan S, berada di atas squircle putih dengan latar biru. |
| **Launcher Icon Android** | `mobile/android/app/src/main/res/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png` | `48px` s.d. `192px` | Identik dengan `assets/images/logo.png` (berwarna penuh + latar kotak biru, **tidak boleh** dipakai langsung sebagai small notification icon Android karena akan berubah menjadi kotak putih pekat di Android 5+). |
| **Small Notification Icon Saat Ini** | `mobile/android/app/src/main/res/drawable/ic_stat_spontan.xml` | `24dp × 24dp` vector | **BERMASALAH:** Berupa lingkaran putih solid generik dengan lubang huruf "S" polos biasa (tanpa bentuk lengkung khas SPONTAN dan tanpa elemen panah kanan `▸`). Tidak mencerminkan logo resmi SPONTAN. |
| **Warna Aksen Notifikasi Manifest** | `mobile/android/app/src/main/AndroidManifest.xml:60-61` | `@android:color/holo_blue_dark` | Menggunakan warna bawaan Android lawas, bukan warna brand SPONTAN (`AppColors.primary` = `#2563EB` di `app_colors.dart:5`). |
| **Warna Aksen & Large Icon di Flutter** | `mobile/lib/services/notification_service.dart:110-126,771-786,1106-1121,1150-1165` | Tidak disetel (`color=0x00000000`, `largeIcon=null`) | `AndroidNotificationDetails` tidak mengisi properti `color` (aksen merek di header notifikasi) maupun `largeIcon` berwarna. |

### Solusi Identitas Visual Notifikasi Sesuai Standar Android
1. **Perbarui `ic_stat_spontan.xml` (Small Notification Icon Monokrom Resmi):**
   - Membuat vector drawable `24dp × 24dp` monokrom putih murni (`#FFFFFFFF`) pada **latar belakang transparan penuh** yang di-trace presisi dari geometri **`mobile/assets/images/logo.png`**: mempertahankan bentuk **huruf S membulat khas SPONTAN + ikon panah kanan `▸` terpisah** (tanpa latar kotak/lingkaran penutup), dengan *optical safe padding* `2dp` di semua sisi agar tidak terpotong di status bar, heads-up, maupun notification shade pada **Light Mode dan Dark Mode**.
2. **Tambahkan `res/values/colors.xml` dengan Warna Brand Resmi:**
   - `<color name="spontan_notification_accent">#2563EB</color>` (selaras dengan `AppColors.primary`), dihubungkan ke `com.google.firebase.messaging.default_notification_color` di `AndroidManifest.xml` serta parameter `color: AppColors.primary` di seluruh `AndroidNotificationDetails`.
3. **Opsional/Direkomendasikan — `largeIcon` Berwarna Resmi (`ic_notification_brand.png`):**
   - Menghasilkan aset PNG beresolusi tajam (mis. `drawable-xxhdpi/ic_notification_brand.png`, `192 × 192 px`) langsung dari `mobile/assets/images/logo.png` dengan sudut membulat transparan (tanpa membuat logo baru) untuk dipasang sebagai `DrawableResourceAndroidBitmap('ic_notification_brand')` pada notifikasi penting agar identitas biru-oranye SPONTAN tampak elegan di panel notifikasi.

---

## 4. Analisis Permasalahan Tampilan dan Copywriting

**Status:** Terverifikasi dari kode aktual (`notification_repository.dart`, `event_notification_coordinator.dart`, `notification_service.dart`, `notification_screen.dart`, `fcmPushService.js`).

### A. Permasalahan Copywriting
1. **Eksposur Istilah Teknis Status Database/API:**
   - `notification_repository.dart:393` & `fcmPushService.js:317`: `'Proposal untuk "$event" berhasil dikirim ke $sponsor (Status: Pending).'` — menampilkan `(Status: Pending)` secara teknis.
   - `event_notification_coordinator.dart:286` & `fcmPushService.js:304`: `'Status "${event.judul}" menjadi ${event.statusLabel}.'` — kaku dan menampilkan label mentah (`Draft`/`Aktif`/`Selesai`) tanpa konteks tindakan pengguna.
2. **Format Tanggal Teknis ISO Mentah:**
   - `event_notification_coordinator.dart:229,238,264`: `'Event "${event.judul}" akan dimulai pada ${event.tanggalMulai}.'` — menampilkan `2026-12-25` alih-alih format natural Indonesia (`25 Desember 2026`).
3. **Inkonsistensi Judul, Kapitalisasi, dan Tanda Baca:**
   - Pengingat H-7 memakai dua judul berbeda di file yang sama: `'Pengingat Event H-7'` (`event_notification_coordinator.dart:227`) vs `'Pengingat event'` (`event_notification_coordinator.dart:236,262`).
   - Perubahan status event memakai sentence case `'Status event diperbarui'` (`event_notification_coordinator.dart:285,299`), sedangkan notifikasi proposal memakai Title Case `'Proposal Terkirim'` / `'Proposal Diterima!'` (dengan tanda seru berlebihan `!`).
   - Penggunaan tanda kutip ganda berlebih pada nama event (`"$event"`) membuat pesan terasa seperti log sistem.
4. **Inkonsistensi Sapaan (`kamu` vs `Anda`):**
   - `notification_screen.dart:101` memakai `"kamu"` (`"Aktifkan notifikasi agar kamu tidak melewatkan..."`), padahal seluruh layar lain (`login_screen.dart`, `profile_screen.dart`, `event_detail_screen.dart`, `notification_service.dart`) memakai sapaan formal **`"Anda"`**.
5. **Tidak Ada Penanganan Nama Event/Sponsor Terlalu Panjang atau Kosong/Spasi:**
   - `proposal.sponsorName ?? 'sponsor mitra'` (`notification_repository.dart:389`) tidak menangani string kosong/spasi (`""` atau `"   "`), dan nama event/sponsor > 60 karakter dapat terpotong paksa di tampilan single-line heads-up Android karena `BigTextStyleInformation` belum digunakan.
6. **Potensi Ketidakcocokan Nama Event pada Push Backend:**
   - `backend/src/controllers/proposalController.js:83` mengambil `e.judul AS joined_event_name`, tetapi `backend/src/services/fcmPushService.js:312` hanya membaca `proposal.event_name` tanpa memeriksa `proposal.joined_event_name` terlebih dahulu.
7. **Salinan Pengujian/Debug di `showLocalTestPopup`:**
   - `notification_service.dart:441-443` masih bertuliskan `'Proposal Diterima!'` dan `'Uji pop-up notifikasi SPONTAN berhasil tampil dari layar atas HP.'` (meski hanya tampil pada tombol debug `kDebugMode`).

### B. Permasalahan Tampilan & Pengalaman Pengguna (UX)
1. **Semua Notifikasi Dipaksa Prioritas Maksimal (`Importance.max` / `Priority.max`):**
   - Saat ini hanya ada 1 channel (`spontan_high_importance`) yang dipakai untuk SEMUA notifikasi (`notification_service.dart:145,114,775,1110,1154`). Pembaruan rutin sebaiknya tidak selalu membunyikan heads-up selevel urgensi keputusan proposal.
2. **Belum Menggunakan `BigTextStyleInformation` pada Android:**
   - Tanpa `BigTextStyleInformation`, isi notifikasi 2 kalimat akan terpotong elipsis di notification shade Android sebelum sempat dibaca penuh.
3. **Ikon Kategori di In-App `NotificationScreen` Belum Lengkap:**
   - `notification_screen.dart:208-228` hanya membedakan `accepted`, `rejected`, `submitted`, dan `reminder`/`deadline_event`; tipe `event_status` dan `cancelled` jatuh ke fallback `Icons.auto_awesome_rounded` (ikon rekomendasi sponsor).
4. **Pemetaan Tipe di `_resolveNotificationType`:**
   - `notification_service.dart:673-710` belum mengenali keyword `'disetujui'` / `'belum dapat disetujui'` / `'dibatalkan'` / `'status event'` secara lengkap apabila judul baru dipakai pada fallback non-typed FCM.

---

## 5. Inventarisasi Seluruh Jenis Notifikasi Aktual pada Proyek SPONTAN

Berdasarkan audit terhadap `prd_spontan_v1.1.md`, `app_constants.dart`, `notification_repository.dart`, `event_notification_coordinator.dart`, `proposal_repository.dart`, `proposalController.js`, `eventController.js`, dan `fcmPushService.js`:

| No | Jenis Notifikasi | Status di Proyek | Sumber Pemicu Aktual | Tipe / Channel | Tujuan Navigasi |
|---|---|---|---|---|---|
| 1 | **Proposal berhasil dikirim** (`pending`) | **AKTIF** (In-App + Local Popup + Backend FCM) | `ProposalRepository.create/submit` (`proposal_repository.dart:348,450`) & `proposalController.js:309` | `submitted` / **Penting (Heads-up)** | `AppRoutes.proposalDetail` (`ProposalDetailScreen`) |
| 2 | **Proposal disetujui** (`accepted`) | **AKTIF** (In-App + Local Popup + Backend FCM) | `ProposalRepository.refreshProposalStatuses` (`proposal_repository.dart:583`) & `proposalController.js:371` | `accepted` / **Penting (Heads-up)** | `AppRoutes.proposalDetail` (`ProposalDetailScreen`) |
| 3 | **Proposal ditolak** (`rejected`) | **AKTIF** (In-App + Local Popup + Backend FCM) | `ProposalRepository.refreshProposalStatuses` (`proposal_repository.dart:583`) & `proposalController.js:371` | `rejected` / **Penting (Heads-up)** | `AppRoutes.proposalDetail` (`ProposalDetailScreen`) |
| 4 | **Proposal dibatalkan** (`cancelled`) | **AKTIF DI BACKEND FCM** (In-App lokal belum ada — lihat Butir Konfirmasi #4) | `proposalController.js:340` → `fcmPushService.js:324-327` | `cancelled` / **Pembaruan Umum (Default)** | `AppRoutes.proposalDetail` (`ProposalDetailScreen`) |
| 5 | **Pengingat Event H-7** (`deadline_event`) | **AKTIF** (Scheduled `RTC_WAKEUP` + Due In-App/Popup) | `EventNotificationCoordinator.sync` (`event_notification_coordinator.dart:213-271`) | `deadline_event` / **Penting (Heads-up)** | `AppRoutes.eventDetail` (`EventDetailScreen`) |
| 6 | **Perubahan Status Event** (`event_status`: `draft` / `aktif` / `selesai`) | **AKTIF** (In-App + Local Popup + Backend FCM) | `EventNotificationCoordinator.sync` (`event_notification_coordinator.dart:273-307`) & `eventController.js:294` | `event_status` / **Pembaruan Umum (Default)** *(konfirmasi #2)* | `AppRoutes.eventDetail` (`EventDetailScreen`) |
| 7 | **Rekomendasi Sponsor** (`sponsor_matching`) | **SIAP PAYLOAD & ROUTING** (Belum ada trigger otomatis — menunggu Modul 3 Wanda) | `NotificationPayload.parse` (`notification_payload.dart:38-51`) & `notification_service.dart:820-849` | `matching` / **Pembaruan Umum (Default)** | `AppRoutes.eventDetail` (tab Sponsor) atau `AppRoutes.savedSponsors` |
| 8 | **Fallback Pembaruan Umum FCM** | **AKTIF** (Defensif jika payload tanpa judul/isi) | `notification_service.dart:94-99,558-565,758-763` | `matching` / **Pembaruan Umum (Default)** | Sesuai tipe payload yang terverifikasi |
| 9 | **Proposal membutuhkan revisi** | **TIDAK TERSEDIA DI PRD/DB** | Tidak ada status `revision` di `prd_spontan_v1.1.md:103,647` maupun `AppConstants` (`draft, pending, accepted, rejected, cancelled`). **Tidak ditambahkan** agar tidak menyimpang dari PRD & kontrak tim. | — | — |
| 10 | **Proposal gagal dikirim** | **TIDAK TERSEDIA SEBAGAI NOTIFIKASI SISTEM** | Kegagalan jaringan/validasi pengiriman ditangani langsung oleh umpan balik layar (SnackBar/Error di `FormProposalScreen`), bukan notifikasi sistem/riwayat permanen. **Tidak dibuatkan notifikasi fiktif.** | — | — |

---

## 6. Tabel Perbandingan Notifikasi Sebelum dan Sesudah Perbaikan

Seluruh teks di bawah **tidak mengubah nilai status asli** di database (`draft`, `pending`, `accepted`, `rejected`, `cancelled`, `aktif`, `selesai`) maupun kontrak REST API.

| Jenis Notifikasi | Sebelum (Aktual Saat Ini) | Sesudah (Usulan Profesional) | Channel / Prioritas |
|---|---|---|---|
| **Identitas Aplikasi (Versi Pengguna)** | `SPONTAN QA Phase 5` *(karena menjalankan paket QA)* / literal `SPONTAN` di manifest | **`SPONTAN`** (melalui `@string/app_name` di aplikasi pengguna; paket QA internal tetap terpisah) | — |
| **Proposal Berhasil Dikirim** (`pending`) | **Judul:** `Proposal Terkirim`<br>**Isi:** `Proposal untuk "Konferensi Cloud Unand QA" berhasil dikirim ke Bank Nagari (Status: Pending).` | **Judul:** `Proposal Berhasil Dikirim`<br>**Isi:** `Proposal Konferensi Cloud Unand telah dikirim ke Bank Nagari. Pantau perkembangan pengajuan Anda.` | `spontan_high_importance` (Tinggi / Heads-up) |
| **Proposal Disetujui** (`accepted`) | **Judul:** `Proposal Diterima!`<br>**Isi:** `Bank Nagari menyetujui proposal untuk event "Konferensi Cloud Unand".` | **Judul:** `Pengajuan Sponsorship Disetujui`<br>**Isi:** `Kabar baik, Bank Nagari telah menyetujui pengajuan sponsorship untuk Konferensi Cloud Unand. Lihat detail pengajuan Anda.` | `spontan_high_importance` (Tinggi / Heads-up) |
| **Proposal Ditolak** (`rejected`) | **Judul:** `Proposal Ditolak`<br>**Isi:** `Bank Nagari belum dapat mendukung proposal untuk event "Konferensi Cloud Unand".` | **Judul:** `Pembaruan Pengajuan Sponsorship`<br>**Isi:** `Pengajuan sponsorship untuk Konferensi Cloud Unand belum dapat disetujui oleh Bank Nagari. Lihat detail pengajuan Anda.` | `spontan_high_importance` (Tinggi / Heads-up) |
| **Proposal Dibatalkan** (`cancelled`) | **Judul:** `Proposal Dibatalkan`<br>**Isi:** `Proposal untuk "Konferensi Cloud Unand" ke Bank Nagari telah dibatalkan.` | **Judul:** `Pengajuan Proposal Dibatalkan`<br>**Isi:** `Pengajuan proposal Konferensi Cloud Unand ke Bank Nagari telah dibatalkan.` | `spontan_general_updates` (Default) |
| **Pengingat Event H-7** (`deadline_event`) | **Judul:** `Pengingat Event H-7` *(terjadwal)* / `Pengingat event` *(saat jatuh tempo)*<br>**Isi:** `Event "Konferensi Cloud Unand" akan dimulai pada 2026-12-25.` | **Judul:** `Pengingat Event`<br>**Isi:** `Konferensi Cloud Unand akan berlangsung pada 25 Desember 2026. Pastikan seluruh persiapan Anda telah selesai.` | `spontan_high_importance` (Tinggi / Heads-up) |
| **Status Event → Aktif** (`event_status`) | **Judul:** `Status event diperbarui`<br>**Isi:** `Status "Konferensi Cloud Unand" menjadi Aktif.` | **Judul:** `Status Event Diperbarui`<br>**Isi:** `Konferensi Cloud Unand kini aktif dan siap untuk pengajuan sponsorship. Lihat detail event Anda.` | `spontan_general_updates` (Default) |
| **Status Event → Selesai** (`event_status`) | **Judul:** `Status event diperbarui`<br>**Isi:** `Status "Seminar Teknologi AI Unand" menjadi Selesai.` | **Judul:** `Status Event Diperbarui`<br>**Isi:** `Seminar Teknologi AI Unand telah selesai dilaksanakan. Lihat ringkasan event Anda.` | `spontan_general_updates` (Default) |
| **Status Event → Draft** (`event_status`) | **Judul:** `Status event diperbarui`<br>**Isi:** `Status "Konferensi Cloud Unand" menjadi Draft.` | **Judul:** `Status Event Diperbarui`<br>**Isi:** `Konferensi Cloud Unand disimpan kembali sebagai draf. Lengkapi detail event sebelum dipublikasikan.` | `spontan_general_updates` (Default) |
| **Rekomendasi Sponsor** (`sponsor_matching`, siap pakai) | *(Belum ada template khusus; jatuh ke fallback umum)* | **Judul:** `Rekomendasi Sponsor Tersedia`<br>**Isi:** `Temukan rekomendasi sponsor yang sesuai dengan kebutuhan Konferensi Cloud Unand.` | `spontan_general_updates` (Default) |
| **Fallback FCM Umum** | **Judul:** `Pembaruan SPONTAN`<br>**Isi:** `Ada pembaruan baru terkait sponsorship event Anda.` | **Judul:** `Pembaruan SPONTAN`<br>**Isi:** `Terdapat pembaruan terbaru pada aktivitas event atau pengajuan sponsorship Anda.` | `spontan_general_updates` (Default) |
| **Banner Izin In-App** (`notification_screen.dart:101`) | `Aktifkan notifikasi agar kamu tidak melewatkan informasi terbaru mengenai event, proposal, dan sponsorship.` | `Aktifkan notifikasi agar Anda tidak melewatkan informasi terbaru mengenai event, proposal, dan sponsorship.` | — |

---

## 7. Daftar File yang Perlu Diperbaiki dan 8. Alasan Perubahan Setiap File

### A. Branding, Identitas Aplikasi, & Aset Ikon Android
| No | Lokasi File | Jenis Perubahan | Alasan Perubahan |
|---|---|---|---|
| 1 | `mobile/android/app/src/main/res/values/strings.xml` *(baru)* | Tambah resource `<string name="app_name">SPONTAN</string>` | Menyediakan sumber tunggal penamaan resmi aplikasi Android versi pengguna (tidak hardcode di manifest). |
| 2 | `mobile/android/app/src/main/res/values/colors.xml` *(baru)* | Tambah `<color name="spontan_notification_accent">#2563EB</color>` | Menggunakan warna brand biru resmi SPONTAN (selaras `AppColors.primary`) untuk aksen ikon & nama aplikasi pada notifikasi Android. |
| 3 | `mobile/android/app/src/main/AndroidManifest.xml` | Ganti `android:label="SPONTAN"` → `@string/app_name` dan `default_notification_color` → `@color/spontan_notification_accent` | Menjamin konsistensi label `SPONTAN` dan warna aksen resmi pada FCM maupun local notifications, tanpa mengubah `applicationId` atau manifest QA. |
| 4 | `mobile/android/app/src/main/res/drawable/ic_stat_spontan.xml` | Ganti path vector lingkaran generik dengan siluet monokrom putih transparan dari logo resmi SPONTAN (huruf S membulat + panah kanan `▸`) | Mematuhi standar small notification icon Android (monokrom + latar transparan) sekaligus mempertahankan identitas visual asli SPONTAN pada light & dark mode. |
| 5 | `mobile/android/app/src/main/res/drawable-xxhdpi/ic_notification_brand.png` *(baru, bila Butir Konfirmasi #1 disetujui)* | Ekspor PNG tajam berlatar transparan bersudut membulat langsung dari `mobile/assets/images/logo.png` | Memberikan `largeIcon` berwarna resmi SPONTAN pada kartu notifikasi Android tanpa mengubah atau menggambar ulang logo. |
| 6 | `mobile/ios/Runner/Info.plist`, `mobile/web/index.html`, `mobile/web/manifest.json` | Selaraskan kapitalisasi display name menjadi `SPONTAN` | Konsistensi identitas aplikasi lintas platform. |

### B. Copywriting Terpusat, Channel Berjenjang, & UX Flutter
| No | Lokasi File | Jenis Perubahan | Alasan Perubahan |
|---|---|---|---|
| 7 | `mobile/lib/core/utils/notification_copy.dart` *(baru)* | Helper terpusat untuk judul/isi seluruh tipe notifikasi, sanitasi/pemotongan aman nama panjang, fallback data tidak lengkap, & format tanggal Indonesia (`25 Desember 2026`) | Menghilangkan duplikasi string tersebar, mencegah kebocoran istilah teknis (`Pending`, ISO date), menjaga batas panjang teks, dan memudahkan pemeliharaan. |
| 8 | `mobile/lib/repositories/notification_repository.dart` | Gunakan `NotificationCopy` pada `notifyProposalSubmitted` & `notifyProposalStatusChanged`; teruskan kategori prioritas ke `showSystemPopup` | Menyajikan copywriting proposal yang profesional tanpa mengubah `business_key`, skema SQLite, maupun business logic. |
| 9 | `mobile/lib/services/event_notification_coordinator.dart` | Gunakan `NotificationCopy` pada pengingat H-7 & pembaruan status event; seragamkan judul `Pengingat Event` dan `Status Event Diperbarui` | Menghilangkan ketidaksinkronan judul (`Pengingat Event H-7` vs `Pengingat event`), format ISO mentah, dan kalimat teknis status. |
| 10 | `mobile/lib/services/notification_service.dart` | Daftarkan 2 channel Android (`spontan_high_importance` untuk proposal/pengingat H-7, `spontan_general_updates` untuk pembaruan umum); tambahkan `color: AppColors.primary`, `BigTextStyleInformation`, `largeIcon` opsional; perbarui `_resolveNotificationType` & teks fallback/debug | Menetapkan prioritas wajar per kategori, mencegah teks terpotong di notification shade, memperkaya tampilan dengan aksen/ikon resmi, dan menjaga keamanan lockscreen (`visibility: private`). |
| 11 | `mobile/lib/screens/notification_screen.dart` | Ganti `"kamu"` → `"Anda"` pada banner izin (baris 101); tambah ikon khusus untuk tipe `event_status` dan `cancelled`; gunakan warna/kontras aman | Konsistensi sapaan formal SPONTAN dan keterbacaan visual tiap kategori notifikasi di layar in-app. |
| 12 | `mobile/lib/screens/event_detail_screen.dart` & `mobile/lib/routes/route_generator.dart` *(opsional bila Butir Konfirmasi #3 disetujui)* | Tambah parameter opsional `initialTabIndex` (default `0`) agar deep-link `sponsor_matching` dapat langsung membuka tab **Sponsor** | Navigasi notifikasi rekomendasi sponsor langsung menuju tab relevan tanpa merusak pemanggil lama. |

### C. Sinkronisasi Copywriting Backend Push FCM & Pengujian
| No | Lokasi File | Jenis Perubahan | Alasan Perubahan |
|---|---|---|---|
| 13 | `backend/src/utils/notificationCopy.js` *(baru)* | Helper copywriting backend yang 100% selaras dengan `notification_copy.dart` (termasuk sanitasi nama panjang & fallback data kosong) | Menjamin pesan push FCM saat aplikasi background/terminated konsisten dengan notifikasi lokal/in-app Flutter. |
| 14 | `backend/src/services/fcmPushService.js` | Gunakan `notificationCopy.js` di `notifyEventStatusPush` & `notifyProposalPush`; prioritaskan `proposal.joined_event_name || proposal.event_name`; kirim `channelId` sesuai urgensi | Menghilangkan `(Status: Pending)`, memperbaiki potensi nama event usang dari tabel `proposals`, dan menyelaraskan prioritas push. |
| 15 | `mobile/test/phase4_notifications_test.dart` & `backend/src/scripts/testPhase5Integration.js` | Perbarui ekspektasi string judul/isi baru serta tambahkan unit test `NotificationCopy` (nama panjang, data kosong/null, tanggal Indonesia, mapping channel/prioritas) | Menjamin regresi penuh & mencegah kembalinya istilah teknis atau teks terpotong. |

> **File yang TIDAK diubah:** `mobile/android/app/build.gradle.kts`, `mobile/android/app/src/phase5Qa/AndroidManifest.xml`, `mobile/android/app/src/phase4Probe/AndroidManifest.xml`, seluruh schema database MySQL/SQLite, seluruh endpoint/kontrak API, serta business logic Modul 2 (Dhyva) dan Modul 3 (Wanda).

---

## 9. Analisis Risiko terhadap Modul Anggota Tim Lain

| Modul & Pemilik | Potensi Risiko | Tingkat Risiko | Mitigasi |
|---|---|---|---|
| **Modul 2 — Kebutuhan & Proposal (Dhyva)** | Perubahan teks di `NotificationRepository.notifyProposalSubmitted` / `notifyProposalStatusChanged` dan `fcmPushService.js` dapat mematahkan tes yang memeriksa string notifikasi lama. | **Rendah** | Hasil `Select-String` pada seluruh `mobile/test/**` dan `backend/src/scripts/test*.js` menunjukkan hanya **1 baris** yang memeriksa judul lama (`backend/src/scripts/testPhase5Integration.js:255`). Nilai status `Draft`/`Pending`/`Accepted`/`Rejected`/`Cancelled`, `business_key`, dan `ProposalRepository` **tidak diubah**. |
| **Modul 3 — Matching, Bookmark & Tracking (Wanda)** | Penambahan opsional `initialTabIndex` pada `EventDetailScreen` atau `sponsor_matching` copywriting. | **Sangat Rendah** | Parameter dibuat opsional dengan default `0` sehingga seluruh navigasi existing tidak berubah; kontrak `MatchingCalculator`, `SponsorRepository`, dan `SavedSponsorsScreen` tidak disentuh. |
| **Pengujian Internal QA (`phase5Qa` & `phase4Probe`)** | Perubahan `AndroidManifest.xml` utama atau channel ID bisa memengaruhi skrip QA. | **Rendah** | Channel ID utama `spontan_high_importance` **tetap dipertahankan**; `MainActivity.kt`, `phase5Qa/AndroidManifest.xml`, dan `phase4Probe/AndroidManifest.xml` tidak diubah sehingga seluruh alur pengujian terisolasi tetap berjalan 100%. |
| **Kompatibilitas Android Channel Existing** | Pada perangkat yang sudah pernah memasang APK lama, perubahan nama/deskripsi channel Android tetap didukung oleh `createNotificationChannel`, tetapi perubahan *importance* pada channel ID yang sama diabaikan OS sampai reinstall. | **Sedang (Perilaku OS Android)** | Justru karena `spontan_high_importance` tetap `Importance.max` (tidak diturunkan) dan kita menambah channel ID **baru** `spontan_general_updates` (`Importance.defaultImportance`), perangkat existing langsung mendapatkan perilaku berjenjang dengan benar tanpa masalah cache channel OS. |

---

## 10. Tahapan Implementasi Terstruktur (Setelah Disetujui)

1. **Tahap 1 — Branding & Aset Visual Android:**
   - Buat `strings.xml`, `colors.xml`, perbarui `AndroidManifest.xml`, buat ulang `ic_stat_spontan.xml` (monokrom transparan dari `logo.png`), buat `ic_notification_brand.png` (`largeIcon` dari `logo.png`), serta selaraskan kapitalisasi nama `SPONTAN` di iOS/Web.
2. **Tahap 2 — Copywriting Terpusat Flutter & Backend:**
   - Implementasikan `mobile/lib/core/utils/notification_copy.dart` dan `backend/src/utils/notificationCopy.js`.
   - Integrasikan ke `notification_repository.dart`, `event_notification_coordinator.dart`, `notification_service.dart`, `notification_screen.dart`, dan `fcmPushService.js`.
3. **Tahap 3 — Channel Berjenjang, BigTextStyle, & Navigasi:**
   - Daftarkan 2 channel Android (`spontan_high_importance` & `spontan_general_updates`), terapkan `color`, `BigTextStyleInformation`, `largeIcon`, pembaruan `_resolveNotificationType`, serta opsional `initialTabIndex` untuk `sponsor_matching`.
4. **Tahap 4 — Pengujian Otomatis & Uji Regresi:**
   - Tambah unit/widget test copywriting (termasuk edge case nama panjang, data kosong, format tanggal Indonesia, dan prioritas channel).
   - Jalankan `flutter analyze`, `flutter test` (seluruh suite Modul 1, 2, 3, & notifikasi), serta seluruh 7 suite backend (`test:modul1` s.d. `test:phase5`).
5. **Tahap 5 — Verifikasi Perangkat Fisik Android 16 (Build Pengguna `SPONTAN`):**
   - Bangun APK versi pengguna (`com.spontan.spontan`, tanpa `-Pphase5Qa=true`), uji langsung di HP fisik pada **Light Mode & Dark Mode** untuk memastikan nama **`SPONTAN`**, logo resmi monokrom + large icon, copywriting baru, heads-up, notification shade, cold-start tap, serta ketiadaan duplikasi/kebocoran lintas akun.

---

## 11. Skenario Pengujian dan Acceptance Criteria

| ID Uji | Skenario | Cara Verifikasi | Acceptance Criteria |
|---|---|---|---|
| **T-UX-01** | Identitas Nama Aplikasi Versi Pengguna | Cek header heads-up, notification shade, launcher, dan Setelan Android pada build `com.spontan.spontan` | Seluruh titik menampilkan **`SPONTAN`**, bukan `SPONTAN QA Phase 5`. Paket QA `-Pphase5Qa=true` tetap bisa dibangun terpisah. |
| **T-UX-02** | Logo Resmi SPONTAN (Light & Dark Mode) | Uji visual & `dumpsys notification` di HP Android 16 pada Light Mode dan Dark Mode | Small icon menampilkan siluet resmi S + panah SPONTAN (monokrom transparan, tajam, tidak terpotong), warna aksen `#2563EB`, dan `largeIcon` berwarna tampil proporsional. |
| **T-UX-03** | Copywriting & Bebas Istilah Teknis | Unit test (`NotificationCopy` Flutter + `notificationCopy.js` Backend) + inspeksi live di HP | Seluruh 7 jenis notifikasi aktual memakai bahasa Indonesia profesional, sapaan konsisten `"Anda"`, tanggal format `25 Desember 2026`, tanpa `(Status: Pending)`, tanpa `!` berlebihan, dan nilai DB/API tidak berubah. |
| **T-UX-04** | Edge Case Data Kosong & Nama Panjang | Unit test dengan `eventName = ""`, `sponsorName = null`, serta nama > 80 karakter | Tidak ada crash, fallback natural (`event Anda`, `sponsor mitra`), pemotongan aman dengan elipsis, dan `BigTextStyleInformation` menampilkan isi lengkap saat diperluas. |
| **T-UX-05** | Kategori Channel & Prioritas Wajar | `dumpsys notification --noredact` | Proposal (`submitted`/`accepted`/`rejected`) & Pengingat H-7 masuk `spontan_high_importance` (`importance >= 4`, heads-up bila diizinkan); pembaruan status event biasa masuk `spontan_general_updates` (`importance = 3`, tidak memaksa pop-up intrusif). |
| **T-UX-06** | Foreground, Background/Terminated, Shade, & Navigasi | Uji live HP fisik + `kill -9` cold-start tap + lintas akun A/B | Notifikasi tetap ada di shade hingga dihapus; menghapus di shade tidak menghapus riwayat in-app; tap membuka halaman tujuan terotorisasi; tidak ada duplikasi (`business_key`) atau kebocoran lintas akun; lockscreen tetap `vis=PRIVATE`. |
| **T-UX-07** | Regresi Modul 1, 2, & 3 | `flutter analyze`, `flutter test`, dan 7 suite backend (`npm run test:*`) | **0 issue** analisis statis dan **100% PASS** di seluruh suite tanpa merusak fitur Dhyva (Modul 2) maupun Wanda (Modul 3). |
