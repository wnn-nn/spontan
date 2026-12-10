# Paket review Modul 1 — Phase 6

**Status: siap review tim pada branch fitur lokal; belum di-push/merge atau dirilis.**
`P5.1` (QA perangkat fisik Android 16) telah **LULUS** dan working tree dirapikan
dalam 4 commit terstruktur (Mode 7A). Gate lintas tim (`P5.2` review Dhyva,
`P5.3` backend bookmark Wanda, sign-off `P3.3`, positive release signing/restore
`P6.1`, dan cluster TiDB `P6.2`) masih terbuka. Dokumen ini tidak menggantikan
persetujuan tim.

## Isi paket

- [Draft judul/body PR](DRAFT_PR_MODUL1.md).
- [Kontrak API, DDL, media dan rollback](KONTRAK_DAN_PEMULIHAN.md).
- [Checklist penerimaan TiDB dan serah terima](TIDB_RELEASE_GATE.md).
- [Bukti schema Laragon QA](LOCAL_SCHEMA_REVIEW.json): metadata saja, tanpa baris akun.
- [Bukti Phase 5](../phase5/QA_ANDROID_INTEGRASI_PHASE5.md) dan
  [35 pemeriksaan HTTP](../phase5/HTTP_INTEGRATION_RESULTS.json).
- [Audit Master Checklist terbaru](../MASTER_TASK_CHECKLIST.md) menggantikan status temuan kode awal di bawah.
- `REVIEW_RECEIPT.json` menunjuk snapshot sumber yang telah disalin dan diperiksa
  hash-nya. Di dalam snapshot terdapat `REVIEW_MANIFEST.json` per berkas.

## Baseline dan batas kandidat

Base SHA `4e22637d9d4d63d15aae042a504b9292c7ff4d77` pada branch lokal
`phase1-modul1-baseline`. Ref lokal `origin/main` menunjuk SHA yang sama ketika
review; remote belum di-fetch ulang. Tidak ada klaim bahwa main remote masih sama.
Working tree memuat perubahan Phase 1–6 yang belum di-commit; base SHA bukan SHA
implementasi akhir. Bandingkan fingerprint snapshot dan commit final setelah
perubahan disetujui/di-commit, lalu ulangi pemeriksaan yang terpengaruh konflik.

Tidak ada branch/commit/push/PR/merge dibuat oleh penyiapan paket ini. Berkas
baru ikut snapshot; `git diff` saja tidak mencakup semua implementasi untracked.
Generated plugin registrant tampil modified pada status, tetapi tidak memiliki
diff konten terhadap HEAD saat review; jangan memasukkan churn akhir baris.

## Peta kepemilikan dan titik konflik

| Area | Isi kandidat | Review yang diperlukan |
|---|---|---|
| Akun/session/profile | Epoch respons, Keystore, antrean logout, owner SQLite, hitungan nyata | Anggun; Dhyva untuk lifecycle cache/session |
| Event/poster | Partial PUT, status manual, tanggal Jakarta, transaksi parent-first, cleanup poster | Anggun; Dhyva untuk guard kebutuhan/proposal |
| API/repository M2 | Lock parent sebelum child, PDF privat dan cleanup, persistensi proposal | Dhyva: kontrak/retensi dan regresi internal M2 |
| Notifikasi bersama | Payload v2, H-7, dedup bisnis, read state, SQLite v3, lifecycle | Anggun + Dhyva; pastikan handler proposal tidak didaftarkan dua kali |
| Sponsor/bookmark/profile | Adapter owner-scoped, catatan, pruning event hilang | Wanda: API `sponsor_tersimpan`, refresh dan tracking |
| Schema/bootstrap/pool | Kolom versi, cleanup queue, factory TLS bersama dan seed opt-in | Dhyva meninjau konfigurasi/DDL dan handshake TiDB |
| Android/Gradle | SDK 36, receiver boot, native secure channel; varian QA terpisah | Review gabungan; penandatanganan rilis belum siap |

Urutan resolusi konflik: pilih satu kontrak owner/session bersama, satu versi DB
lokal dengan migrasi aditif, satu service notifikasi, lalu hook event dan adapter
bookmark. Jangan menggabungkan dua implementasi logout/handler FCM atau mereset
nomor schema ke versi lama. Ulangi suite sesi, proposal, notifikasi dan APK utama
setelah resolusi konflik; hash lama tidak membuktikan hasil merge baru.

## Temuan review dan hasil perbaikan lokal

