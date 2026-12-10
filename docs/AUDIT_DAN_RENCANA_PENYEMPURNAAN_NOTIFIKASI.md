# AUDIT DAN RENCANA PENYEMPURNAAN SISTEM NOTIFIKASI APLIKASI SPONTAN

**Tanggal Audit:** 10 Desember 2026  
**Direktori Proyek:** `D:\proyektb\tbpmobindividu`  
**Branch / Commit Acuan:** `phase1-modul1-baseline` (`44665fd`)  
**Status Dokumen:** Implementasi Phase 2–5 selesai & seluruh uji otomatis lulus (`115/115` Flutter VM, `7/7` suite backend termasuk `test:phase5` `41/41`, & build APK `com.spontan.spontan` lulus). Uji push FCM nyata ke perangkat fisik menunggu instalasi `/sdcard/Download/spontan-main-notif.apk` dan konfigurasi env `FIREBASE_SERVICE_ACCOUNT_PATH` dari proyek `notifikasi-2411521001`.

---

## Ringkasan Eksekutif

Berdasarkan audit menyeluruh terhadap seluruh source code frontend Flutter, konfigurasi Android (`AndroidManifest.xml`, `MainActivity.kt`, Gradle, `pubspec.yaml`), backend Express + MySQL, dan PRD v1.1, ditemukan bahwa aplikasi SPONTAN **sudah memiliki fondasi notifikasi yang cukup matang di sisi klien**, termasuk:
- Persistensi riwayat lokal berbasis **SQLite v3** (`notifications_local` + `metadata_json`) dengan isolasi per akun (`owner_user_id`).
- Deduplikasi berbasis `business_key`, versi server (`schedule_version`, `status_version`, `status_changed_at`), dan verifikasi kepemilikan REST sebelum navigasi.
- Penjadwalan pengingat H-7 (`09.00 Asia/Jakarta`) via `flutter_local_notifications` + `ScheduledNotificationBootReceiver`.
- Dukungan cold-start tap native dan penanda visual `Event tidak tersedia`.

Namun, sistem notifikasi **belum memberikan pengalaman setara aplikasi modern (seperti WhatsApp)** karena **empat akar masalah utama** (bukan semata-mata karena izin notifikasi ditolak):

1. **Alur izin & deteksi channel Android tidak lengkap (`NOTIF-01`, `NOTIF-03`, `NOTIF-11`):** Izin `POST_NOTIFICATIONS` diminta terlalu dini saat splash screen sebelum `runApp()`, tidak menyediakan tombol/navigasi langsung ke *App Notification Settings* saat ditolak permanen, tidak memeriksa status izin/channel ulang ketika pengguna kembali dari Setelan Android (`AppLifecycleState.resumed`), dan tidak mendeteksi bila channel `spontan_high_importance` dimatikan atau diturunkan level pentingnya oleh pengguna/OEM.
2. **Teks pop-up heads-up & notification panel di-hardcode generik (`NOTIF-02`):** `_showHeadsUpNotification()`, `presentEvent()`, dan `scheduleEvent()` membuang judul/isi spesifik notifikasi dan menimpanya dengan kalimat statis (`"Pembaruan SPONTAN"` / `"Pembaruan event SPONTAN"`), sehingga pop-up yang muncul tidak informatif meskipun Android sudah mendukung privasi layar kunci secara terpisah via `NotificationVisibility.private` + `publicVersion`.
3. **Belum ada mekanisme push notification dari backend (`NOTIF-04`, `NOTIF-09`):** Meskipun `firebase_messaging` terpasang di Flutter, **backend Express belum memiliki Firebase Admin SDK, tabel device token, maupun pemicu pengiriman FCM**, dan token FCM di Flutter tidak pernah dikirim ke backend atau dicabut saat logout. Akibatnya, saat aplikasi berada di **background** atau **terminated**, perubahan status dari server (seperti proposal `Accepted`/`Rejected`) belum dapat mendorong notifikasi secara real-time ke perangkat.
4. **Celah sinkronisasi UI, ikon, dan pengalaman baca (`NOTIF-05`, `NOTIF-06`, `NOTIF-07`, `NOTIF-08`, `NOTIF-10`):** Belum ada badge jumlah belum dibaca (`unreadCount`) di tab Notifikasi, waktu riwayat membeku di teks `"Baru saja"`, small icon masih memakai `@mipmap/ic_launcher` berwarna penuh (rentan menjadi kotak putih di status bar Android), jalur `showSystemPopup()` untuk proposal belum memakai guard `claimPresentation()`/`notificationsEnabled()`, dan payload tipe `sponsor_matching` belum ditangani pada `NotificationPayload`.

---

## A. Kondisi Implementasi Saat Ini

### A.1 Arsitektur & Mekanisme Pengiriman Saat Ini
Aplikasi SPONTAN saat ini menggunakan **kombinasi hybrid yang belum tuntas**:

| Lapisan | Implementasi Aktual di Source Code | Keterbatasan Saat Ini |
|---|---|---|
| **Local Notification & Jadwal H-7** | `flutter_local_notifications ^18.0.1` + `timezone ^0.10.1` (`mobile/lib/services/notification_service.dart`, `event_notification_coordinator.dart`). Memakai channel tunggal `spontan_high_importance` (`Importance.max`) dan jadwal `zonedSchedule(..., inexactAllowWhileIdle)` untuk H-7 `09.00 WIB`. | Teks pop-up di-hardcode generik; tidak memeriksa status channel/heads-up di OS; alarm lokal `inexactAllowWhileIdle` dapat ditunda kebijakan daya OEM (HyperOS `bucket=40` / `power_pending`) saat deep-idle/reboot. |
| **Polling / Sinkronisasi REST** | `MainNavigationScreen` (`main_navigation_screen.dart:43-53, 74-80, 103-109`) memanggil `_events.refresh()`, `reconcileCachedSchedules()`, dan `ProposalRepository.instance.refreshProposalStatuses()` saat startup, resume, dan `Timer.periodic(1 menit)` ketika foreground. | Hanya mendeteksi perubahan status event/proposal saat aplikasi dibuka atau sedang di foreground; **tidak berjalan saat background/terminated**. |
| **Firebase Cloud Messaging (FCM) Klien** | `firebase_core ^5.2.0` + `firebase_messaging ^17.1.0` (`notification_service.dart:28-48, 170-204, 265-329`). Mendaftarkan `firebaseMessagingBackgroundHandler`, `onMessage`, `onMessageOpenedApp`, dan `getInitialMessage`. | `fcmToken` & `installationId` hanya tampil di bottom sheet debug (`_showFcmStatusSheet`) dan **tidak pernah dikirim ke backend**. `firebaseMessagingBackgroundHandler` hanya menyimpan hint ke SQLite tanpa menampilkan notifikasi lokal. `onMessage` foreground tidak memanggil `_showHeadsUpNotification` untuk semua tipe pesan. |
| **Backend & Database** | Express + MySQL (`backend/src/server.js`, `initDb.js`, `migratePhase4.js`). Menambahkan kolom `schedule_version`, `status_version`, dan `status_changed_at` pada tabel `events`. | **Tidak ada** `firebase-admin`, tabel `user_device_tokens`, endpoint registrasi/cabut token, ataupun tabel riwayat notifikasi server. |
| **Penyimpanan & UI In-App** | `NotificationRepository` (`notification_repository.dart`) + `LocalDatabase` SQLite v3 (`local_database.dart:21, 130-142, 270-372`) + `NotificationScreen` (`notification_screen.dart`). | Sudah menyimpan `isUnread`, `business_key`, `owner_user_id`, `occurred_at`, `payload`, `event_unavailable`. Belum ada badge `unreadCount` di bottom bar, `time` membeku di `'Baru saja'`, dan banner izin hanya teks statis tanpa tombol aksi. |
| **Android Manifest & Native** | `AndroidManifest.xml:3-4, 42-64` mendeklarasikan `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`, `ScheduledNotificationReceiver`, `ScheduledNotificationBootReceiver`, dan meta-data FCM (`default_notification_channel_id = spontan_high_importance`, `default_notification_icon = @mipmap/ic_launcher`). | `MainActivity.kt` hanya memiliki channel `secure_auth_storage` (belum ada helper native untuk membuka *App/Channel Notification Settings* dan membaca status importance/blocked channel). Belum ada small icon monokrom (`ic_stat_spontan`). |
| **Auth, Logout, & Isolasi Akun** | `SessionData.prepareForNavigation()` dan `SessionData.signOut()` (`session_data.dart:65-140`) memanggil `clearPendingSessionState()`, membatalkan jadwal H-7 & `cancelAll()`, serta menghapus SQLite lokal. | Sudah kuat untuk data lokal; belum mencabut/menghapus `fcmToken` di backend & perangkat saat logout (krusial jika remote push FCM diaktifkan). |

