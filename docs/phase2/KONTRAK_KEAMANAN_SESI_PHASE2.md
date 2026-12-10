# Kontrak Keamanan, Identitas, dan Siklus Hidup Sesi (Phase 2)

Dokumen ini merangkum kebijakan keamanan autentikasi, penyimpanan token Android, isolasi sesi antar akun, serta batas kontrak logout pada **Phase 2 (Task P2.1 – P2.4)**.

---

## 1. Penutupan Route Debug & Pemisahan Konfigurasi Runtime (P2.1)

1. **Penutupan `/api/debug/db` pada Runtime Biasa:**
   - Endpoint `GET /api/debug/db` **dimatikan secara default (`404 Not Found`)** pada seluruh runtime normal maupun `production`/`release`.
   - Diagnostik development hanya dapat diaktifkan di lingkungan lokal apabila **kedua** syarat terpenuhi: `NODE_ENV=development` **dan** `ENABLE_DEV_DIAGNOSTICS=true`. Bahkan dalam mode tersebut, endpoint wajib melewati `authMiddleware` (Bearer JWT valid) dan **hanya** mengembalikan jumlah agregat tabel beserta jumlah event milik pemanggil (`callerOwnedEvents`), tanpa pernah membocorkan baris `users`, email akun lain, atau event milik akun lain.
2. **Pemisahan Konfigurasi Development vs Release (`runtimeConfig.js`):**
   - Pada `NODE_ENV=production` / `release` (atau `APP_ENV=release`), startup server **wajib** memiliki `JWT_SECRET` eksternal minimal 32 karakter (menolak secret default development `spontan_super_secret_jwt_key_unand_2026`), `DB_NAME`, dan `DB_USER` eksplisit, serta menolak `ENABLE_DEV_DIAGNOSTICS=true`. Jika tidak terpenuhi, proses berhenti dengan pesan aman tanpa mencetak nilai rahasia.
   - Logging HTTP hanya mencatat metode dan `req.path` (tanpa query string, header `Authorization`, atau body). Logger error (`logSafeServerError`) hanya mencatat kode error tanpa memaparkan JWT, email pengguna, atau query SQL mentah.
3. **Pembatasan Percobaan Login & Kebijakan HTTPS Nonlokal:**
   - `POST /api/auth/login` dilindungi `loginRateLimiter` (default maks 8 kegagalan `401` per pasangan `IP + email` dan batas burst per IP dalam jendela 15 menit -> `429 Too Many Requests` + header `Retry-After`; login berhasil mereset penghitung kegagalan pasangan tersebut).
   - Baik backend (`enforceHttpsForNonLocalMiddleware`) maupun klien Flutter (`ApiConstants.validateBaseUrl`) mewajibkan `https://` untuk setiap host nonlokal (di luar loopback `localhost`/`127.0.0.1`/`::1`, emulator `10.0.2.2`, dan LAN privat RFC1918 saat development).

---

## 2. Kontrak Identitas Registrasi & Kompatibilitas Akun Legacy (P2.2)

- **Validasi Seragam Form & API:**
  - `nama`: wajib, setelah `trim()` `3..100` karakter.
  - `email`: wajib, setelah `trim().toLowerCase()` format email valid `<= 100` karakter, unik case-insensitive (`409 Conflict`).
  - `password`: wajib, `6..128` karakter; di form wajib sama dengan `confirmPassword` (dan diverifikasi server bila dikirim).
  - `nim` & `program_studi`: wajib pada form UI registrasi mahasiswa (`nim` tepat 10 digit numerik unik; `program_studi` `3..100` karakter setelah `trim()`), disimpan pada kolom nullable di tabel `users`.
  - `foto_profil`: opsional (`null` secara default, memakai avatar inisial bawaan tanpa data palsu).