| ID / prioritas | Temuan dan bukti | Gate / pemilik / kriteria penutupan |
|---|---|---|
| R6-01 / P1 | Diperbaiki: IO auth diserialkan, Android nyata tidak fallback plaintext, marker logout menahan native token yang gagal dihapus. Lima regresi auth baru lulus. | Anggun: kode lokal terverifikasi; smoke Android terbaru tetap diperlukan. |
| R6-02 / P1 | Diperbaiki: `ENABLE_DEV_SEED` default false, seed dilarang di release, log tanpa password, error bootstrap diteruskan/CLI exit nonzero. Bootstrap idempotensi/no-demo diuji. | Dhyva: review kebijakan data lama/akun demo sebelum migrasi; tidak menghapus akun lama otomatis. |
| R6-03 / P1 | Diperbaiki: release tidak memakai debug signing dan menolak key/config kosong sebelum kompilasi. Debug utama/QA tetap dapat dibangun. | Anggun/Dhyva: signing positif memakai key tim dan uji update APK belum dilakukan. |
| R6-04 / P1 | Diperbaiki lokal: `databaseOptions.js` dipakai pool/bootstrap/script, TLS ≥1.2 + chain/hostname verification; auth release memeriksa schema tanpa ALTER. Tujuh pemeriksaan konfigurasi/security lulus. | Dhyva: handshake/CA/hostname/role aktual TiDB dan bootstrap cluster masih menjadi P6.2. |
| R6-05 / P1 | Diperbaiki lokal: uji rollback memakai adapter koneksi tes dan rollback SQL nyata, tanpa trigger atau endpoint fault produksi. HTTP/MySQL/media 35/35 lulus. | Dhyva + Anggun: penerimaan cluster asli tetap belum dijalankan; suite lokal menolak host cloud. |
| R6-06 / P0 gate | P5.1 Android penuh belum dijalankan pada APK QA; instalasi USB ditolak dan menunggu pemasangan manual. Delivery OEM Phase 4 juga belum lulus. | Anggun + perangkat uji. Bukti UI/API/MySQL/media/SQLite dan lifecycle sesuai matriks Phase 5. |
| R6-07 / P1 gate | API bookmark Wanda dan keputusan retensi Rejected/Cancelled belum tersedia/disetujui. FK aktual masih CASCADE. | Wanda + Anggun/Dhyva. Kontrak final dan persetujuan Anggun, Dhyva, Wanda; ulangi histori/media/delete pada baseline gabungan. |

R6-01–R6-05 telah memperoleh perbaikan/pengaman kode dengan bukti lokal; ini tidak
meluluskan acceptance perangkat, signing positif, atau cluster. Prioritas P0 gate berarti
prasyarat belum terpenuhi; bukan klaim ada kegagalan fitur yang sudah direproduksi.

## Reproduksi dari sumber bersih

Jalankan `node tools/preparePhase6Review.js` dari root. Exporter hanya membaca
tracked/nonignored source yang dipilih dan membuat direktori baru di
`.phase6-review/candidate-<timestamp>/`. Ia tidak menyalin `.env`, data DB,
media upload, APK, log, signing key atau dependencies lokal. Berkas regular dan
hash hasil salinan diperiksa; heuristik secret scan tetap perlu review manusia.
Firebase client config baseline bukan service-account private key; Dhyva tetap
perlu memeriksa pembatasan API/rules proyek sebelum publikasi.

Ekstrak ZIP sumber ke direktori baru, siapkan MySQL lokal kosong/test role,
Android SDK/JDK dan Flutter sesuai baseline Phase 1, lalu:

```powershell
cd backend
npm ci --no-audit --no-fund
Copy-Item .env.example .env
# Isi konfigurasi lokal sintetis. Jangan memakai DB/secret produksi.
npm run test:modul1
npm run test:phase2
npm run test:phase4
npm run test:phase5
npm run test:readiness
cd ../mobile
flutter pub get
flutter analyze --no-pub
flutter test --no-pub --concurrency=1
$env:ORG_GRADLE_PROJECT_PHASE4PROBE='false'
$env:ORG_GRADLE_PROJECT_PHASE5QA='false'
flutter build apk --debug --no-pub --target lib/main.dart
```

Suite Phase 2 menggunakan `spontan_db_test` dan mereset seed di sana; jangan
menjalankannya pada DB bernama seperti data pengguna. Suite Phase 4/5 memakai
DB unik sementara. Jalankan terpisah dari smoke manual QA agar reset/port tidak
saling mengganggu. Jangan mengarahkan suite lokal ini ke TiDB sebagai pengganti
P6.2. Metadata Laragon diperbarui dengan `node tools/inspectPhase6Schema.js`;
collector menolak host nonlokal dan hanya membaca schema QA.

APK debug utama dan QA dibangun pada Phase 5 dan hash tersimpan di
`../phase5/APK_ARTIFACTS.json`; itu bukti build lokal, bukan APK rilis bertanda
tangan atau penerimaan perangkat. Reproduksi source copy pada host ini dicatat
di `CLEAN_REPRODUCTION.json`; instalasi dependencies boleh memakai cache host,
sehingga tidak disebut lingkungan toolchain baru yang sepenuhnya independen.

## DoD dan pengajuan PR

- Lulus verifikasi lokal & perangkat fisik (10 Desember 2026): `flutter analyze`
  bersih, Flutter VM **110/110** (`T-REG-M2`/`T-REG-M3` **36/36**), validasi
  **167/167**, readiness **9/9**, smoke baseline **18/18**, keamanan HTTP/MySQL
  **16/16**, event/poster/retensi **45/45**, notifikasi/versi **51/51**, integrasi
  PDF/tracking **36/36**, serta QA perangkat fisik Android 16 **`P5.1` LULUS**
  (8/8 `T-E2E-01` + cold-start tap native + jadwal/pembatalan H-7 `T-E2E-02`).
- Masih terbuka (gate eksternal/tim): review 13 file Modul 2 bersama Dhyva
  (`P5.2`), backend bookmark server Wanda (`P5.3`), sign-off formal kandidat
  Opsi A `P3.3`, pembuktian positive release signing/restore (`P6.1`), dan
  penerimaan cluster TiDB Cloud (`P6.2`).
- Working tree dibersihkan dari churn CRLF 5 file registrant desktop dan disusun
  menjadi 4 commit lokal pada branch `phase1-modul1-baseline` tanpa `git push`
  atau pembukaan PR otomatis. Perubahan cluster/data/media produksi tidak dilakukan.