### A.2 Fitur yang Sudah Berfungsi & Wajib Dipertahankan
1. **Isolasi lintas akun & proteksi `sessionEpoch`:** Akun B tidak pernah melihat notifikasi atau jadwal H-7 Akun A; respons API lambat dari sesi lama dibuang (`SessionData`, `NotificationService.bindVerifiedSession`).
2. **Persistensi SQLite v3 (`dbVersion = 3`):** Riwayat, read state, dan metadata bertahan lintas restart; menghapus notifikasi di Android Notification Panel **tidak** menghapus riwayat in-app.
3. **Deduplikasi bisnis & versioning server:** `business_key` (`deadline_event:...`, `event_status:...`, `proposal:...`) serta `schedule_version`/`status_version` mencegah duplikasi lintas REST retry.
4. **Cold-start tap native & validasi kepemilikan REST:** Terbukti pada perangkat fisik Android 16 (`PID 13705 -> kill -9 -> PID 17532 -> Detail Event`), dengan penanganan aman saat data dihapus atau sesi berakhir.
5. **Indikator `Event tidak tersedia` (`event_unavailable`) & sinkronisasi `EventStore.activeInstance`.**
6. **Integrasi Modul 2 & 3:** `notifyProposalSubmitted` dan `notifyProposalStatusChanged` yang dipanggil oleh `ProposalRepository` (Dhyva) serta tracking pembatalan `Cancelled` (Wanda).

---

## B. Temuan Permasalahan

| ID | Permasalahan | Bukti pada Kode | Penyebab | Dampak | Prioritas |
|---|---|---|---|---|---|
| **NOTIF-01** | Status izin tidak disinkronkan saat kembali dari Setelan Android, tidak ada tombol buka Setelan Android, dan banner izin tidak ramah pengguna | `mobile/lib/screens/notification_screen.dart:37-43, 59-71`; `mobile/lib/screens/main_navigation_screen.dart:102-109`; `mobile/lib/services/notification_service.dart:648-675`; `mobile/android/app/src/main/kotlin/com/spontan/spontan/MainActivity.kt:28-60` | `NotificationScreen` hanya menampilkan teks polos `"Popup tidak diizinkan..."`. `requestNotificationsPermission()` diam-diam gagal saat ditolak permanen di Android 13+, tidak ada fallback `ACTION_APP_NOTIFICATION_SETTINGS`, dan `didChangeAppLifecycleState(resumed)` tidak memanggil `notificationsEnabled()`. | Pengguna melihat pesan penolakan terus-menerus tanpa panduan tombol aksi yang jelas; setelah mengaktifkan izin di Setelan Android, banner bisa tetap muncul. | **P0 (Kritis)** |
| **NOTIF-02** | Judul & isi pop-up heads-up dan notification panel selalu ditimpa teks statis generik | `mobile/lib/services/notification_service.dart:528-564` (`_showHeadsUpNotification` baris 541–542), `705-734` (`scheduleEvent` baris 713–716), `737-757` (`presentEvent` baris 741–742) | Argumen `title` dan `body` dari pemanggil (`showSystemPopup`, koordinator event) sengaja diabaikan dan diganti string tetap `'Pembaruan SPONTAN'` / `'Pembaruan event SPONTAN'`. | Pop-up heads-up dan notification panel tidak informatif (pengguna tidak tahu proposal/event mana yang berubah) padahal Android sudah mendukung privasi lockscreen via `NotificationVisibility.private` + `publicVersion`. | **P0 (Kritis)** |
| **NOTIF-03** | Ketidakkonsistenan `Importance` channel, tidak ada pengecekan status channel (blocked/downgraded), dan foreground FCM tidak selalu memunculkan heads-up | `mobile/lib/services/notification_service.dart:242-251` (`Importance.max`), `548` (`Importance.max`), `723` & `748` (`Importance.high`), `318-320` (`onMessage.listen`), `376-424` (`recordRemoteMessage`) | Channel Android 8+ bersifat immutable; jika pengguna/OEM mematikan *Floating notifications* atau menurunkan importance channel, kode tidak mendeteksinya. `onMessage` foreground hanya mencatat riwayat tanpa memanggil `_showHeadsUpNotification` untuk jalur umum. | Heads-up pop-up gagal muncul di bagian atas layar meski izin aplikasi aktif, atau pesan FCM foreground masuk diam-diam tanpa pop-up. | **P0 (Kritis)** |
| **NOTIF-04** | Tidak ada pengirim push FCM di backend dan tidak ada penyimpanan/pencabutan `fcmToken` lintas sesi | `backend/package.json:27-35`; `backend/src/server.js:117-129`; `backend/src/scripts/initDb.js`; `mobile/lib/services/notification_service.dart:278-300, 359-373` | Backend tidak memasang `firebase-admin` maupun tabel `user_device_tokens` / endpoint registrasi token. Flutter hanya menyimpan `fcmToken` di memori tanpa sinkronisasi ke backend saat login/refresh/logout. | Saat aplikasi **background** atau **terminated**, perubahan status proposal/event dari server tidak dapat mendorong notifikasi ke perangkat Android. Risiko kebocoran push akun lama bila nanti push diaktifkan tanpa revoke token saat logout. | **P0 (Kritis)** |
| **NOTIF-05** | Tidak ada badge jumlah notifikasi belum dibaca (`unreadCount`) pada tab Notifikasi | `mobile/lib/screens/main_navigation_screen.dart:202-206`; `mobile/lib/repositories/notification_repository.dart:64-65`; `prd_spontan_v1.1.md:379` | `BottomNavigationBarItem` memakai ikon statis `Icons.notifications_none_outlined` tanpa `ValueListenableBuilder` untuk menghitung `isUnread == true`. | Pengguna tidak mengetahui adanya notifikasi baru yang belum dibaca saat berada di tab Beranda/Event/Proposal/Profil. | **P1 (Tinggi)** |
| **NOTIF-06** | Jalur pop-up proposal (`notifyProposal*`) tidak memakai `claimPresentation()` / cek `notificationsEnabled()`, rawan ketidaksinkronan | `mobile/lib/repositories/notification_repository.dart:331-406`; `mobile/lib/services/notification_service.dart:499-524` | `notifyProposalSubmitted` & `notifyProposalStatusChanged` langsung memanggil `showSystemPopup()` secara fire-and-forget tanpa memeriksa `notificationsEnabled()` atau menyimpan status `presented`. | Berpotensi memanggil plugin lokal saat izin mati atau tidak mencatat status presentasi secara seragam dengan notifikasi event. | **P1 (Tinggi)** |
| **NOTIF-07** | Small icon notifikasi Android memakai `@mipmap/ic_launcher` berwarna penuh | `mobile/android/app/src/main/AndroidManifest.xml:57-58`; `mobile/lib/services/notification_service.dart:208, 550`; `mobile/android/app/src/main/res/` | Tidak tersedia aset vektor monokrom transparan (mis. `drawable/ic_stat_spontan.xml`) khusus small icon Android. | Pada Android 8–16, ikon notifikasi di status bar dan panel sering dirender sebagai blok putih polos (tidak menampilkan bentuk logo SPONTAN dengan bersih). | **P1 (Tinggi)** |
| **NOTIF-08** | Label waktu riwayat notifikasi membeku di `'Baru saja'` dan pengurutan SQLite tidak menjamin `occurred_at DESC` | `mobile/lib/repositories/notification_repository.dart:226, 245, 250`; `mobile/lib/screens/notification_screen.dart:198-204`; `mobile/lib/core/services/local_database.dart:273` | UI merender string statis `notif['time']` alih-alih memformat timestamp `occurred_at`. Query SQLite mengurutkan `id ASC`. | Notifikasi berhari-hari lalu tetap tampil `"Baru saja"`; tidak konsisten dengan timestamp aktual di Android Notification Panel. | **P1 (Tinggi)** |
| **NOTIF-09** | `firebaseMessagingBackgroundHandler` tidak menampilkan notifikasi lokal untuk pesan *data-only* FCM | `mobile/lib/services/notification_service.dart:28-48` | Handler background hanya menulis `queueNotificationHint()` ke SQLite dan langsung return. | Jika backend mengirim *data-only* push agar privasi & routing terkontrol penuh saat background/terminated, tidak ada pop-up maupun item yang tampil di Android Notification Panel hingga aplikasi dibuka manual. | **P1 (Tinggi)** |
| **NOTIF-10** | Navigasi tap belum mendukung tipe `sponsor_matching`, cast `proposalDetail` tidak defensif, dan tap item `event_unavailable` tetap memukul API | `mobile/lib/models/notification_payload.dart:20-50`; `mobile/lib/routes/route_generator.dart:173-178`; `mobile/lib/screens/notification_screen.dart:121-142` | `NotificationPayload.parse` hanya mengenali `event_*` dan `proposal_*`. `RouteGenerator` melakukan `settings.arguments as ProposalModel` tanpa pemeriksaan tipe. | Notifikasi rekomendasi sponsor tidak bisa menavigasi ke halaman terkait; argumen rute yang rusak dapat menyebabkan `TypeError` crash. | **P2 (Sedang)** |
| **NOTIF-11** | Permintaan izin notifikasi dijalankan terlalu dini saat splash screen sebelum `runApp()` | `mobile/lib/main.dart:20-21`; `mobile/lib/services/notification_service.dart:191` | `NotificationService.init()` memanggil `_requestPermission()` secara langsung sebelum layar Login atau Beranda dirender. | Di Android 13+, meminta izin tanpa konteks pada layar awal memperbesar peluang pengguna menekan *Tolak*; juga tidak sinkron pada mode `initializeMessaging: false`. | **P2 (Sedang)** |
| **NOTIF-12** | Pembatasan daya OEM (HyperOS/MIUI) menunda alarm lokal terjadwal saat deep-idle/reboot | `mobile/lib/services/notification_service.dart:729` (`inexactAllowWhileIdle`); bukti uji fisik HP `2602DPT53G` (HyperOS `bucket=40`, `power_pending`) | Kebijakan penghematan baterai bawaan OEM membatasi eksekusi alarm background aplikasi yang belum disetel *Unrestricted*. | Pengingat lokal H-7 terjadwal tepat saat perangkat aktif, tetapi dapat tertunda di deep-idle/pascareboot pada perangkat OEM tertentu bila tidak dibantu push server atau setelan baterai pengguna. | **P2 (Sedang)** |

