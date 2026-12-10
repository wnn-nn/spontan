# Phase 4 — Notifikasi event Modul 1

Keputusan pengguna, 9 Desember 2026: **jadwal lokal Android + REST**, riwayat per
perangkat, H-7 **09.00 Asia/Jakarta**, eligible **Draft/Aktif**, catch-up sekali
sebelum event mulai. Push bisnis lintas perangkat saat aplikasi tertutup tidak
termasuk keputusan ini. Konfigurasi/proyek Firebase bersama tidak diubah.
Persetujuan pengguna ini tidak dinyatakan sebagai tanda tangan Anggun/Dhyva.

## Kontrak waktu dan delivery (P4.1)

- DATE event ditafsirkan sebagai kalender Jakarta. H-7 dihitung dari tanggal mulai,
  bukan selisih 168 jam dari jam pembuatan. Target 09.00 WIB = 02.00 UTC.
- Alarm `inexactAllowWhileIdle` memakai flutter_local_notifications 18.0.1.
  Tidak meminta izin exact alarm. Alarm tidak memiliki jaminan ketepatan menit;
  pada Android 12+ biasanya dalam satu jam, dengan pengecualian pembatasan daya/Doze.
  [Dokumentasi Android](https://developer.android.com/develop/background-work/services/alarms).
- Draft/Aktif sebelum tanggal mulai eligible. Setelah 00.00 WIB tanggal mulai,
  Selesai, atau event tidak ada dalam snapshot authoritative, jadwal dibatalkan.
  Arsip akan mengikuti kontrak P3.3 saat tersedia; repo ini belum memiliki aksi arsip.
- Create/edit yang H-7-nya telah lewat menghasilkan catch-up satu kali per owner,
  event dan versi jadwal, selama belum mulai. Perubahan kembali ke tanggal sebelumnya
  tetap mempunyai versi baru dari server. Metadata biasa tidak membuat versi jadwal.
- Riwayat H-7 dicatat saat rekonsiliasi waktu jatuh tempo/delivery teramati. Plugin
  tidak memberikan callback Dart delivery alarm saat proses mati. Riwayat yang baru
  direkonsiliasi tidak dinyatakan sebagai bukti popup sudah dilihat pengguna.
- Alarm yang sebelumnya telah dijadwalkan tidak dipresentasikan ulang saat resume,
  walaupun pengguna sudah menutup popup. Ini menghindari popup ganda. Jika OS/drop
  izin menghilangkan delivery, riwayat tersedia setelah rekonsiliasi tanpa klaim
  bahwa popup pasti tampil. Jika belum pernah dijadwalkan dan izin kemudian diberikan,
  catch-up masih boleh tampil sekali selama relevan.
- Popup event memakai teks umum dan visibility private. Judul event, email, token,
  dan isi proposal tidak dikirim sebagai payload sistem event atau dicetak di log.
  Konten riwayat lengkap hanya ditampilkan pada akun aktif di aplikasi.

| Keadaan | Perilaku yang ditargetkan |
| --- | --- |
| Foreground | Alarm OS + rekonsiliasi lokal per menit; status dari hasil API/refresh |
| Background | Alarm OS yang sudah diserahkan ke Android, sesuai izin/daya |
| Proses terminated biasa | Alarm OS tetap terpisah dari proses Flutter; tap ditahan sampai sesi siap |
| Offline | Jadwal terakhir yang sudah tersedia dapat berjalan; tidak mengetahui edit remote sebelum REST berhasil |
| Resume/reconnect | Rekonsiliasi cache milik sesi, refresh REST, retry refresh yang gagal saat foreground |
| Reboot/update package | Boot receiver plugin memulihkan alarm persisten setelah boot/package replaced |
| Izin ditolak | Tidak mengklaim popup; riwayat/catch-up tersedia saat rekonsiliasi, UI menjelaskan izin |
| Force-stop melalui Settings/ADB | Tidak menjanjikan delivery; buka aplikasi lagi untuk pemulihan dan catch-up |
| Perubahan zona perangkat | Perhitungan tetap Jakarta dan jadwal berupa instant UTC |
| Logout/ganti akun | Invalidate pekerjaan berjalan, batalkan jadwal/popup dan kosongkan state sesi lama |

Android/FCM membatasi force-stop dan delivery background; ini bukan pengingat tepat
waktu tanpa batas. [FCM receive states](https://firebase.google.com/docs/cloud-messaging/flutter/receive-messages),
[izin exact alarm](https://developer.android.com/about/versions/14/changes/schedule-exact-alarms).
Perubahan dari perangkat lain diterapkan setelah REST berikutnya berhasil. Snapshot
REST menyediakan status terbaru; ini bukan audit semua transisi yang terlewat saat offline.

## Identitas, baca, dan penyimpanan (P4.2)

Item riwayat tetap kompatibel dengan map proposal lama dan menambahkan `id`,
`business_key`, `owner_user_id`, `event_id`/`proposal_id`, `occurred_at`, payload
berversi, `isUnread`, dan penanda presentasi. ID bisnis event:

```text
deadline_event:<owner>:<event>:<schedule_version>:<tanggal_mulai>
event_status:<owner>:<event>:<status_version>:<status>
```

Dedup mempertahankan ID/read state yang sudah ada. Tombol baca satu/semua disimpan
ke SQLite atau SharedPreferences fallback. Notifikasi contoh tidak lagi dimuat
sebagai histori akun nyata. Legacy dengan owner yang terbukti dari session_meta
dapat dimigrasikan; item tanpa asal owner tidak dialihkan ke akun yang baru login.
Logout mengikuti P2.3: histori lokal sesi dibersihkan, bukan sinkron lintas perangkat.

Presentasi event mengklaim ID bisnis secara persisten sebelum memanggil OS. Retry
atau crash tidak memulai upaya popup kedua untuk klaim yang hasilnya belum pasti.
Konsekuensinya, crash tepat setelah klaim tetapi sebelum OS post dapat meninggalkan
riwayat tanpa popup; tidak ada transaksi atomik antara SQLite dan NotificationManager.
Penolakan izin yang terverifikasi tidak menghabiskan klaim dan dapat di-catch-up.

SQLite **v3** menambah `notifications_local.metadata_json` secara aditif dari v1/v2;
kolom lama dan status unread tetap dipakai. State jadwal disimpan di `session_meta`
dengan envelope owner, fallback di `spontan_event_notification_state_v1`.
Penulisan riwayat diserialkan; pekerjaan sesi lama tidak boleh menimpa akun baru.

Payload sistem v2 hanya memuat versi, tipe route, owner/entity ID, business key dan
expiry deadline. Route event mewajibkan owner. Route proposal versi lama tetap
diterima setelah verifikasi REST milik akun aktif. Cache fallback tidak dianggap
verifikasi ownership. Tap event memanggil GET event milik JWT sebelum membuka
RouteGenerator; 404/403/timeout/sesi berubah menghasilkan pesan aman.

Tap cold-start dibaca dari `getNotificationAppLaunchDetails` dan FCM initial message,
kemudian diproses setelah `SessionData.prepareForNavigation`. Baca dicatat setelah
riwayat event direkonsiliasi sehingga tap tidak mendahului pembuatan entri.
Background FCM scoped hanya menyimpan hint ID ke SQLite; isinya diverifikasi lewat
REST saat sesi siap. Payload legacy tanpa owner tidak dipakai memilih akun di background.
Pengirim FCM eksternal yang masih memakai notification payload bertanggung jawab
atas teks yang ditampilkan Android otomatis; tidak ada pengirim bisnis baru pada fase ini.

## Jadwal, invalidasi, dan status server (P4.3–P4.4)

`EventNotificationCoordinator` menerima clock dan adapter perangkat untuk uji.
ID alarm stabil per owner/event, dengan pemeriksaan collision terhadap state/pending.
Intent pemulihan disimpan sebelum OS schedule; startup memeriksa pending IDs sehingga
crash setelah schedule tidak menyebabkan alarm kedua. Delete/full snapshot yang
kehilangan ID, status Selesai, dan logout membatalkan alarm yang diketahui.
Pekerjaan dalam proses di-invalidasi ketika logout sebelum queue dibersihkan.

Daftar pending dari plugin adalah cache JSON, bukan pembacaan AlarmManager. Karena
force-stop dapat membatalkan pending intent sementara cache masih ada, jadwal masa
depan didaftarkan ulang sekali saat proses aplikasi dibuka dengan ID yang sama.
Android 15+ juga mengirim boot-completed saat pengguna mengeluarkan aplikasi dari
stopped state. [Perubahan stopped state Android 15](https://developer.android.com/about/versions/15/behavior-changes-all).

Backend menambahkan `schedule_version` (awal 1), `status_version` (awal 0), dan
`status_changed_at` UTC. Versi jadwal hanya naik ketika DATE mulai berubah; versi
status hanya naik pada transisi sah. Field versi dari klien diabaikan. Perubahan
versi dan event berada dalam transaksi yang sama. Retry status sama dan rollback
tidak menghasilkan identitas transisi baru. Aksi lokal baru memicu hook setelah
respons API sukses. Respons event yang sudah ditombstone tidak boleh menghidupkan
ulang jadwal. Status terakhir yang belum pernah diamati perangkat dapat dicatat
sekali saat cold-start/refresh berdasarkan versi server.

Migrasi DB development yang sudah ada: `cd backend; npm run migrate:phase4`.
Instalasi baru memanggil migrasi melalui `init-db`. Tidak mengubah FK/retensi P3.3.

## Verifikasi dan cara menjalankan

- `npm run test:phase4`: HTTP + MySQL terisolasi; versi awal, metadata-only, transisi,
  retry, timestamp UTC, edit tanggal, rollback, dan regresi poster/race/guard Phase 3.
- `flutter test --concurrency=1 test/phase4_notifications_test.dart`: clock Jakarta,
  dedup, restart, permission denied, replace/cancel, logout saat schedule in-flight,
  state baca, dua sumber, status, legacy route dan akun/stale response.
- Probe Android terpisah: `lib/phase4_device_probe.dart`, package
  `com.spontan.spontan.phase4probe`. Build dengan Gradle property `phase4Probe=true`;
  entrypoint menolak berjalan pada applicationId utama. Tidak menghubungi server
  nyata/Firebase dan tidak memakai data akun aplikasi utama. Clock/transport due
  diinjeksi untuk alarm 25/90/180 detik; kode bisnis dan plugin scheduler dipakai ulang.
- Probe membuat fixture SQLite v1 terpisah, menjalankan migrasi produksi ke v3,
  dan memeriksa pelestarian riwayat/read state/metadata melalui plugin sqflite Android.

Hasil verifikasi otomatis pada 9 Desember 2026:

| Pemeriksaan | Hasil |
|---|---|
| Backend `npm run test:phase4` | 42/42 lulus, termasuk 36 regresi Phase 3 |
| Seluruh tes Flutter VM, concurrency 1 | 93/93 lulus, termasuk 19 tes Phase 4; tes kamera browser tidak termasuk target VM |
| Analisis statis source notifikasi, SQLite, payload, probe dan tes Phase 4 | Tidak ada isu |
| APK debug utama, entrypoint `lib/main.dart` | Build berhasil; tidak dipasang ke HP pengguna |

Perangkat nyata: Android API 36, model 2602DPT53G, zona Asia/Jakarta. Probe
memakai package terpisah; aplikasi utama tidak dipasang ulang atau dihapus datanya.
Upgrade SQLite v1 ke v3, metadata bertipe dan pelestarian read state lulus di
sqflite Android. Izin awal ditolak tidak menghasilkan pending alarm; setelah izin
aktif, catch-up muncul sekali dan rekonsiliasi berulang mempertahankan entri yang
sama. Alarm yang diedit memakai ID native yang sama.

Uji proses native membuktikan PID hilang setelah force-stop; startup pada PID
baru memuat tiga entri dengan `unread=0` setelah tombol baca semua. Edit
menghasilkan satu pending ID `1548897402`; delete mengubahnya menjadi kosong.
Edit berikutnya menjadwalkan satu ID lagi, lalu logout menghasilkan pending dan
displayed kosong, history 0, serta owner `demo`. Hasil ini berasal dari plugin
Android/sqflite nyata, bukan adapter tes.

Uji reboot dilakukan dengan alarm fixture 180 detik tersimpan, Wi-Fi dan data
nonaktif, kemudian pengguna membuka kunci tanpa membuka aplikasi. Boot receiver
memulihkan alarm native dengan ID yang sama. Akan tetapi, setelah waktu due,
`dumpsys alarm` menunjukkan `power_pending` menunda alarm hampir tiga hari
(`app standby bucket=40`). Tidak ada notifikasi OS sampai akhir jendela yang
diamati. **Delivery otomatis pascareboot tidak lulus pada setelan OEM perangkat
ini**; hanya pemulihan registrasi alarm yang terbukti. Setelan daya/autostart
pengguna tidak diubah. Membuka aplikasi memulihkan entri riwayat tanpa membuat
popup kedua untuk jadwal yang sudah diserahkan ke OS. Wi-Fi dan data dikembalikan
ke kondisi aktif dan diverifikasi sesudah uji.

Reboot/offline dan tap native dibedakan dari tes adapter/mock. Pengiriman
fisik memakai waktu fixture yang dipercepat, bukan menunggu kalender tujuh hari.
Fixture memakai transport REST palsu; validasi HTTP/JWT/rollback produksi diuji
oleh suite backend dan Flutter, bukan mengakses akun pengguna dari probe.

Uji offline terpisah memakai fixture 25 detik: pending native terbentuk, Wi-Fi/data
diverifikasi 0, tetapi notifikasi belum teramati pada pemeriksaan setelah due.
Sesudah jaringan dipulihkan dan aplikasi dibawa ke depan, plugin melaporkan satu
notifikasi aktif dan satu entri riwayat. Kartu berjudul `Uji Phase 4 SPONTAN`
terlihat di notification shade. Karena observasi aktif baru terjadi setelah
resume, hasil ini **tidak membuktikan delivery offline/background mandiri**.
`am kill` tidak menghentikan proses fixture pada percobaan tersebut; jangan
mencatatnya sebagai bukti terminated. Tap cold-start native belum terbukti;
alur cold-start/payload/ownership tetap lulus di suite Flutter. Fixture dihentikan
setelah uji dan alarm native tidak tersisa. Koneksi Wi-Fi/data kembali aktif.

Penerimaan perangkat untuk delivery background/terminated pascareboot/deep-idle
masih memiliki batasan kebijakan daya OEM HyperOS (`app standby bucket=40` /
`power_pending`) kecuali pengguna menyetel baterai aplikasi ke *Unrestricted*;
jangan melonggarkan kebijakan semua aplikasi hanya untuk meluluskan fixture.

### Pembaruan Verifikasi Perangkat Fisik Android 16 (10 Desember 2026 — `T-E2E-02`)

Verifikasi ulang pada perangkat fisik **2602DPT53G (Android 16, API 36)** memakai
APK kandidat penuh `com.spontan.spontan.phase5qa` (SHA-256 `4446b8ce...`):

1. **Cold-start tap native (`P4.2`) — LULUS:** Transisi status event menghasilkan
   notifikasi sistem Android nyata pada kanal `spontan_high_importance` dengan
   `vis=PRIVATE` dan teks generik (`Pembaruan event SPONTAN` / `Buka aplikasi untuk
   melihat pengingat atau perubahan status event.`) tanpa membocorkan judul event,
   email, atau token. Setelah proses aplikasi dimatikan total (`kill -9` PID `13705`,
   `pidof` terverifikasi kosong sementara notifikasi tetap aktif di shade), tap
   notifikasi di notification shade meluncurkan PID baru (`17532`), memulihkan sesi
   Keystore Akun A, memverifikasi kepemilikan event via REST, dan membuka langsung
   layar `Detail Event` (`Workshop Cold Start QA`).
2. **Registrasi & pembatalan alarm H-7 native (`P4.3`) — LULUS (dengan catatan OEM):**
   Untuk event mulai `2026-12-18`, `dumpsys alarm` mencatat `RTC_WAKEUP`
   `ScheduledNotificationReceiver` tepat pada `origWhen=2026-12-11 09:00:00.000`
   (H-7 09.00 WIB, `inexactAllowWhileIdle` window `+1h`, `bucket=10`,
   `power_pending=--`). Ketika status event diubah ke `Selesai`, alarm H-7 tersebut
   langsung dibatalkan dari `AlarmManager`. Default HyperOS tidak memasukkan paket
   aplikasi ke whitelist baterai, sehingga delivery pascareboot/deep-idle tetap
   mengikuti kebijakan daya perangkat kecuali baterai disetel *Unrestricted*.
3. **Indikator `event_unavailable` (`T-NEW-07c`) — LULUS:** Menghapus event langsung
   menampilkan penanda `Event tidak tersedia` pada kartu riwayat notifikasi terkait.

Kebijakan retensi/arsip P3.3: kandidat Opsi A (`events.archived_at`) telah
diimplementasikan dan teruji lokal (termasuk pembatalan jadwal H-7 saat arsip),
sambil tetap menunggu sign-off resmi Anggun, Dhyva, dan Wanda pada `P5.2`/`P5.3`.
