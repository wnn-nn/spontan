# Bagian E — Master Task Checklist (hasil audit ulang)

Tanggal: 9 Desember 2026. Ini status berdasarkan kode dan bukti, bukan daftar
yang dicentang otomatis karena sebuah fase pernah dibahas.

`[x]` berarti kontrak/implementasi item dan verifikasi lokal yang disebutkan
telah selesai. `[ ]` berarti ada acceptance, keputusan, atau dependensi yang
belum terbukti. Lulus unit/HTTP tidak menggantikan uji Android atau TiDB.
Nomor DoD tidak dianggap lulus jika prasyarat fase masih terbuka.

## Phase 1 — Baseline gabungan dan kontrak uji

- [x] P1.1 — Tetapkan baseline gabungan yang dapat diulang.
- [x] P1.2 — Kunci kontrak produk yang memengaruhi implementasi.
- [x] P1.3 — Stabilkan fixture dan jalur tes validasi Modul 1.
- [x] Validasi Definition of Done Phase 1 untuk baseline dan pengujian lokal.

Bukti: base `4e22637`, lockfile/source snapshot, smoke HTTP+MySQL **18/18**,
validasi multi-clock **167/167**, build APK utama/QA. Fixture mengikuti enam
tabel/kolom versi terbaru; port smoke otomatis bebas, reset menolak host cloud,
identifier SQL berbahaya, path umum, traversal dan junction. Kontrak status
manual dan H-7 mengikuti jawaban pengguna; retensi P3.3 tetap menjadi keputusan
terpisah yang sengaja ditunda, bukan kebijakan yang dianggap sudah disetujui.

## Phase 2 — Akun, keamanan, dan profil

- [x] P2.1 — Tutup akses debug lintas akun dan amankan konfigurasi auth.
- [x] P2.2 — Lengkapi alur registrasi sesuai kontrak identitas.
- [x] P2.3 — Serialkan pemulihan sesi, logout, dan isolasi cache.
- [x] P2.4 — Gunakan identitas aktual dan angka profil/beranda yang sah.
- [ ] Validasi Definition of Done Phase 2 pada Android kandidat terbaru.

Bukti lokal: suite auth HTTP/MySQL **15/15**, seluruh Flutter **103/103**,
termasuk lima kasus baru kegagalan Keystore dan balapan logout/login.
Keystore gagal tidak turun ke plaintext pada Android nyata. Penanda logout
persisten mencegah token lama aktif kembali jika delete native gagal. API login
terlambat tidak memulihkan sesi yang sudah logout. TLS DB memakai satu factory;
seed demo default mati dan tidak berlaku pada release.

Sisa DoD: smoke Android terbaru untuk login A/B, restart, expiry, dan cache
perangkat. APK QA belum terbukti terpasang saat audit otomatis selesai.

## Phase 3 — Kontrak event, poster, dan integritas penghapusan

- [x] P3.1 — Selaraskan kontrak CRUD, tanggal, status dan matching.
- [x] P3.2 — Tambahkan ganti atau lepas poster dengan cleanup yang aman.
- [ ] P3.3 — Putuskan kebijakan hapus dan retensi berdasarkan status.
- [ ] P3.4 — Terapkan guard, transaksi, dan cleanup hapus event secara lengkap.
- [ ] P3.5 — Buktikan rekonsiliasi event dan data turunan pada perangkat.
- [ ] Validasi Definition of Done Phase 3.

Guard/parent-lock, rollback, race delete-submit, status dan versi notifikasi
lulus suite **42/42**; matching/pruning/stale response lulus Flutter. P3.4 sudah
memiliki guard/transaksi; cleanup DELETE/retensi belum dapat dinyatakan lengkap
karena P3.3 ditunda pengguna sampai **Anggun, Dhyva, dan Wanda** menyetujui.
FK CASCADE yang masih ada adalah kondisi schema, bukan persetujuan retensi.
P3.5 sudah diimplementasikan/diperiksa VM; acceptance end-to-end perangkat masih
menjadi bagian smoke Android.

## Phase 4 — Notifikasi Modul 1

- [x] P4.1 — Tetapkan kontrak delivery dan waktu pemicu.
- [ ] P4.2 — Tuntaskan acceptance riwayat, identitas, baca dan deep link native.
- [ ] P4.3 — Tuntaskan acceptance jadwal dan rekonsiliasi pengingat H-7 native.
- [x] P4.4 — Picu notifikasi setelah perubahan status server terkonfirmasi.
- [ ] Validasi Definition of Done Phase 4.