---

## C. Rekomendasi Perbaikan & Evaluasi Teknologi

### C.1 Evaluasi Teknologi: Local Notification vs Remote Push (FCM)

SPONTAN **tidak perlu menambah library baru di luar stack yang sudah ada** di `pubspec.yaml` (`flutter_local_notifications ^18.0.1` + `firebase_messaging ^17.1.0` + `timezone ^0.10.1` + `sqflite ^2.4.6`), kecuali **`firebase-admin`** di sisi backend (opsional/terpisah di Phase 4 setelah kredensial Service Account Firebase tim disepakati bersama Dhyva) dan **MethodChannel native ringan** di `MainActivity.kt` (tanpa perlu menambah plugin third-party baru seperti `permission_handler` atau `app_settings` sehingga lockfile tetap stabil!).

| Mekanisme | Fungsi Tepat di SPONTAN | Kapan Dipakai |
|---|---|---|
| **`flutter_local_notifications` (Local)** | Menampilkan **native Android heads-up notification** saat foreground, menjadwalkan pengingat **H-7 (`09.00 WIB`)** yang tetap bekerja saat offline, menampilkan notifikasi dari *data-only* FCM background handler, dan menyimpan notifikasi ke Android Notification Panel. | Foreground events, perubahan status terdeteksi lokal/REST, pengingat H-7 offline-capable, dan rendering data-only FCM. |
| **Android Notification Channel + Native Settings Helper (`MainActivity.kt`)** | Mendefinisikan channel dengan `Importance.max` / `Importance.high`, mengecek apakah izin OS aktif **dan** channel tidak dimatikan/diturunkan oleh pengguna/OEM, serta membuka langsung *App Notification Settings* / *Channel Notification Settings* Android. | Setiap kali halaman Notifikasi dibuka, aplikasi `resumed`, atau pengguna menekan tombol **Aktifkan Notifikasi**. |
| **`firebase_messaging` + Backend FCM HTTP v1 (`firebase-admin`)** | Mendorong notifikasi real-time dari server ke perangkat saat aplikasi **background** atau **terminated** (mis. saat status proposal berubah `Pending -> Accepted/Rejected` atau status event diperbarui dari server/perangkat lain). | Aktivitas sisi server ketika aplikasi klien tidak sedang terbuka. **Wajib** mengikat `fcm_token` ke `id_user` di tabel `user_device_tokens` dan **mencabutnya saat logout / ganti akun**. |

> **Catatan Kejujuran OS Android:** Sesuai kebijakan Android 13–16, apabila pengguna melakukan **Force Stop** manual melalui *App Info -> Force stop*, Android secara tegas menghentikan seluruh alarm lokal maupun penerima FCM sampai pengguna membuka kembali aplikasi. Sistem akan memulihkan riwayat & jadwal otomatis saat aplikasi dibuka kembali (catch-up), tanpa menjanjikan perilaku yang mustahil di OS.

### C.2 Rincian Rekomendasi Perbaikan per Area

1. **Perbaikan Permission, Channel, & UI Banner Ramah Pengguna (`NOTIF-01`, `NOTIF-03`, `NOTIF-11`):**
   - **Apa:** Pindahkan permintaan izin `POST_NOTIFICATIONS` dari pre-`runApp()` (`main.dart`) ke momentum kontekstual setelah pengguna masuk (`MainNavigationScreen._bootstrapSession` bila status masih `notDetermined`), atau saat menekan tombol **Aktifkan Notifikasi**.
   - **Native Android Helper (`MainActivity.kt`):** Tambahkan channel ringan `com.spontan.spontan/notification_settings` dengan 3 method:
     1. `getNotificationStatus(channelId)` -> mengembalikan `{ appEnabled, channelExists, channelBlocked, channelImportance, canHeadsUp }` langsung dari `NotificationManagerCompat` / `NotificationChannel` Android!
     2. `openNotificationSettings()` -> membuka `Settings.ACTION_APP_NOTIFICATION_SETTINGS` untuk package SPONTAN.
     3. `openChannelSettings(channelId)` -> membuka `Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS` langsung ke channel `spontan_high_importance` (sangat membantu di HyperOS/MIUI agar pengguna bisa mengaktifkan *Floating notifications* satu ketukan!).
   - **Lifecycle Refresh:** Pada `MainNavigationScreen.didChangeAppLifecycleState(AppLifecycleState.resumed)`, panggil `NotificationService.instance.refreshPermissionAndChannelStatus()` sehingga saat pengguna kembali dari Setelan Android, status banner langsung menghilang otomatis dan jadwal H-7 direkonsiliasi.
   - **Banner UI Ramah Pengguna (`notification_screen.dart`):** Ganti teks kaku saat ini dengan kartu informatif hanya ketika izin mati atau channel terblokir/tanpa heads-up:
     - Judul: **Notifikasi perangkat belum aktif** *(atau **Pop-up notifikasi dibatasi perangkat** bila izin aktif tetapi channel dimatikan/diturunkan)*
     - Isi: *Aktifkan notifikasi agar kamu tidak melewatkan informasi terbaru mengenai event, proposal, dan sponsorship.*
     - Tombol primer: **Aktifkan Notifikasi** (mencoba prompt runtime jika belum ditolak permanen; otomatis membuka Setelan Notifikasi Android jika sudah ditolak permanen atau channel dimatikan).

