# Serah terima dan gate penerimaan TiDB — belum dijalankan

Dhyva memimpin provisioning/bootstrap/TLS setelah perubahan Anggun dan Wanda
disetujui dan tergabung pada satu baseline final. Tidak ada cluster, credential,
schema cloud, migrasi data atau perubahan media cloud yang dibuat oleh paket ini.

## Dependensi sebelum mulai

| Gate | Pemilik | Bukti yang diperlukan | Status |
|---|---|---|---|
| P5.1 Android + P5.2 gabungan | Anggun + Dhyva | CRUD/izin/kamera/gallery/restart/expiry/offline, SQL/media/SQLite, lifecycle proposal | Terbuka |
| P5.3 bookmark/tracking gabungan | Wanda | API/schema `sponsor_tersimpan`, owner/event/notes, refresh Profile dan cancelled history | Backend bookmark belum diberikan |
| Retensi P3.3 | Anggun + Dhyva + Wanda | Keputusan Rejected/Cancelled dan referensi media/cache | Ditunda sesuai instruksi pengguna |
| Review R6-01–R6-05 | Pemilik pada paket review | Perbaikan kode lokal sudah diuji; pembuktian perangkat/signing positif/TLS cluster | Tetap terbuka untuk acceptance target |
| Merge baseline | Tim | SHA final + hasil resolusi konflik + build/tests terbaru | Belum ada merge/PR baru |
| Cluster target | Dhyva | Tier/region/version, database uji terkontrol, batas akses dan metode secret provisioning | Belum disediakan |

## TLS dan konfigurasi koneksi

Audit ulang menambahkan factory `databaseOptions.js` untuk pool, bootstrap dan
script. Host DB nonlokal ditolak tanpa `DB_SSL_ENABLED=true`. Opsi memakai
`minVersion:TLSv1.2`, `rejectUnauthorized:true`, `verifyIdentity:true`, serta CA
opsional dari `DB_SSL_CA_FILE` atau trust Node. Override insecure ditolak.
Pengujian konfigurasi lokal lulus; Dhyva tetap perlu meninjau parameter endpoint,
role dan handshake aktual pada cluster yang disepakati. Jangan menganggap
pengaturan environment saja sebagai bukti TLS cluster sudah lulus.

Kontrak yang diminta: TLS ≥1.2, CA trust yang sesuai cluster, verifikasi chain
**dan hostname**. Untuk mysql2 yang terkunci pada kandidat, dukungan
`ssl.rejectUnauthorized` dan `ssl.verifyIdentity` terlihat pada source/type
driver lokal; set keduanya true dan uji negatif. Jangan memakai
`rejectUnauthorized:false`, `verifyIdentity:false` atau mengganti host menjadi
IP untuk melewati verifikasi. Pisahkan parameter rahasia dari log/error/diff.