Kontrak disetujui: H-7 09.00 Asia/Jakarta, alarm Android dalam jendela OS,
Draft/Aktif, catch-up sekali sebelum mulai, local scheduler + REST dan histori
per perangkat. P4.4 mempunyai versi transisi server yang idempotent dan hook
sesudah API sukses; bukti HTTP/VM tidak menjadi klaim seluruh popup native lulus.

P4.2/3 sudah diimplementasikan dan tes otomatis lulus. Probe nyata membuktikan
upgrade SQLite/read state dan pembatalan, tetapi cold tap belum terbukti dan
alarm pada OEM ditunda `power_pending`. Delivery offline/background/terminated
mandiri dan reboot belum lulus. Lihat [matriks Phase 4](phase4/KONTRAK_NOTIFIKASI_MODUL1_PHASE4.md).

## Phase 5 — QA Android dan integrasi antarmodul

- [ ] P5.1 — Uji penerimaan Modul 1 dari Android ke API/DB uji.
- [ ] P5.2 — Verifikasi kebutuhan, proposal, media dan notifikasi dengan Dhyva.
- [ ] P5.3 — Verifikasi matching, bookmark dan tracking dengan Wanda.
- [ ] Validasi Definition of Done Phase 5.

Integrasi HTTP/DB/media lokal **35/35** lulus: dua akun, bcrypt, PDF privat,
rollback dan cleanup, Pending guard, Cancelled + alasan/histori. Rollback kini
diinjeksi melalui adapter tes, tanpa trigger atau endpoint fault produksi.
Kontrak bookmark stub menolak owner/event asing. Hal ini belum membuktikan
backend bookmark Wanda atau review gabungan Dhyva/Wanda.

HP terhubung; APK QA terbaru ada di `Download/spontan-phase5-qa.apk` untuk
pemasangan manual karena instalasi/pembukaan installer melalui ADB ditolak.
UI APK QA adalah SPONTAN biasa dengan package/data terpisah. Kamera/gallery,
CRUD, restart, expiry, offline/reconnect dan pemeriksaan SQLite dari alur UI
belum dinyatakan lulus tanpa bukti perangkat tersebut.

## Phase 6 — Kandidat penggabungan dan serah terima rilis

- [ ] P6.1 — Siapkan kandidat PR Modul 1 dan bukti review sampai gate pengajuan.
- [ ] P6.2 — Serahkan kontrak dan uji penerimaan TiDB setelah merge tim.
- [ ] Validasi Definition of Done Phase 6 pada gate yang sesuai.

Draft PR, source snapshot, kontrak API/DDL/media, ownership dan runbook sudah
tersedia. Gate pengajuan P6.1 tetap menunggu P5.1 dan alur persetujuan tim.
Tidak ada PR, push atau merge yang dilakukan.

Temuan lokal R6-01–R6-05 sudah mendapat perbaikan/pengaman:

- Secure-storage failure dan logout memakai marker serta serialisasi.
- Bootstrap default tanpa demo, error ber-exit nonzero, log tanpa password.
- Release menolak konfigurasi signing kosong dan tidak memakai debug key.
- Pool/bootstrap/script berbagi TLS ≥1.2 dengan chain/hostname verification;
  runtime auth release tidak melakukan ALTER. Konfigurasi diuji **7/7** secara
  lokal; handshake/CA/hostname pada cluster asli belum diuji.
- Rollback HTTP tidak membutuhkan trigger MySQL; script uji lokal tetap
  menolak host cloud agar tidak mengubah cluster tanpa gate yang disepakati.

Signing rilis dengan key tim, restore DB+media, merge final, cluster/TLS Dhyva
dan full-flow TiDB masih belum tersedia/terbukti. Build debug dan pengaman
konfigurasi tidak mengubah status ini menjadi siap rilis.

## Bukti dan batas hasil

- [Laporan verifikasi audit](MASTER_VERIFICATION.json) — diperbarui sesudah run.
- [Kontrak dan hasil QA](phase5/QA_ANDROID_INTEGRASI_PHASE5.md).
- [Paket review](phase6/PAKET_REVIEW_MODUL1.md).
- [Gate TiDB](phase6/TIDB_RELEASE_GATE.md).

Kesimpulan yang sah: jalur lokal yang diuji lulus setelah perbaikan. Belum sah
menyatakan semua fase selesai atau tidak mungkin ada bug pada kondisi yang
belum diuji. Item kosong di atas membutuhkan bukti/keputusan, bukan centang baru.