2. **Perbaikan Heads-up Notification & Konten Notification Panel (`NOTIF-02`, `NOTIF-03`, `NOTIF-07`):**
   - **Apa:** Hentikan penimpaan paksa `title`/`body` generik di `_showHeadsUpNotification()`, `presentEvent()`, dan `scheduleEvent()`. Tampilkan **judul dan isi relevan** (mis. judul `"Status event diperbarui"` / `"Proposal Diterima!"`, isi `"Status \"Seminar AI\" menjadi Aktif."` / `"Bank Nagari menyetujui proposal..."`), sambil **tetap menjaga privasi layar kunci** melalui `visibility: NotificationVisibility.private` (Android otomatis menyembunyikan isi detail saat perangkat terkunci dan menampilkan detail penuh ketika perangkat dibuka/unlocked!).
   - **Channel Terstruktur & Konsisten:** Samakan seluruh panggilan lokal memakai `Importance.max` dan `Priority.max`/`Priority.high` dengan `playSound: true`, `enableVibration: true`, `autoCancel: true`, `showWhen: true`, serta kategorisasi channel yang rapi (`spontan_high_importance` untuk pembaruan penting & pengingat agar kompatibel dengan `default_notification_channel_id` yang sudah ada di manifest).
   - **Small Icon Monokrom (`NOTIF-07`):** Tambahkan vector drawable monokrom putih transparan `mobile/android/app/src/main/res/drawable/ic_stat_spontan.xml` dan gunakan sebagai `AndroidInitializationSettings('ic_stat_spontan')`, `AndroidNotificationDetails(..., icon: 'ic_stat_spontan')`, serta `default_notification_icon` di `AndroidManifest.xml` (tetap mempertahankan `@mipmap/ic_launcher` sebagai `largeIcon` jika diinginkan).
   - **Pemisahan Penghapusan Panel vs Riwayat In-App:** Sudah dijamin oleh arsitektur SQLite v3 — swipe/dismiss di Android Notification Panel hanya menghapus item dari `NotificationManager` OS, tidak menyentuh `notifications_local`.

3. **Sinkronisasi In-App, Badge `unreadCount`, Format Waktu, & Deduplikasi Tunggal (`NOTIF-05`, `NOTIF-06`, `NOTIF-08`):**
   - **Badge Tab Notifikasi (`NOTIF-05`):** Tambahkan `ValueNotifier<int> unreadCount` (atau computed notifier) pada `NotificationRepository` yang selalu sinkron pada `initLocalStorage`, `addNotification`, `markRead`, `markAllRead`, dan `resetSession`, lalu tampilkan widget `Badge` Material 3 pada ikon tab `Notifikasi` di `MainNavigationScreen` (tampil hanya saat `unreadCount > 0`, format `99+` jika >99).
   - **Seragamkan Guard Presentasi Proposal & Event (`NOTIF-06`):** Lewatkan `notifyProposalSubmitted` & `notifyProposalStatusChanged` melalui jalur `claimPresentation(key)` + cek `notificationsEnabled()` sebelum `showSystemPopup()`, sehingga tidak pernah terjadi pop-up ganda maupun pemanggilan OS saat izin nonaktif.
   - **Format Waktu Dinamis (`NOTIF-08`):** Format tampilan waktu di `NotificationScreen` langsung dari `occurred_at` (mis. `"Baru saja"`, `"5 menit lalu"`, `"2 jam lalu"`, `"10 Des, 09:00"`) dan urutkan hasil load SQLite terbaru di atas (`occurred_at DESC`).

4. **Evaluasi & Rancangan Backend Push Notification FCM (`NOTIF-04`, `NOTIF-09`):**
   - **Kebutuhan:** Untuk benar-benar memenuhi tabel kondisi **Background** dan **Terminated** saat status proposal berubah (`Pending -> Accepted/Rejected`) atau event diperbarui dari perangkat lain, backend Express perlu mengirim FCM push.
   - **Perubahan Backend Aditif (Tanpa Merusak Modul 2/3):**
     - Tambah tabel baru `user_device_tokens (id, id_user FK, fcm_token UNIQUE, platform, updated_at, revoked_at)` lewat skrip migrasi aditif terpisah (tanpa menyentuh tabel `users`, `events`, `kebutuhan_sponsorship`, `proposals`).
     - Tambah 2 endpoint JWT-protected baru:
       - `POST /api/notifications/device-token` (simpan/upsert token milik `req.user.id_user`, pindahkan kepemilikan bila token yang sama sebelumnya dipakai akun lain di HP yang sama!).
       - `DELETE /api/notifications/device-token` (hapus/cabut token saat pengguna logout!).
     - Tambah service opsional `backend/src/services/fcmPushService.js` memakai `firebase-admin` (aktif hanya jika env `FIREBASE_SERVICE_ACCOUNT_JSON` / `GOOGLE_APPLICATION_CREDENTIALS` dikonfigurasi; **fail-safe no-op** dengan log aman jika kredensial belum disetel agar dev lokal & test suite tetap 100% lulus tanpa bergantung internet!).
     - Kirim payload FCM bertipe **data-only terstruktur** (`v=2`, `type`, `ownerId`, `eventId`/`proposalId`, `businessKey`, `title`, `body`) — atau hybrid `notification`+`data` sesuai keputusan tim — dengan `android.priority = 'high'` dan `channel_id = 'spontan_high_importance'`.
     - Pada Flutter `firebaseMessagingBackgroundHandler`: verifikasi `payload.ownerId == await db.getOwnerUserId()`, simpan hint ke SQLite, lalu tampilkan notifikasi lokal lewat `FlutterLocalNotificationsPlugin` pada channel `spontan_high_importance` agar langsung muncul sebagai heads-up & masuk panel Android meski aplikasi di background/terminated!
     - Saat logout (`SessionData.signOut`): panggil `DELETE /api/notifications/device-token` (best-effort) + `FirebaseMessaging.instance.deleteToken()` + `cancelAll()` agar akun lama tidak menerima push lagi.
   - **Risiko & Dampak ke Modul Lain:**
     - **Modul 2 (Dhyva):** Positif — tidak mengubah kontrak `proposalController.js` eksisting; trigger push hanya dipanggil *after commit* (`afterCommit`) di `proposalController.js` saat status proposal berubah, dengan try/catch non-blocking sehingga gagal kirim FCM tidak pernah menggagalkan transaksi SQL.
     - **Modul 3 (Wanda):** Nol breaking change; tipe notifikasi `sponsor_matching` didukung secara opsional pada router tanpa memaksa perubahan API bookmark.
     - **Keamanan Kredensial:** Service account key Firebase **DILARANG** masuk ke Git; hanya dibaca lewat environment variable atau file rahasia di luar repo.

5. **Penyempurnaan Navigasi & Validasi Akses (`NOTIF-10`):**
   - Perluas `NotificationPayload.parse()` untuk mendukung `sponsor_matching` / `matching` (mengarahkan ke `AppRoutes.eventDetail` terkait atau tab rekomendasi dengan validasi `ownerId`).
   - Amankan `RouteGenerator` kasus `AppRoutes.proposalDetail` agar memeriksa `settings.arguments is ProposalModel` sebelum cast.
   - Pada `NotificationScreen` saat item diketuk: jika `isEventUnavailable == true`, tampilkan SnackBar informatif `"Event terkait sudah tidak tersedia."` secara instan tanpa request API yang pasti `404`, sambil tetap menandai item dibaca.

### C.3 Matriks File Terdampak

