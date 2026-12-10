# Phase 3 — Kontrak event, poster, konkurensi, dan cache

Status: implementasi bagian yang telah diotorisasi, 9 Desember 2026.
Keputusan pengguna: status manual berurutan disetujui; perubahan kebijakan hapus/retensi
ditunda sampai Anggun, Dhyva, dan Wanda menyetujui. Dokumen ini tidak menyatakan
persetujuan atas nama ketiga anggota tim.

## P3.1 — CRUD, kalender, dan matching

- Event dipilih berdasarkan `id_event` dari server; judul sama tetap menghasilkan ID berbeda.
- POST membuat `draft`. Status awal selain `draft` ditolak 400.
- PUT tetap parsial, mengembalikan event lengkap termasuk audiens dan poster.
- Status diubah pengguna: `draft → aktif → selesai`; status sama idempoten;
  mundur/melompati tahap ditolak 409, nilai di luar enum ditolak 400.
  Tidak ada perubahan status otomatis berdasarkan tanggal. P4 harus memakai kontrak ini.
- Hari produk adalah Asia/Jakarta, terlepas dari zona waktu OS/perangkat.
  Create menerima hari ini dan menolak kemarin; tanggal selesai harus >= mulai.
  Edit event historis tetap sah dan tidak memaksa pemajuan tanggal (DEC-M1-06).
- Setelah PUT berhasil, detail dan EventStore menggunakan objek respons yang sama.
  Matching menghitung P1/P2 dari kategori/audiens baru. Daftar kebutuhan terakhir yang
  berhasil dimuat tetap menjadi sumber P3 ketika refresh kebutuhan gagal sementara.
- Form kebutuhan mengembalikan objek yang dikonfirmasi server; form proposal memakai
  ID draft dari respons server ketika langsung melanjutkan ke submit.
- Edit ditolak 403 bila Accepted; Pending boleh diedit. Sumber proposal hilang
  menghasilkan 503 untuk edit maupun hapus pada schema gabungan (fail closed).

## P3.2 — Poster dan pemulihan storage

PUT `/api/events/:id` menerima JSON lama dan multipart `poster_file`.

| Maksud | Payload |
| --- | --- |
| Pertahankan | Jangan kirim `poster_event` / `poster_file` |
| Ganti URL | JSON `{"poster_event":"https://example.com/new.png"}` |
| Lepas | JSON `{"poster_event":null}` (string kosong juga dinormalisasi ke null) |
| Ganti foto | Multipart `poster_file`, audiens opsional berupa JSON array |

Satu request edit hanya memilih satu sumber poster. JPG/JPEG/PNG, maksimum
5 MiB = 5.242.880 byte; pemeriksaan signature dan picker memakai batas yang sama.
Referensi terkelola `event-posters/<nama>` diterbitkan server; klien mempertahankannya
dengan menghilangkan field dari PUT, bukan menyalin URL media terkelola ke field URL.

Alur storage:

1. Job pemulihan baru disimpan di `event_poster_cleanup` sebelum menulis berkas UUID.
   Job orphan menunggu satu jam agar tidak berlomba dengan transaksi yang belum selesai.
2. Referensi foto baru, metadata event, dan audiens ditulis dalam transaksi yang sama.
   Penghapusan job foto baru (adopsi) juga berada di transaksi tersebut.
3. Job foto lama ditambahkan dalam transaksi yang mengganti/melepas referensinya.
   Worker menjalankan cleanup sesudah commit. Rollback pasti mempercepat job foto baru.
4. Worker memverifikasi referensi dari DB melalui koneksi baru sebelum menghapus.
   Hanya berkas di namespace terkelola yang dapat dihapus; URL eksternal tidak menjadi
   target filesystem. Kegagalan dicatat pada `attempts`/`last_error`, retry lima menit.
5. Jika acknowledgement COMMIT terputus, API mengembalikan 503
   `{"success":false,"code":"COMMIT_UNCERTAIN","refresh_required":true,"message":"…"}`.
   Tidak ada penghapusan file berdasarkan asumsi rollback. Klien harus membaca ulang
   server sebelum mengulang mutasi. Worker tetap memeriksa referensi terkomit.

Visibilitas mengikuti DEC-M1-04: metadata JWT per pemilik, gambar baca-saja melalui
`/api/event-posters/<uuid>.<ext>`, tanpa directory listing dan dengan nosniff.
Ini bukan kontrak media privat dengan signed URL.

## P3.3 — Kebijakan hapus dan retensi (Kandidat Opsi A — Menunggu Sign-Off Dhyva & Wanda)