Panduan [TiDB node-mysql2](https://docs.pingcap.com/tidb/stable/dev-guide-sample-application-nodejs-mysql2/)
menjelaskan koneksi TLS dan pemilihan CA menurut jenis layanan. Identitas endpoint
dan trust store harus mengikuti cluster yang dipilih; contoh environment pada
dokumentasi vendor bukan konfigurasi yang sudah diimplementasikan aplikasi ini.

| Uji TLS | Expected / bukti |
|---|---|
| Koneksi positif aplikasi dan bootstrap | TLS aktif pada sesi; versi/cipher dicatat tanpa host privat/credential |
| CA tidak dipercaya | Handshake gagal sebelum query/penulisan |
| Hostname tidak cocok | Verifikasi identitas gagal; bukan sekadar chain certificate valid |
| TLS disabled ke target cloud | Startup/preflight menolak; tidak mencoba ulang tanpa TLS |
| Secret hilang/role salah | Gagal dengan pesan tersanitasi dan exit nonzero, tanpa seed/DDL parsial yang dianggap sukses |
| HTTPS API dan ingress | Forwarded host/proto hanya dipercaya dari proxy yang ditentukan; host publik tidak dapat melewati TLS dengan spoof header |

## DDL, transaksi, DATE dan kolasi

Dokumen [foreign keys TiDB](https://docs.pingcap.com/tidbcloud/foreign-key/)
menjelaskan dukungan FK dan syarat tipe/index/kolasi. Dukungan fitur tidak
menggantikan pembuktian pada versi/tier target. Pilihan cascade/restrict harus
mengikuti keputusan retensi tim, bukan menyalin schema lokal secara otomatis.

| Kelompok uji | Expected / artefak |
|---|---|
| Schema/PK/FK/indeks aktual | Bandingkan metadata `SHOW CREATE TABLE`/information_schema dengan kontrak final; cek unique email/NIM dan audience composite; tanpa orphan |
| Seed dan privilege | Bootstrap sekali dengan role migrasi; tidak membuat akun demo pada rilis; runtime role tanpa CREATE/ALTER/DROP |
| Rerun migrasi | Idempotensi terverifikasi pada schema baru dan data lama; drift tipe/index terdeteksi, bukan diabaikan |
| Transaksi dan lock | Mode/isolation sesi diketahui; parent-first pada event/child, dua submit dan delete-submit bersamaan tidak menghilangkan proposal aktif |
| Rollback/uncertain commit | Tidak ada sukses sebelum commit, tidak ada retry buta; DB/media tetap konsisten dan refresh memulihkan snapshot |
| DATE / DATETIME | DATE tidak bergeser karena TZ perangkat/DB; tengah malam/leap/year boundary Jakarta; timestamp perubahan status UTC dan versi sekali |
| Kolasi dan teks | Email/NIM unik sesuai kontrak, duplikat case/accent dan Unicode diuji; enum/data legacy tidak berubah diam-diam |
| ID dan API | ID tidak diasumsikan berurutan; semua modul menggunakan ID hasil server dan tetap dalam batas representasi numerik aplikasi |

[READ COMMITTED TiDB](https://docs.pingcap.com/tidb/stable/transaction-isolation-levels/)
berlaku dalam mode pessimistic; pada optimistic mode pengaturannya tidak memberi
semantik RC yang sama. Verifikasi mode sesi dan perilaku guard, bukan hanya
keberhasilan perintah SET. [Locking pessimistic](https://docs.pingcap.com/tidb/stable/pessimistic-transaction/)
juga memiliki perbedaan terhadap MySQL, termasuk range/gap locking dan konflik
DDL. Jangan mengubah setting retry cluster agar tes terlihat lulus.

Versi awal suite Phase 5 menggunakan `CREATE TRIGGER` untuk injeksi gagal.
[TiDB tidak mendukung trigger](https://docs.pingcap.com/tidb/stable/mysql-compatibility/).
Audit ulang sudah mengganti trigger dengan adapter koneksi tes sebelum write,
dengan rollback SQL/media nyata. Tidak ada endpoint fault produksi. Suite lokal
masih menolak host cloud; penerimaan staging harus memakai DB uji, baseline dan
guard yang disepakati. Portabilitas mekanisme bukan bukti semua kasus sudah
lulus pada TiDB.

## Full-flow tim setelah cutover uji

Gunakan akun sintetis A/B dan DB uji yang disepakati, lalu rekam SHA, API/Android
version, network state, hasil HTTP dan ID entitas tanpa token/data pribadi:

1. Register/login/hash → event create/detail/edit/status dan matching pada ID sama.
2. Kebutuhan → bookmark/note → refresh Profile pada backend Wanda.
3. Draft + PDF → Pending → guard edit/delete, cancel dengan alasan dan histori.
4. Poster/PDF host baru: byte/hash cocok, URL lama/relatif tertangani, owner A bisa
   membaca PDF dan B/anonymous ditolak; cache/proxy tidak membocorkan dokumen.
5. Notifikasi H-7/status/proposal: dedup dua sumber, read state, cold tap,
   logout/ganti akun, offline/reconnect, background/terminated dan reboot sesuai
   matriks OS. Jika modul lain menambah push, uji owner token/TTL/revoke dan
   delivery tertunda bersama pemilik sender; lokal+REST bukan bukti push itu.
6. Hapus/arsip/retensi sesuai keputusan final; audit row/PDF/poster/cache orphan
   pada skenario yang seharusnya dibersihkan, serta histori yang harus dipertahankan.
7. Uji restore DB+media dan update/downgrade yang disetujui sebelum sign-off.

## Form hasil target — isi setelah pengujian, bukan sebelum

| Field | Nilai |
|---|---|
| Merge SHA / fingerprint / APK signature | Belum tersedia |
| Cluster tier/version dan database uji (identifier tersanitasi) | Belum tersedia |
| TLS positif + negatif identity/CA | Belum dijalankan |
| PK/FK/cascade/kolasi/DATE/locking | Belum dijalankan |
| Full-flow Android/media/cache/push/histori | Belum dijalankan |
| Backup/restore/cutover/rollback | Belum dijalankan |
| Temuan P0/P1 / owner / hasil ulang | Belum tersedia |
| Persetujuan Anggun, Dhyva, Wanda | Belum diberikan |

Tidak ada hasil Laragon, mock, build APK atau metadata lokal yang mengisi kolom
"lulus TiDB". Gate ini mengukur kesiapan rilis tim setelah baseline gabungan.
