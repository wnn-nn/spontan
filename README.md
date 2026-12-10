# PROYEK SPONTAN — SPONSORSHIP PLATFORM MAHASISWA
**Practical Challenge: Workflow Pembuatan Event**

> **Kandidat review Modul 1:** bukti otomatis Phase 5 lulus, tetapi penerimaan
> Android penuh, integrasi bookmark Wanda, keputusan retensi P3.3, dan penerimaan
> TiDB masih terbuka. Lihat [paket review Phase 6](docs/phase6/PAKET_REVIEW_MODUL1.md)
> serta [hasil QA Phase 5](docs/phase5/QA_ANDROID_INTEGRASI_PHASE5.md).
> Status terbaru tiap task dan perbaikannya ada pada [Master Task Checklist](docs/MASTER_TASK_CHECKLIST.md).
> Instruksi bootstrap/demo di bawah hanya untuk development lokal. Jangan gunakan
> `init-db` untuk bootstrap rilis/cloud sebelum gate bootstrap dan TLS ditutup.

---

## 📁 Struktur Direktori Proyek

Proyek ini dipisahkan secara rapi menjadi dua komponen:
```
tbpmobindividu/
├── backend/                # Server RESTful API (Node.js, Express, MySQL/MariaDB)
│   ├── src/
│   │   ├── config/         # Koneksi Pool MySQL
│   │   ├── constants/      # Kategori & Target Audience Baku
│   │   ├── controllers/    # Auth, Reference, Event (Transaksi Atomik)
│   │   ├── middleware/     # Verifikasi JWT Bearer Token
│   │   ├── routes/         # Routing API
│   │   ├── scripts/        # Inisialisasi Database (initDb.js)
│   │   └── server.js       # Express App Entry Point
│   ├── .env                # Konfigurasi Database & Port
│   └── package.json
│
├── mobile/                 # Aplikasi Mobile (Flutter Android / Multiplatform)
│   ├── lib/
│   │   ├── core/           # AppColors, ApiConstants, ApiService, AuthStorage
│   │   ├── models/         # UserModel, EventModel, ReferenceDataModel
│   │   ├── screens/        # LoginScreen, RegisterScreen, EventListScreen, CreateEventScreen
│   │   └── main.dart
│   └── pubspec.yaml
│
└── prd_spontan_v1.1.md     # Blueprint & Spesifikasi Lengkap
```

---

## 🚀 Panduan Menjalankan Aplikasi

### 1. Menjalankan Backend (Node.js + MySQL)

1. Pastikan service **MySQL / MariaDB** (misal via XAMPP atau Laragon) sudah berjalan.
2. Buka terminal dan masuk ke folder `backend`:
   ```bash
   cd backend
   ```
3. Sesuaikan konfigurasi database pada file `.env` jika username/password MySQL Anda berbeda:
   ```env
   PORT=5000
   DB_HOST=localhost
   DB_USER=root
   DB_PASSWORD=
   DB_NAME=spontan_db
   ```
4. Jalankan inisialisasi database lokal (schema/migrasi aditif; tanpa user demo secara default):
   ```bash
   npm run init-db
   ```
   Daftar akun melalui aplikasi. Jika membutuhkan fixture demo lokal, set
   `ENABLE_DEV_SEED=true` pada environment development sebelum `init-db`;
   flag ini selalu diabaikan pada production/release. Akun contoh khusus mode itu:
   * Email: `dhyva@student.unand.ac.id`
   * Password: `password123`
5. Jalankan server backend:
   ```bash
   npm start
   ```
   *(Server akan aktif di `http://localhost:5000`)*

---

### 2. Menjalankan Frontend Flutter

> ⚠️ **Catatan Penting:** Perintah `flutter run` harus dijalankan **di dalam folder `mobile`**, bukan di root direktori utama.

1. Buka terminal baru dan masuk ke direktori `mobile`:
   ```bash
   cd mobile
   ```
2. Jalankan aplikasi ke emulator Android atau perangkat Android fisik:
   ```bash
   flutter run
   ```
   Chrome/platform lain belum menjadi target penerimaan baseline ini.

---

## 🧪 Pengujian Alur Workflow (Input → State → Validation → Feedback → Navigation → Result)

1. **Login:** Masuk menggunakan akun demo `dhyva@student.unand.ac.id` / `password123` (atau daftar akun baru).
2. **EventListScreen:** Menampilkan daftar kegiatan yang tersimpan di backend.
3. **Tekan Tombol "Buat Event":** Membuka `CreateEventScreen`.
4. **Validasi 8 Field:**
   * Judul & Deskripsi: Wajib diisi (tidak boleh spasi saja).
   * Kategori: Wajib memilih 1 dari daftar baku backend.
   * Target Audience: Multi-select dengan FilterChips (minimal 1 pilihan).
   * Tanggal: Tanggal mulai & selesai (tanggal selesai $\ge$ tanggal mulai).
   * Lokasi: Wajib diisi.
   * Estimasi Peserta: Wajib angka integer minimal 10.
5. **Penyimpanan Atomik:** Menekan tombol "Buat Event" mengirimkan data dengan token JWT ke backend. Backend melakukan transaksi database atomik pada tabel `events` dan `event_target_audiences`.
6. **Result & Feedback:**
   * Objek `Event` dikembalikan ke `EventListScreen` melalui `Navigator.pop(context, createdEvent)`.
   * `EventListScreen` menampilkan notifikasi SnackBar hijau sukses.
   * Daftar event secara otomatis memuat ulang data terbaru dari database.
