# Kontrak kandidat dan prosedur pemulihan

Dokumen ini mencatat implementasi working tree. Perubahan setelah review tim
harus memperbarui kontrak dan bukti terkait sebelum penggabungan.

## API dan isolasi akun

| Permukaan | Kontrak kandidat |
|---|---|
| `/api/auth/register`, `/login`, `/me` | bcrypt di DB, JWT HS256, payload publik tanpa hash; NIM/prodi boleh null untuk akun legacy; data owner diperiksa melalui JWT |
| `/api/events` dan `/:id` | ID numerik positif; list/detail milik akun; create Draft; partial PUT menjaga field yang tidak dikirim; dua judul sama tetap dua ID |
| Poster create/edit | `poster_file` PNG/JPG ≤5 MiB atau URL sesuai kontrak; field dihilangkan = pertahankan; JSON `poster_event:null` = lepas; file+URL bersamaan ditolak |
| Status event | Manual Draft → Aktif → Selesai; retry nilai sama tidak menambah versi; tanggal tidak mengubah status otomatis |
| Guard proposal | Accepted memblokir edit event; Pending/Accepted memblokir DELETE dengan 403; sumber proposal hilang menghasilkan fail-closed 503 |
| `/api/kebutuhan` | Event milik JWT; perubahan child mengunci parent dahulu; respons gagal tidak memperbarui cache seolah berhasil |
| `/api/proposals` | Draft + PDF → Pending; edit/hapus draft sesuai lifecycle M2; cancel Pending memerlukan alasan 5–500 karakter dan menyimpan histori |
| `/api/proposal-documents/:filename` | JWT + referensi proposal milik pemanggil; anonymous 401, owner lain/hilang 404, response privat no-store |
| `/simulate-status` | Default 404; hanya opt-in `ENABLE_TEST_TOOLS=true` non-release; bukan endpoint respons sponsor produksi |
| Bookmark | Hanya adapter/stub `SponsorRepository.remoteBookmarkFetcher`; API/schema `sponsor_tersimpan` belum disediakan kandidat ini |

401 mengakhiri sesi setelah verifikasi token aktif; respons sesi lama dibuang
berdasarkan epoch/token. 404/403/timeout pada tap tidak dipakai membuktikan
kepemilikan lewat cache. Logout masih device-side; JWT stateless belum dicabut
di server sebelum expiry. Mekanisme revocation memerlukan kontrak tim terpisah.

## DDL dan migrasi data lama

Metadata aktual dari DB QA lokal ada di `LOCAL_SCHEMA_REVIEW.json`. Baseline
review memiliki 6 tabel dan 5 FK, charset/collation `utf8mb4_unicode_ci`.

| Perubahan | Upgrade / dampak |
|---|---|
| `users.nim`, `program_studi`, `foto_profil` | Nullable untuk akun legacy; NIM unique. Bootstrap memigrasikan kolom; auth development/test dapat menambah kolom legacy. Auth release hanya memeriksa metadata dan gagal jika migrasi belum dilakukan, tanpa ALTER |
| `event_poster_cleanup` | Tabel aditif berisi reference, ready_after, attempts, last_error dan indeks jadwal worker; bukan tabel histori pengguna |
| `events.schedule_version` | `INT UNSIGNED NOT NULL DEFAULT 1`; naik saat DATE mulai berubah |
| `events.status_version` | `INT UNSIGNED NOT NULL DEFAULT 0`; naik saat transisi status sah dan commit |
| `events.status_changed_at` | `DATETIME(3) NULL`; respons UTC ISO `Z`, ditulis bersama transisi dalam transaksi |
| SQLite v3 | Upgrade v1→v2 menambah event reference/unavailable; v2→v3 menambah `metadata_json`. Kolom unread lama dipertahankan |

`migrate:phase3` membuat tabel jika belum ada; `migrate:phase4` memeriksa nama
kolom sebelum ALTER. Ini idempotensi struktural terbatas, bukan bukti bahwa
tipe/index/FK schema yang menyimpang otomatis diperbaiki. DDL bukan satu transaksi
atomik lintas semua langkah. Backup dan bandingkan metadata sebelum/sesudah.
Role migrasi dan role aplikasi harus dipisah oleh Dhyva pada lingkungan target.

FK saat ini CASCADE pada user→event, event→audience, event→kebutuhan,
event→proposal dan user→proposal. **Ini kondisi aktual, bukan keputusan retensi
P3.3 yang sudah disetujui.** Rejected/Cancelled serta cleanup media DELETE event
masih menunggu persetujuan Anggun, Dhyva dan Wanda. Tidak ada archive API baru.

Transaksi event dan child memakai satu koneksi, READ COMMITTED, lock parent
sebelum child dan respons sukses sesudah commit. Deadlock/lock timeout yang
dikenali menjadi 409. COMMIT tak pasti menjadi 503 `COMMIT_UNCERTAIN` dan
`refresh_required:true`; klien wajib membaca server sebelum mencoba ulang.
Jangan mengulang mutasi otomatis ketika hasil commit tidak diketahui.