| Area | File Terdampak |
|---|---|
| **Android Native & Resources** | `mobile/android/app/src/main/AndroidManifest.xml`, `mobile/android/app/src/main/kotlin/com/spontan/spontan/MainActivity.kt`, `mobile/android/app/src/main/res/drawable/ic_stat_spontan.xml` *(baru)* |
| **Flutter Notification Core** | `mobile/lib/services/notification_service.dart`, `mobile/lib/services/event_notification_coordinator.dart`, `mobile/lib/repositories/notification_repository.dart`, `mobile/lib/models/notification_payload.dart` |
| **Flutter UI, Lifecycle, & Routing** | `mobile/lib/main.dart`, `mobile/lib/screens/main_navigation_screen.dart`, `mobile/lib/screens/notification_screen.dart`, `mobile/lib/routes/route_generator.dart`, `mobile/lib/core/services/session_data.dart`, `mobile/lib/core/services/api_service.dart`, `mobile/lib/core/constants/api_constants.dart` |
| **Backend (Phase 4 — Push FCM)** | `backend/package.json`, `backend/.env.example`, `backend/src/scripts/migrateNotificationsFcm.js` *(baru)*, `backend/src/scripts/initDb.js`, `backend/src/services/fcmPushService.js` *(baru)*, `backend/src/controllers/notificationTokenController.js` *(baru)*, `backend/src/routes/notificationRoutes.js` *(baru)*, `backend/src/server.js`, `backend/src/controllers/eventController.js` (hook non-blocking afterCommit), `backend/src/controllers/proposalController.js` (hook non-blocking afterCommit) |
| **Pengujian** | `mobile/test/phase4_notifications_test.dart`, `mobile/test/modul2_api_sync_test.dart`, `backend/src/scripts/testPhase4EventVersions.js`, `backend/src/scripts/testPhase5Integration.js` |

---

## D. Rancangan Alur Notifikasi (Mermaid)

### D.1 Arsitektur End-to-End (Aktivitas Bisnis -> Backend/FCM -> Android OS -> In-App)

```mermaid
flowchart TD
    A["Aktivitas Bisnis (Modul 1/2/3)<br/>Status Event, H-7 Event, Status Proposal"] --> B{"Sumber Pemicu"}

    B -->|"Aksi Server / Status Berubah"| C["Backend Express + MySQL<br/>Commit Transaksi + Versi"]
    C --> D["fcmPushService (After-Commit)<br/>Cek user_device_tokens aktif"]
    D -->|"Token Tersedia & FCM Aktif"| E["Firebase Cloud Messaging (FCM)<br/>Priority: High + Payload v2"]
    D -->|"Offline / FCM Belum Aktif"| F["Client Sync REST saat App Dibuka/Resume"]

    B -->|"Jadwal Lokal H-7 (09.00 WIB)"| G["EventNotificationCoordinator<br/>zonedSchedule (AlarmManager)"]

    E --> H{"Kondisi Aplikasi di Android"}
    H -->|"Foreground"| I["FirebaseMessaging.onMessage<br/>Verifikasi Owner + Dedup business_key"]
    H -->|"Background / Terminated"| J["firebaseMessagingBackgroundHandler<br/>Cek Owner SQLite + Queue Hint"]

    F --> I
    G --> K["ScheduledNotificationReceiver<br/>Tampilkan di OS saat Jatuh Tempo"]

    I --> L{"Cek Izin OS & Channel<br/>areNotificationsEnabled + canHeadsUp"}
    J --> L

    L -->|"Diizinkan & Channel Aktif"| M["Android Heads-Up Notification<br/>Channel: spontan_high_importance (MAX)<br/>Icon: ic_stat_spontan, vis: PRIVATE"]
    L -->|"Ditolak / Channel Dibatasi"| N["Lewati Pop-up OS<br/>Tampilkan Banner Ramah di UI"]

    M --> O["Android Notification Panel<br/>Tetap Ada Sampai Dihapus User"]
    K --> O

    I --> P["NotificationRepository + SQLite v3<br/>Simpan Riwayat, Dedup, Update Badge unreadCount"]
    N --> P
    J --> P

    O -->|"User Swipe Hapus di Panel"| Q["Hilang dari Panel Android Saja<br/>Riwayat SQLite In-App Tetap Utuh"]
    O -->|"User Tap Notifikasi"| R["Tap Handler (Warm / Cold Start)<br/>Tunggu SessionData.prepareForNavigation"]
    P -->|"User Tap Kartu di Tab Notifikasi"| R

    R --> S{"Verifikasi Owner & Data via REST"}
    S -->|"Sah & Tersedia"| T["Tandai Dibaca + Buka Halaman Tujuan<br/>Detail Event / Detail Proposal / Rekomendasi"]
    S -->|"Dihapus / Beda Akun / 401"| U["Tampilkan Pesan Aman / Redirect Login<br/>(Zero Crash)"]
```

### D.2 Alur Permission, Channel, & Isolasi Sesi (Login -> Aktivitas -> Logout)

```mermaid
sequenceDiagram
    participant U as Pengguna Android
    participant UI as MainNavigation / NotificationScreen
    participant NS as NotificationService
    participant AN as MainActivity (Android Native)
    participant API as Backend SPONTAN

    U->>UI: Login Akun A & masuk Beranda
    UI->>NS: bindVerifiedSession(userA) & refreshPermissionAndChannelStatus()
    NS->>AN: getNotificationStatus("spontan_high_importance")
    AN-->>NS: { appEnabled: false, canHeadsUp: false }
    UI-->>U: Tampilkan banner ramah "Notifikasi perangkat belum aktif" + tombol "Aktifkan Notifikasi"
    U->>UI: Ketuk "Aktifkan Notifikasi"
    alt Belum ditolak permanen
        NS->>U: Dialog runtime POST_NOTIFICATIONS
    else Ditolak permanen / Channel dimatikan OEM
        NS->>AN: openNotificationSettings() / openChannelSettings()
        U->>AN: Aktifkan izin & Floating Notifications di Setelan Android
    end
    U->>UI: Kembali ke aplikasi (AppLifecycleState.resumed)
    UI->>NS: refreshPermissionAndChannelStatus()
    NS->>AN: getNotificationStatus("spontan_high_importance")
    AN-->>NS: { appEnabled: true, canHeadsUp: true }
    NS->>API: POST /api/notifications/device-token (Bearer JWT A, fcmToken)
    UI-->>U: Banner hilang otomatis & jadwal H-7 direkonsiliasi

    U->>UI: Logout dari Akun A
    UI->>API: DELETE /api/notifications/device-token (best-effort)
    UI->>NS: clearPendingSessionState() + deleteToken() + cancelAll()
    Note over NS,AN: Seluruh jadwal H-7, notifikasi aktif, token FCM, dan SQLite lokal Akun A dibersihkan
```

---

## E. Master Task Checklist

### Phase 1 — Audit dan Baseline *(Selesai)*
- [x] **N1.1** Audit menyeluruh layanan notifikasi Flutter, koordinator H-7, SQLite v3, AndroidManifest, MainActivity, Gradle, `pubspec.yaml`, backend, dan PRD v1.1.
- [x] **N1.2** Identifikasi akar permasalahan (`NOTIF-01` s.d. `NOTIF-12`) lengkap dengan bukti file/baris kode.
- [x] **N1.3** Dokumentasikan fitur eksisting yang wajib dipertahankan & tetapkan baseline uji (`110/110` Flutter VM, `7` suite backend lulus, `P5.1` Android 16 lulus).
- [x] **N1.4 (Gate Persetujuan)** Review dokumen `AUDIT_DAN_RENCANA_PENYEMPURNAAN_NOTIFIKASI.md` dan persetujuan pengguna untuk memulai Phase 2–6 (termasuk backend FCM fail-safe untuk `notifikasi-2411521001`).