**Status Persetujuan (10 Desember 2026):** Pemilik Modul 1 (Anggun) memilih **Opsi A — Soft Archive (`events.archived_at`)** sebagai kandidat implementasi untuk menjaga histori proposal `Rejected`/`Cancelled` tanpa mengubah FK `proposals` secara destruktif. **Implementasi teknis & uji lokal telah selesai, namun persetujuan/sign-off akhir Dhyva (Modul 2) dan Wanda (Modul 3) masih menunggu review gabungan `P5.2`/`P5.3`.**

| # | Status proposal pada event (termasuk campuran) | Keputusan Kandidat (Opsi A) | HTTP & Disposition | Dampak DB, Media, & Cache |
| --- | --- | --- | --- | --- |
| 1 | Ada `Pending`, termasuk bersama `Draft`/`Rejected`/`Cancelled` | Tolak hapus (Guard dipertahankan) | `403` | Event, proposal, poster, dan PDF tetap utuh |
| 2 | Ada `Accepted`, termasuk bersama status apa pun | Tolak hapus (Guard dipertahankan) | `403` | Event, proposal, poster, dan PDF tetap utuh |
| 3 | Hanya `Draft` | **Hard delete** | `200`, `disposition: 'deleted'` | Baris `events` & draft terhapus; poster terkelola masuk `event_poster_cleanup` & dihapus; PDF draft yang tidak dirujuk proposal lain dibersihkan pasca-commit |
| 4 | Hanya `Rejected` | **Soft archive** | `200`, `disposition: 'archived'` | `events.archived_at = UTC_TIMESTAMP(3)`; hilang dari daftar event aktif & tolak mutasi baru (`404`); histori `proposals`, `catatan_sponsor`, dan PDF tetap terbaca |
| 5 | Hanya `Cancelled` | **Soft archive** | `200`, `disposition: 'archived'` | `events.archived_at = UTC_TIMESTAMP(3)`; hilang dari daftar event aktif & tolak mutasi baru (`404`); histori `proposals`, `alasan_pembatalan`, dan PDF tetap terbaca |
| 6 | Campuran `Draft`/`Rejected`/`Cancelled` tanpa `Pending`/`Accepted` | **Soft archive** | `200`, `disposition: 'archived'` | `events.archived_at = UTC_TIMESTAMP(3)`; histori `Rejected`/`Cancelled` & PDF terjaga; mutasi/submit draft lama ditolak (`404`) |
| 7 | Tanpa proposal, event `Draft` | **Hard delete** | `200`, `disposition: 'deleted'` | Baris `events`, audiens, kebutuhan terhapus; poster terkelola dibersihkan pasca-commit |
| 8 | Tanpa proposal, event `Aktif`/`Selesai` | **Hard delete** | `200`, `disposition: 'deleted'` | Baris `events`, audiens, kebutuhan terhapus; poster terkelola dibersihkan pasca-commit |
| 9 | Sumber proposal tidak dapat diverifikasi (`ER_NO_SUCH_TABLE`) | Fail closed | `503` | Tidak menghapus maupun mengarsipkan apa pun |

**Migrasi aditif:** `cd backend; npm run migrate:phase3-retention` menambahkan kolom nullable `events.archived_at DATETIME(3) NULL` dan indeks `idx_events_owner_archived (id_pembuat, archived_at)` secara idempoten (terintegrasi pula ke `initDb.js`, tanpa mengubah FK `proposals` dan kompatibel dengan TiDB Cloud). Di Flutter, `EventReconciler.deleted(..., disposition: 'archived')` tetap membatalkan jadwal H-7, mengeluarkan event dari daftar aktif, dan menandai notifikasi `event_unavailable`, tetapi mempertahankan histori `Rejected`/`Cancelled` pada `ProposalRepository`.

**Batas Gate:** `P3.3` belum dinyatakan final sampai Dhyva dan Wanda menandatangani tabel keputusan di atas pada sesi review gabungan `P5.2`/`P5.3`.

## P3.4 — Bagian guard dan transaksi yang sudah diterapkan

Semua mutasi event/proposal/kebutuhan memakai transaksi READ COMMITTED dan urutan:
temukan ID parent tanpa child-lock → `events FOR UPDATE` dengan owner → baca ulang
state child → validasi → mutasi → COMMIT → respons HTTP sukses.
Urutan ini juga dipakai create proposal, submit, cancel, simulasi status,
edit/hapus draft proposal, serta CRUD kebutuhan. Duplicate check sponsor dilakukan
setelah parent lock. Simulasi Accepted/Rejected hanya sah dari Pending.

Tidak ada retry otomatis terhadap mutasi/COMMIT. Deadlock/lock timeout -> 409 dan
arahan muat ulang. COMMIT tak pasti -> 503/`COMMIT_UNCERTAIN`. Lintas owner -> 404.
DELETE sukses tetap kompatibel dan menambahkan
`{"data":{"id_event":123,"disposition":"deleted"}}`.