- **Kompatibilitas Akun Lama:** Akun seed/legacy yang sudah ada di database tetap memiliki `nim = null` dan `program_studi = null` (ditampilkan jujur sebagai *Belum dilengkapi* pada Profil, bukan nilai rekayasa) dan tetap dapat login serta mengakses `/api/auth/me`.
- **Keamanan Payload:** Hash `bcrypt` hanya disimpan di kolom `password_hash` MySQL; respons publik `register`, `login`, dan `me` hanya memuat `{ id_user, nama, email, nim, program_studi, foto_profil }`.

---

## 3. Penyimpanan Token Android, Serialisasi Sesi, & Kontrak Logout (P2.3)

1. **Proteksi Penyimpanan Token di Android:**
   - `MainActivity.kt` menyediakan channel native `com.spontan.spontan/secure_auth_storage` yang mengenkripsi JWT menggunakan kunci AES-256-GCM di dalam **Android Keystore** (`spontan_jwt_master_key_v1`) dan menyimpannya pada `MODE_PRIVATE` preferences dengan `android:allowBackup="false"` & `android:fullBackupContent="false"` di `AndroidManifest.xml`.
    - Token plaintext lama di `SharedPreferences` dimigrasikan secara otomatis lalu dihapus. Fallback MissingPlugin hanya diperbolehkan pada runtime non-Android non-release untuk tes/mock. Kegagalan Keystore pada Android nyata tidak menyimpan atau membaca token lewat plaintext.
    - Audit ulang menambahkan serialisasi IO auth dan marker `spontan_auth_token_disabled`. Logout mempersistensikan marker sebelum mencoba delete native; token lama tetap tidak dapat dibaca bila delete native gagal. Login baru yang berhasil baru boleh membuka marker. Kegagalan baca/tulis secure storage dan login terlambat diuji di `master_auth_security_test.dart`.
2. **Serialisasi Sesi & Penolakan Respons Sesi Lama:**
   - `SessionData.prepareForNavigation()` dan `SessionData.signOut()` berjalan pada satu antrean serial (`_serialQueue`).
   - `MainNavigationScreen`, `SessionStartScreen`, `LoginScreen`, dan `RegisterScreen` menunggu `prepareForNavigation()` selesai memverifikasi pemilik (`ownerUserId`) sebelum merender tab atau memproses navigasi notifikasi (`processPendingNavigation`).
   - `AuthStorage.sessionEpoch` bertambah setiap terjadi pergantian token atau logout. Seluruh metode request terautentikasi di `ApiService` memeriksa pasangan `(epoch, token)` seusai `await http` dan membuang respons milik sesi lama (`ApiFailure(isStaleSession: true)`) sehingga data atau `401` terlambat dari Akun A tidak pernah masuk atau mengeluarkan sesi Akun B.
3. **Pemisahan `401/404` dari `Timeout/5xx`:**
   - Saat startup (`SessionStartScreen`), hanya `401` (token kedaluwarsa/tidak sah) atau `404` pada `/api/auth/me` (akun sudah tidak ada) yang menghapus sesi dan meminta login ulang satu kali. Gangguan jaringan, timeout, atau `5xx` mempertahankan token tersimpan dan menyediakan tombol **Coba lagi** serta **Keluar dari akun**.
4. **Batas Kontrak Logout Saat Ini (Device-Side Termination):**
   - Logout (`SessionData.signOut()`) **mengakhiri akses sesi di perangkat**: invalidasi memori segera, persist marker logout sebelum mencoba penghapusan token native, bersihkan profil/cache lintas modul dan bookmark, batalkan popup/jadwal/navigasi serta jalankan callback sign-out. Jika delete native gagal, blob terenkripsi mungkin masih ada, tetapi marker mencegah pemulihan token sampai login baru berhasil.
   - Karena backend saat ini menggunakan JWT stateless (`HS256`), token yang sudah dihapus dari perangkat secara kriptografis masih belum memiliki daftar pencabutan (*denylist* / `token_version`) di server sebelum waktu `exp` berakhir. Apabila tim mewajibkan pencabutan token sisi server untuk JWT yang masih aktif, mekanisme `token_version` pada tabel `users` harus ditetapkan melalui keputusan kontrak lintas modul terlebih dahulu.