### Phase 2 — Permission, Notification Channel, & Aset Ikon Android *(Selesai & Teruji)*
- [x] **N2.1** Tambahkan ikon notifikasi monokrom transparan `mobile/android/app/src/main/res/drawable/ic_stat_spontan.xml` dan perbarui referensi small icon pada `AndroidManifest.xml` & `NotificationService`.
- [x] **N2.2** Tambahkan MethodChannel native `com.spontan.spontan/notification_settings` di `MainActivity.kt` (`getNotificationStatus`, `openNotificationSettings`, `openChannelSettings`).
- [x] **N2.3** Pindahkan permintaan izin dari pre-`runApp()` ke alur kontekstual pasca-login, periksa status izin + channel pada `AppLifecycleState.resumed`, dan sempurnakan status `NotificationDeviceStatus` di `NotificationService`.
- [x] **N2.4** Perbarui banner di `NotificationScreen` menjadi kartu ramah pengguna (**"Notifikasi perangkat belum aktif"** + tombol **"Aktifkan Notifikasi"**) yang hanya tampil ketika izin/channel belum siap.
- **DoD Phase 2:** Teruji di unit/widget test (`T-NOTIF-FL-03`) dan kompilasi APK Android 16 (`ec4bbe66...`).

### Phase 3 — Heads-Up Notification, Notification Panel, & Sinkronisasi In-App *(Selesai & Teruji)*
- [x] **N3.1** Perbaiki `_showHeadsUpNotification()`, `presentEvent()`, dan `scheduleEvent()` agar menampilkan **judul & isi notifikasi yang relevan** saat layar terbuka sambil menjaga `NotificationVisibility.private` untuk privasi lockscreen, dan samakan `Importance.max` / `Priority.max` untuk heads-up.
- [x] **N3.2** Seragamkan `notifyProposalSubmitted` & `notifyProposalStatusChanged` agar melewati `claimPresentation()` + cek `notificationsEnabled()` sebelum `showSystemPopup()`.
- [x] **N3.3** Pastikan `FirebaseMessaging.onMessage` foreground memunculkan heads-up notification + menyimpan riwayat tanpa duplikasi via `business_key`.
- [x] **N3.4** Tambahkan `unreadCount` reaktif di `NotificationRepository` + widget `Badge` pada tab Notifikasi di `MainNavigationScreen`, format waktu relatif/aktual dari `occurred_at`, dan urutkan riwayat terbaru di atas (`occurred_at DESC`).
- **DoD Phase 3:** Teruji di `T-NOTIF-FL-01`, `T-NOTIF-FL-02`, `T-NOTIF-FL-03` (`115/115` Flutter VM lulus).

### Phase 4 — Background, Terminated, & Push Notification FCM End-to-End *(Implementasi Selesai & Teruji Fail-Safe)*
- [x] **N4.1** Tambahkan migrasi aditif `user_device_tokens` (`migrateNotificationsFcm.js`) di backend serta endpoint `POST /api/notifications/device-token`, `DELETE /api/notifications/device-token`, & `GET /api/notifications/push-status` (JWT-protected, transfer ownership antar-akun pada perangkat sama).
- [x] **N4.2** Implementasikan `backend/src/services/fcmPushService.js` (primary `firebase-admin` + fallback native FCM HTTP v1 RS256 untuk proyek `notifikasi-2411521001` + fail-safe no-op bila env kredensial tidak diisi) dan pasang hook *after-commit* non-blocking pada `proposalController.js` dan `eventController.js`.
- [x] **N4.3** Hubungkan `NotificationService` Flutter untuk mengirim `fcmToken` ke backend saat login / `onTokenRefresh` dan mencabut token di backend (batas waktu 2 detik) + `deleteToken()` saat `SessionData.signOut()`.
- [x] **N4.4** Perbarui `firebaseMessagingBackgroundHandler` agar pesan *data-only* FCM milik owner aktif langsung menampilkan notifikasi sistem lokal pada channel `spontan_high_importance` sambil menyimpan hint ke SQLite tanpa duplikasi saat aplikasi dibuka.
- **DoD Phase 4:** Teruji di `test:phase5` (`41/41`, mencakup `T-NOTIF-BE-01..05`) dan `T-NOTIF-FL-05`. Pengiriman nyata ke server Google FCM aktif otomatis setelah operator menyetel `FIREBASE_SERVICE_ACCOUNT_PATH` (file JSON Service Account proyek `notifikasi-2411521001` di luar repo) dan menjalankan `npm run migrate:notifications-fcm` pada DB lokal/server.

### Phase 5 — Integrasi Antarmodul & Navigasi Tap Aman *(Selesai & Teruji)*
- [x] **N5.1** Perluas `NotificationPayload` dan `handleDataNavigation` untuk mendukung navigasi `event_detail`, `proposal_detail`, dan `sponsor_matching` (dengan pengecekan tipe aman di `RouteGenerator` untuk `proposalDetail`).
- [x] **N5.2** Tangani tap kartu `event_unavailable` secara instan di `NotificationScreen` tanpa request gagal yang tidak perlu.
- [x] **N5.3** Verifikasi nol duplikasi/regresi terhadap Modul 2 (Dhyva) dan Modul 3 (Wanda) (`115/115` Flutter + `7/7` suite backend lulus).

### Phase 6 — Pengujian Menyeluruh & Regresi Perangkat Fisik *(Otomatis Selesai; Verifikasi Fisik APK Baru Menunggu Instalasi)*
- [x] **N6.1** Tambahkan 10 kasus uji otomatis baru (`T-NOTIF-BE-01..05` & `T-NOTIF-FL-01..05`).
- [x] **N6.2** Jalankan seluruh 7 suite backend (`167/167`, `9/9`, `18/18`, `16/16`, `45/45`, `51/51`, `41/41`) + `flutter analyze --no-pub` (0 issues) + `flutter test --no-pub --concurrency=1` (`115/115`) + build APK `com.spontan.spontan` (`ec4bbe66...`).
- [ ] **N6.3** Pasang `/sdcard/Download/spontan-main-notif.apk` di HP fisik (`2602DPT53G`), jalankan migrasi `npm run migrate:notifications-fcm` + setel `FIREBASE_SERVICE_ACCOUNT_PATH` untuk proyek `notifikasi-2411521001`, lalu verifikasi langsung push FCM background/terminated & tampilan heads-up ikon baru di perangkat fisik.

---

## F. Testing dan Acceptance Criteria

> **Status Saat Ini:** Seluruh skenario `T-NOTIF-01` s.d. `T-NOTIF-12` di bawah merupakan rencana verifikasi target (**BELUM DIJALANKAN** untuk kode penyempurnaan karena belum ada implementasi kode pada tahap audit ini).