## Media dan perpindahan host

DB menyimpan referensi, bukan byte poster/PDF. Simpan snapshot DB dan media pada
titik konsisten: hentikan penulisan, drain pekerjaan yang sudah disetujui, ambil
backup DB dan manifest `{reference,sha256,size}` berkas. Manifest/data penuh
berada di penyimpanan terbatas tim, bukan repo atau log publik.

- Poster terkelola disajikan melalui `/api/event-posters/`; URL eksternal tidak
  menjadi target cleanup. Worker memeriksa referensi sebelum menghapus poster,
  termasuk ketika COMMIT tidak pasti.
- PDF tetap di balik route owner-scoped. Preview mengirim JWT hanya ke origin
  API aktif dan menolak redirect pada request berkredensial. Memindahkan PDF ke
  CDN/domain lain tidak otomatis membuat download privat bekerja: tim harus
  memilih proxy terautentikasi atau kontrak URL bertanda tangan yang diuji.
- Pastikan referensi relatif/URL absolut lama, public origin/proxy headers,
  HTTPS, MIME/no-sniff, owner access, 404, hash byte dan referensi PDF histori
  diperiksa setelah perubahan host. DNS/base URL DB tidak memindahkan berkas.
- Bersihkan hanya file yang terbukti tidak dirujuk dan sudah melewati kebijakan
  retensi. Jangan menjalankan cleanup massal atau memperbaiki URL dengan replace
  SQL menyeluruh tanpa manifest/dry-run dan persetujuan pemilik data.

Cleanup PDF saat ini sinkron setelah commit dan best-effort; belum mempunyai
antrean durable seperti poster. Gangguan IO/DB saat cleanup atau crash pada
alokasi PDF perlu verifikasi pemulihan bersama Dhyva sebelum rilis cloud.

## Cache, fallback dan notifikasi

Owner sesi mengikat kebutuhan/proposal/histori dan state pengingat. Logout/ganti
akun membersihkan cache sesi, popup dan jadwal. Respons REST terlambat tidak
menghidupkan event yang sudah ditombstone. Snapshot event daftar offline berada
di memori sesi; ini bukan dukungan CRUD offline atau persistent write queue.
Cold-start yang belum dapat memverifikasi sesi menawarkan retry, bukan membuka
data akun lain dari cache.

SQLite gagal dibuka memakai fallback SharedPreferences sesuai implementasi;
riwayat tanpa owner yang dapat dibuktikan tidak diberikan ke akun baru.
Fallback token Android ketika Keystore gagal sudah ditutup pada audit ulang:
IO auth serial, tidak ada fallback plaintext pada runtime Android nyata, marker
logout memblokir token native lama, dan respons login terlambat tidak membuka
sesi kembali. Uji fault perangkat nyata tetap bagian penerimaan Android.

H-7 memakai DATE Jakarta pukul 09.00, Draft/Aktif dan catch-up sekali sebelum
event mulai. ID bisnis memuat owner/event/versi. Histori per perangkat; perubahan
remote baru diketahui pada REST berikutnya. Jadwal Android inexact, boot receiver
dan pemulihan saat resume tunduk pada OS. Hasil OEM/probe Phase 4 tidak boleh
diubah menjadi klaim semua delivery native sudah lulus. Tidak ada pengirim push
bisnis lintas perangkat baru dalam kontrak Modul 1 ini.

## Runbook pemulihan — belum diuji sebagai restore rilis

1. Catat fingerprint sumber, schema/SQLite version, APK signature, backup DB dan
   manifest media berpasangan sebelum cutover. Backup terenkripsi melalui kanal
   rahasia tim; jangan menaruh dump, JWT, key atau password di repo.
2. Saat error schema/kompatibilitas, tahan penulisan dan hentikan cleanup worker
   agar referensi yang akan dipulihkan tidak kehilangan byte media. Jangan
   mengulangi COMMIT tak pasti sebelum rekonsiliasi server.
3. Untuk rollback kode yang masih kompatibel dengan schema aditif, kembalikan
   kandidat yang disetujui dan pertahankan kolom baru/cleanup queue. Verifikasi
   login, owner, DATE, poster/PDF dan dedup sebelum membuka penulisan.
4. Bila perlu restore data, Dhyva memulihkan DB **dan** media dari snapshot yang
   sama ke target terkontrol, memeriksa hash/referensi/orphan, lalu melakukan
   switch terencana. Jangan menimpa cluster berjalan dengan backup lama ketika
   masih ada penulisan; tentukan penanganan perubahan setelah snapshot bersama tim.
5. SQLite v3 tidak boleh dianggap aman untuk downgrade APK lama. Uji pembaca
   kompatibel atau prosedur pemulihan cache yang disetujui; jangan `pm clear`
   aplikasi utama pengguna untuk meluluskan rollback. Uji upgrade/update APK
   dengan signature rilis yang sama.
6. Ulangi full-flow Android dan audit agregat/histori. Buka traffic sesudah pemilik
   modul menyetujui; simpan hasil restore/smoke tanpa data sensitif.