Cleanup PDF draft yang sebelumnya sudah ada dipanggil setelah commit. Retensi PDF
akibat DELETE event dan antrean pemulihan PDF tetap pekerjaan integrasi Dhyva yang
menunggu keputusan P3.3; antrean poster tidak menghapus PDF.

## P3.5 — Rekonsiliasi perangkat

- EventStore menyimpan snapshot di memori per sesi, menolak respons list yang
  mendahului save/delete/logout, dan mengosongkan snapshot pada logout/401.
- DELETE yang telah dikonfirmasi memperbarui daftar, kebutuhan + marker seed,
  proposal lokal, dan bookmark akun aktif; notifikasi yang memiliki event_id
  ditandai `event_unavailable` alih-alih menghapus riwayat notifikasi.
- Refresh/reconnect mengambil snapshot server. Kebutuhan/bookmark untuk ID yang
  hilang dipangkas. Histori proposal direkonsiliasi melalui endpoint proposal
  sendiri; hilang dari daftar event saja tidak dijadikan alasan menghapus histori.
- Revision dan tombstone sesi mencegah respons kebutuhan/proposal/bookmark lama
  menghidupkan kembali data yang sudah dihapus. Reset akun menghapus scope ini.
- Timeout/5xx mempertahankan snapshot dan menampilkan indikator offline; 401
  diteruskan ke penanganan sesi. Mutasi terautentikasi yang gagal tidak disimpan
  sebagai write offline karena belum ada kontrak write-sync queue.
- Cache event persisten/cold-start offline tetap di luar cakupan sesuai OPEN-02.
  SQLite dan SharedPreferences menggunakan jalur persist repository yang sudah ada.
- SQLite lokal naik ke v2 secara aditif untuk `notifications_local.event_id` dan
  `event_unavailable`, sehingga penandaan tidak aktif tetap ada setelah restart.
  Upgrade mempertahankan baris notifikasi lama. Antrean sesi melepas Future ketika
  idle agar tidak mempertahankan zona eksekusi sesi/tes yang telah selesai.
- Kontrak remote bookmark masih adapter `remoteBookmarkFetcher`; belum ada endpoint
  bookmark di repo ini. Pembatalan jadwal H-7 dan penanganan notifikasi lama tanpa
  event_id tetap P4; tanda unavailable bukan bukti pembatalan OS scheduler.

## Menjalankan dan memeriksa

Untuk DB yang sudah ada jalankan `cd backend; npm run migrate:phase3` sebelum memakai
upload/update foto. Migrasi ini hanya menambahkan tabel antrean poster, tanpa mengubah
FK/status/retensi. Instalasi baru mendapat tabel melalui `npm run init-db`.
Server menjalankan worker saat startup dan setiap menit; operator juga dapat memakai
`npm run cleanup:posters`. Pantau:

```sql
SELECT reference, ready_after, attempts, last_error FROM event_poster_cleanup
ORDER BY ready_after;
```

`npm run test:phase3` memakai HTTP, dua koneksi MySQL, database temporer dengan prefix
`spontan_phase3_test_`, dan folder media temporer. Database aplikasi tidak direset.
Fixture mencakup duplicate ID/title, partial update, kalender lintas zona, transisi,
ukuran/format poster, rollback, storage failure/retry, referensi masih digunakan,
COMMIT acknowledgement hilang, dua submit, dua create sponsor, cancel vs Accepted,
DELETE vs submit, sumber proposal hilang, dan isolasi pemilik.

`flutter test test/phase3_event_contract_test.dart` memeriksa matching P1/P2/P3,
kontrak JSON/multipart poster, state historis, snapshot offline/401/logout,
pruning cache/marker seed, stale response, bookmark, dan kegagalan write server.

T3.5 masih menunggu keputusan tim. T4.4/T5.2/T5.3 penuh tetap gate fase berikutnya.

Hasil verifikasi 9 Desember 2026: **36/36** integrasi HTTP/MySQL Phase 3,
**167/167** validasi Modul 1, **15/15** backend Phase 2, dan **74/74** Flutter VM
lulus (`--concurrency=1`, seluruh file test VM). Tes kamera browser tersendiri tidak
dijalankan dalam verifikasi ini. SQL create dan migrasi v1→v2 dari sumber Dart juga
diverifikasi pada SQLite in-memory, termasuk pelestarian notifikasi lama; ini bukan
pengujian plugin sqflite pada perangkat Android/iOS. Migrasi antrean poster sudah
dijalankan pada DB development lokal.