| ID Uji | Skenario | Kondisi Awal | Langkah Pengujian | Hasil yang Diharapkan | Kriteria Keberhasilan |
|---|---|---|---|---|---|
| **T-NOTIF-01** | Heads-up notification saat Foreground | Akun A login, izin & channel aktif, layar unlocked | Ubah status event `Draft -> Aktif` atau kirim proposal -> `Pending` | Pop-up heads-up muncul di bagian atas layar dengan ikon monokrom SPONTAN, judul & isi spesifik, lalu menghilang otomatis | Pop-up native tampil (bukan Snackbar/Dialog), judul/isi akurat, masuk ke panel & riwayat in-app |
| **T-NOTIF-02** | Notification Panel & independensi riwayat | Ada 1 notifikasi aktif di Android Notification Panel | Swipe dari atas layar, baca judul/isi/waktu, lalu swipe-hapus notifikasi di panel; buka tab Notifikasi in-app | Notifikasi hilang dari panel Android, tetapi **tetap ada** di daftar riwayat halaman Notifikasi SPONTAN | Penghapusan panel tidak menghapus baris SQLite lokal |
| **T-NOTIF-03** | Penerimaan saat Background | Akun A login, aplikasi dipindah ke Home / buka aplikasi lain | Trigger pembaruan status proposal/event dari backend (FCM) atau alarm H-7 due | Notifikasi muncul di atas layar (heads-up) & menetap di Notification Panel | Diterima tanpa membuka aplikasi; tap membuka halaman detail yang tepat |
| **T-NOTIF-04** | Penerimaan saat Terminated (non force-stop) | Akun A login, aplikasi di-swipe tutup dari Recents (bukan Force Stop), koneksi aktif | Trigger push FCM dari backend untuk Akun A | Notifikasi muncul di Notification Panel; saat ditekan, aplikasi cold-start, memulihkan sesi Keystore A, lalu membuka Detail Event/Proposal | Cold-start navigasi sukses, status terbaca ter-update, 0 duplikasi |
| **T-NOTIF-05** | Izin ditolak -> tombol Aktifkan -> Setelan Android -> Kembali | Fresh install, pengguna menolak izin `POST_NOTIFICATIONS` | Buka tab Notifikasi -> cek banner ramah -> ketuk **Aktifkan Notifikasi** -> aktifkan di Setelan Android -> kembali ke app | Banner `"Notifikasi perangkat belum aktif"` tampil saat ditolak; riwayat in-app tetap tercatat; begitu kembali setelah diaktifkan, banner hilang otomatis | Status izin ter-refresh otomatis pada `resumed`, tanpa restart app |
| **T-NOTIF-06** | Channel dimatikan / Floating dimatikan pengguna | Izin aplikasi aktif, tetapi channel `spontan_high_importance` dimatikan di Setelan Android | Kembali ke aplikasi dan buka tab Notifikasi | Aplikasi mendeteksi channel diblokir/dibatasi dan menampilkan banner panduan yang membuka langsung *Channel Settings* | `getNotificationStatus` mendeteksi `channelBlocked`/`!canHeadsUp` secara akurat |
| **T-NOTIF-07** | Badge `unreadCount` & Tandai Semua Dibaca | 2 notifikasi baru belum dibaca | Cek angka badge di tab Notifikasi (`2`), buka 1 item -> cek badge (`1`), ketuk `Tandai semua dibaca` -> cek badge hilang | Badge sinkron real-time di seluruh tab dan bertahan setelah restart aplikasi | `unreadCount` konsisten antara memori, UI badge, dan SQLite v3 |
| **T-NOTIF-08** | Anti-duplikasi & format waktu aktual | Notifikasi masuk lewat FCM lalu aplikasi melakukan REST refresh berulang | Bandingkan jumlah item di riwayat & label waktu setelah beberapa menit | Hanya 1 entri per `business_key` (0 duplikasi); label waktu dihitung dinamis dari `occurred_at` (bukan statis `"Baru saja"`) | 0 duplikasi lintas FCM + REST retry; waktu akurat |
| **T-NOTIF-09** | Offline -> Reconnect | Perangkat offline saat event/proposal berubah di server | Buka aplikasi saat offline -> nyalakan koneksi -> pull-to-refresh / resume | Saat offline riwayat lama tetap terbaca; saat online riwayat tersinkronisasi dan memunculkan notifikasi pembaruan sekali | Tidak crash saat offline; sinkronisasi pulih otomatis saat online |
| **T-NOTIF-10** | Logout & Ganti Akun (Isolasi Penuh) | Akun A login & memiliki notifikasi + jadwal H-7 + `fcmToken` terdaftar | Logout Akun A -> kirim push ke Akun A -> Login Akun B | Token perangkat dicabut dari Akun A di backend, jadwal H-7 & panel A dibersihkan, Akun B tidak menerima notifikasi/riwayat Akun A | 0 kebocoran notifikasi lintas akun (baik in-app, panel, maupun push) |
| **T-NOTIF-11** | Navigasi tap kondisi error/edge case | Notifikasi menunjuk event yang sudah dihapus / sesi 401 / akun berbeda | Ketuk notifikasi dari panel atau riwayat | Menampilkan pesan aman (`Event sudah tidak tersedia` / redirect ke Login jika 401) tanpa crash | Zero unhandled exception pada seluruh kasus negatif |
| **T-NOTIF-12** | Regresi Modul 1, Modul 2, dan Modul 3 | Seluruh perubahan Phase 2–5 terpasang | Jalankan 7 suite backend + `flutter analyze` + seluruh `flutter test --concurrency=1` | Seluruh suite eksisting dan baru lulus 100% | 0 regresi pada fitur Dhyva (Kebutuhan/Proposal/PDF) dan Wanda (Matching/Bookmark/Tracking) |

---

## G. Prompt AI Implementasi Bertahap

Gunakan prompt berikut secara berurutan **setelah menyetujui rencana audit ini**. Setiap prompt dirancang terisolasi agar aman terhadap pekerjaan Modul 2 (Dhyva) dan Modul 3 (Wanda).

---

### PROMPT FASE 2 — Permission Kontekstual, Native Notification Channel Check, Small Icon, & Banner UI Ramah

```markdown
### Konteks & Referensi
Berdasarkan dokumen `docs/AUDIT_DAN_RENCANA_PENYEMPURNAAN_NOTIFIKASI.md`, kerjakan **Phase 2 (`N2.1`–`N2.4`)** untuk menyelesaikan temuan `NOTIF-01`, `NOTIF-03` (deteksi channel), `NOTIF-07`, dan `NOTIF-11`.

### Tujuan
1. Menyediakan small icon monokrom Android (`drawable/ic_stat_spontan.xml`) agar ikon notifikasi tampil bersih di status bar & panel.
2. Menambahkan helper native di `MainActivity.kt` (`com.spontan.spontan/notification_settings`) untuk membaca status izin OS + status/importance channel `spontan_high_importance` serta membuka *App/Channel Notification Settings*.
3. Memindahkan permintaan izin notifikasi ke waktu kontekstual pasca-login dan menyegarkan status izin/channel otomatis saat `AppLifecycleState.resumed`.
4. Mengganti banner kaku di `NotificationScreen` dengan kartu ramah pengguna ("Notifikasi perangkat belum aktif" + tombol "Aktifkan Notifikasi") yang hanya muncul bila izin/channel belum siap.

### File Target
- `mobile/android/app/src/main/res/drawable/ic_stat_spontan.xml` (baru)
- `mobile/android/app/src/main/AndroidManifest.xml`
- `mobile/android/app/src/main/kotlin/com/spontan/spontan/MainActivity.kt`
- `mobile/lib/main.dart`
- `mobile/lib/services/notification_service.dart`
- `mobile/lib/screens/main_navigation_screen.dart`
- `mobile/lib/screens/notification_screen.dart`
- `mobile/test/phase4_notifications_test.dart`

### Batasan Wajib
- Jangan mengubah `secure_auth_storage` di `MainActivity.kt`, schema SQLite v3, kode backend, atau file milik Modul 2/3.
- Jangan menambah package pub.dev baru jika tidak diperlukan (gunakan MethodChannel native Android).
- Pertahankan perilaku fail-safe bila izin ditolak (riwayat in-app tetap berfungsi normal).

### Verifikasi Wajib
- `flutter analyze --no-pub` (0 issues)
- `flutter test --no-pub --concurrency=1` (seluruh tes lama + tes baru status permission/channel & banner UI lulus 100%)
- Cek build debug APK Android (`flutter build apk --debug --no-pub`) tanpa error resource.
```

---

### PROMPT FASE 3 — Native Heads-Up Konten Relevan, Notification Panel, Badge `unreadCount`, Format Waktu, & Anti-Duplikasi

```markdown
### Konteks & Referensi
Berdasarkan `docs/AUDIT_DAN_RENCANA_PENYEMPURNAAN_NOTIFIKASI.md` (setelah Phase 2 lulus), kerjakan **Phase 3 (`N3.1`–`N3.4`)** untuk menyelesaikan temuan `NOTIF-02`, `NOTIF-03` (heads-up konsisten & foreground FCM), `NOTIF-05`, `NOTIF-06`, dan `NOTIF-08`.

### Tujuan
1. Menampilkan judul dan isi notifikasi yang relevan pada native Android heads-up notification & notification panel (`_showHeadsUpNotification`, `presentEvent`, `scheduleEvent`) sambil mempertahankan `NotificationVisibility.private` untuk keamanan lockscreen dan `Importance.max` / `Priority.max`.
2. Menyeragamkan jalur `notifyProposalSubmitted` & `notifyProposalStatusChanged` agar memakai `claimPresentation()` + cek `notificationsEnabled()` sebelum `showSystemPopup()`.
3. Memastikan `FirebaseMessaging.onMessage` di foreground memunculkan heads-up notification sekaligus mencatat riwayat tanpa duplikasi (`business_key`).
4. Menambahkan `unreadCount` reaktif di `NotificationRepository` + widget `Badge` di tab Notifikasi `MainNavigationScreen`, memformat waktu riwayat secara dinamis dari `occurred_at`, dan mengurutkan riwayat terbaru di atas.

### File Target
- `mobile/lib/services/notification_service.dart`
- `mobile/lib/services/event_notification_coordinator.dart`
- `mobile/lib/repositories/notification_repository.dart`
- `mobile/lib/core/services/local_database.dart` (urutan baca `occurred_at` tanpa mengubah `dbVersion = 3`)
- `mobile/lib/screens/main_navigation_screen.dart`
- `mobile/lib/screens/notification_screen.dart`
- `mobile/test/phase4_notifications_test.dart`

### Batasan Wajib
- Jangan menurunkan versi SQLite (`dbVersion` tetap `3`) atau menghapus kompatibilitas `ProposalRepository`.
- Jangan membocorkan JWT, password, atau data akun lain ke payload/notifikasi.
- Pastikan menghapus notifikasi di Notification Panel tidak menghapus riwayat SQLite in-app.

### Verifikasi Wajib
- `flutter analyze --no-pub` (0 issues)
- `flutter test --no-pub --concurrency=1` (seluruh suite lulus, termasuk tes baru badge `unreadCount`, format waktu `occurred_at`, konten heads-up, dan anti-duplikasi proposal/event).
```

