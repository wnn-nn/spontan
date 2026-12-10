# Judul usulan

feat(modul1): isolasi sesi, kontrak event/poster, dan pengingat Android

# Body usulan — DRAFT, belum diajukan

Perubahan event kini memakai respons server dan identitas event yang sama untuk
memperbarui daftar/detail, matching, cache dan pengingat. Status berubah manual
Draft → Aktif → Selesai; edit tanggal mengganti jadwal H-7 pukul 09.00 Jakarta,
dan perubahan status yang terkonfirmasi dicatat sekali dengan identitas versi.

Sesi mengikat cache dan histori ke owner, membuang respons akun lama, dan
membersihkan jadwal/navigasi saat logout. Riwayat notifikasi mempunyai identitas
bisnis serta status baca persisten dengan migrasi SQLite v3. Poster menggunakan
unggah tervalidasi dan cleanup setelah commit; PDF proposal kini diperiksa
kepemilikannya dan tidak memberikan token kepada host eksternal saat preview.
Mutasi kebutuhan/proposal mengunci parent event lebih dahulu untuk menjaga guard
dan race delete-submit. Endpoint simulasi sponsor memerlukan opt-in non-release.

Lingkup ini menyentuh service bersama M2/M3 (13 file, `+904/-338`). Dhyva perlu
meninjau transaksi, media/PDF, SQLite, notifikasi, serta kandidat Opsi A retensi
`events.archived_at` (`P3.3`); Wanda perlu meninjau kontrak owner/event untuk
bookmark dan tracking. Backend bookmark Wanda belum masuk kandidat (`P5.3`
`BLOCKED`). Migrasi TiDB Cloud (`P6.2`) dan positive release signing (`P6.1`)
tetap menjadi gerbang rilis terpisah.

Validasi audit lokal & perangkat fisik (10 Desember 2026):
- `flutter analyze --no-pub`: bersih (0 issues)
- `flutter test --no-pub --concurrency=1`: **110/110** (termasuk `T-REG-M2`/`T-REG-M3` 36/36 & `T-NEW-01`–`T-NEW-08`)
- Backend MySQL 8.4.3 Laragon: validasi `167/167`, readiness `9/9`, smoke baseline `18/18`, auth/security `16/16`, event/poster/retensi `45/45`, notifikasi/versi `51/51`, integrasi PDF/tracking `36/36`
- Perangkat fisik Android 16 (`2602DPT53G`, API 36, APK QA `com.spontan.spontan.phase5qa`): **`P5.1` LULUS** (8/8 skenario `T-E2E-01` + cold-start tap native `T-E2E-02 #1` + registrasi & pembatalan alarm H-7 `T-E2E-02 #2`; batasan daya deep-idle HyperOS dicatat objektif).
- APK debug utama (`com.spontan.spontan`) dan APK QA (`com.spontan.spontan.phase5qa`) dibangun dan diverifikasi `aapt2` + SHA-256 pada [APK_ARTIFACTS.json](../phase5/APK_ARTIFACTS.json).

**Belum untuk merge otomatis:** review 13 file Modul 2 bersama Dhyva (`P5.2`),
integrasi backend bookmark Wanda (`P5.3`), sign-off formal `P3.3` Opsi A,
positive release signing + restore drill (`P6.1`), dan penerimaan cluster TiDB
Cloud (`P6.2`) tetap terbuka. Lihat [paket review](PAKET_REVIEW_MODUL1.md) dan
[gate TiDB](TIDB_RELEASE_GATE.md).

Deploy/rollback harus memakai backup DB+media yang berpasangan. Pertahankan
migrasi aditif; jangan menghapus kolom/queue atau menghapus data aplikasi pengguna
untuk rollback. Downgrade SQLite v3 dan restore penuh belum menjadi bukti lulus.