---

### PROMPT FASE 4 — Background, Terminated, Device Token Management, & Backend Push FCM (Fail-Safe)

```markdown
### Konteks & Referensi
Berdasarkan `docs/AUDIT_DAN_RENCANA_PENYEMPURNAAN_NOTIFIKASI.md` (setelah Phase 3 lulus dan koordinasi kredensial Firebase tim dikonfirmasi), kerjakan **Phase 4 (`N4.1`–`N4.4`)** untuk menyelesaikan temuan `NOTIF-04` dan `NOTIF-09`.

### Tujuan
1. Menambahkan migrasi aditif `user_device_tokens` di backend + endpoint JWT-protected `POST /api/notifications/device-token` (upsert & alih kepemilikan jika token pindah akun di HP yang sama) dan `DELETE /api/notifications/device-token` (pencabutan saat logout).
2. Menambahkan `backend/src/services/fcmPushService.js` (`firebase-admin` fail-safe no-op bila env kredensial tidak disetel) serta hook non-blocking pasca-commit pada perubahan status proposal (`proposalController.js`) dan status event (`eventController.js`).
3. Menyinkronkan `fcmToken` dari Flutter ke backend saat login/token refresh dan mencabutnya + `deleteToken()` saat `SessionData.signOut()`.
4. Memperbarui `firebaseMessagingBackgroundHandler` agar pesan *data-only* FCM milik owner aktif langsung menampilkan notifikasi sistem lokal pada channel `spontan_high_importance` sambil menyimpan hint ke SQLite tanpa duplikasi.

### File Target
- `backend/package.json`, `backend/.env.example`
- `backend/src/scripts/migrateNotificationsFcm.js` (baru), `backend/src/scripts/initDb.js`
- `backend/src/services/fcmPushService.js` (baru)
- `backend/src/controllers/notificationTokenController.js` (baru), `backend/src/routes/notificationRoutes.js` (baru), `backend/src/server.js`
- `backend/src/controllers/eventController.js`, `backend/src/controllers/proposalController.js` (hook afterCommit non-blocking)
- `mobile/lib/core/constants/api_constants.dart`, `mobile/lib/core/services/api_service.dart`, `mobile/lib/core/services/session_data.dart`, `mobile/lib/services/notification_service.dart`
- Suite uji backend & Flutter terkait

### Batasan Wajib
- Jangan pernah menyimpan file service account key atau secret Firebase di dalam repositori Git.
- Jangan merusak transaksi SQL jika pengiriman FCM gagal/timeout (wajib *after-commit* & try/catch non-blocking).
- Jangan mengubah tabel/FK eksisting milik Modul 2 & 3 atau mereset `spontan_db`.

### Verifikasi Wajib
- Seluruh 7 suite backend (`test:modul1`, `test:readiness`, `test:smoke-phase1`, `test:phase2`, `test:phase3`, `test:phase4`, `test:phase5`) + tes baru token lifecycle & isolasi logout lulus 100%.
- `flutter analyze --no-pub` dan `flutter test --no-pub --concurrency=1` lulus 100%.
```

---

### PROMPT FASE 5 — Integrasi Lintas Modul & Penyempurnaan Navigasi Tap Notifikasi

```markdown
### Konteks & Referensi
Berdasarkan `docs/AUDIT_DAN_RENCANA_PENYEMPURNAAN_NOTIFIKASI.md` (setelah Phase 3/4 lulus), kerjakan **Phase 5 (`N5.1`–`N5.3`)** untuk menyelesaikan temuan `NOTIF-10`.

### Tujuan
1. Memperluas `NotificationPayload` dan `NotificationService.handleDataNavigation` agar mendukung navigasi ke Detail Event (`event_detail`/`deadline_event`/`event_status`), Detail Proposal (`proposal_detail`/`proposal_status`), dan Rekomendasi Sponsor (`sponsor_matching`).
2. Mengamankan `RouteGenerator` kasus `AppRoutes.proposalDetail` terhadap argumen null/salah tipe.
3. Menangani tap item `event_unavailable` di `NotificationScreen` secara langsung dengan umpan balik ramah pengguna tanpa memicu panggilan API yang gagal.

### File Target
- `mobile/lib/models/notification_payload.dart`
- `mobile/lib/services/notification_service.dart`
- `mobile/lib/routes/route_generator.dart`
- `mobile/lib/screens/notification_screen.dart`
- `mobile/test/phase4_notifications_test.dart`

### Batasan Wajib
- Jangan menghilangkan verifikasi kepemilikan REST (`ownerId` + `sessionEpoch`) sebelum membuka halaman tujuan.
- Jangan merusak rute Modul 2 (Dhyva) dan Modul 3 (Wanda) di `RouteGenerator`.

### Verifikasi Wajib
- `flutter analyze --no-pub` dan `flutter test --no-pub --concurrency=1` lulus 100%, mencakup tes navigasi seluruh tipe notifikasi dan kasus negatif (data dihapus, beda akun, sesi 401).
```

---

### PROMPT FASE 6 — Verifikasi Akhir & Uji Perangkat Fisik Android (End-to-End)

```markdown
### Konteks & Referensi
Berdasarkan `docs/AUDIT_DAN_RENCANA_PENYEMPURNAAN_NOTIFIKASI.md` (setelah Phase 2–5 selesai), kerjakan **Phase 6 (`N6.1`–`N6.3`)** untuk mengeksekusi seluruh matriks penerimaan `T-NOTIF-01` s.d. `T-NOTIF-12` pada lingkungan otomatis dan perangkat fisik Android.

### Tujuan
1. Menjalankan ulang seluruh 7 suite backend, `flutter analyze`, dan seluruh suite `flutter test --concurrency=1`.
2. Membangun APK uji terbaru dan memverifikasi secara langsung di perangkat fisik Android:
   - Heads-up pop-up (foreground) + ikon monokrom + konten relevan.
   - Notification panel swipe-hapus tidak menghapus riwayat in-app.
   - Background & terminated delivery (non force-stop) + cold-start tap ke halaman tujuan.
   - Izin ditolak -> tombol Aktifkan Notifikasi -> Setelan Android -> kembali (banner hilang otomatis).
   - Channel dimatikan terdeteksi.
   - Badge `unreadCount`, format waktu dinamis, offline/reconnect, logout, dan ganti akun A->B.
3. Memperbarui dokumen bukti hasil uji dengan status PASS/FAIL objektif (termasuk catatan jujur batasan OS seperti Force Stop dan kebijakan baterai OEM).

### Batasan Wajib
- Jangan memalsukan hasil PASS jika suatu skenario tidak benar-benar dijalankan di perangkat fisik.
- Jangan menyimpan token, password, atau screenshot data pribadi di dokumen bukti.
- Jangan melakukan `git push` atau `merge` tanpa persetujuan eksplisit pengguna.
```
