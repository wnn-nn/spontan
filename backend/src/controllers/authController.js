const pool = require('../config/database');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const {
  getJwtSecret,
  getJwtExpiresIn,
  logSafeServerError,
  isReleaseRuntime,
} = require('../config/runtimeConfig');

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
const NIM_REGEX = /^\d{10}$/;

let userColumnsEnsuredPromise = null;

/**
 * Memastikan kolom identitas opsional/akademik (`nim`, `program_studi`, `foto_profil`)
 * tersedia secara non-destruktif agar akun baru menyimpan metadata lengkap dan akun lama
 * tetap terbaca dengan nilai `null` (tanpa data palsu).
 */
async function ensureUserIdentityColumns(db = pool) {
  if (userColumnsEnsuredPromise) return userColumnsEnsuredPromise;
  userColumnsEnsuredPromise = (async () => {
    const [cols] = await db.query(
      `SELECT COLUMN_NAME
       FROM INFORMATION_SCHEMA.COLUMNS
       WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'users'`
    );
    const existing = new Set(cols.map((c) => c.COLUMN_NAME));
    if (isReleaseRuntime() && ['nim', 'program_studi', 'foto_profil'].some((name) => !existing.has(name))) {
      const error = new Error('Schema identitas belum dimigrasikan. Jalankan bootstrap terkontrol.');
      error.code = 'SCHEMA_MIGRATION_REQUIRED';
      throw error;
    }
    if (!existing.has('nim')) {
      await db.query('ALTER TABLE users ADD COLUMN nim VARCHAR(20) NULL UNIQUE AFTER email');
    }
    if (!existing.has('program_studi')) {
      await db.query('ALTER TABLE users ADD COLUMN program_studi VARCHAR(100) NULL AFTER nim');
    }
    if (!existing.has('foto_profil')) {
      await db.query('ALTER TABLE users ADD COLUMN foto_profil VARCHAR(255) NULL AFTER program_studi');
    }
  })().catch((err) => {
    userColumnsEnsuredPromise = null;
    throw err;
  });
  return userColumnsEnsuredPromise;
}

function normalizeOptionalString(val) {
  if (val === undefined || val === null) return null;
  if (typeof val !== 'string') return Symbol.for('invalid_type');
  const trimmed = val.trim();
  return trimmed.length === 0 ? null : trimmed;
}

/**
 * Membentuk payload publik pengguna tanpa `password_hash` atau field internal.
 */
function toPublicUser(row) {
  return {
    id_user: Number(row.id_user),
    nama: row.nama,
    email: row.email,
    nim: row.nim ?? null,
    program_studi: row.program_studi ?? null,
    foto_profil: row.foto_profil ?? null,
  };
}

/**
 * Validasi murni input registrasi (selaras dengan Form Flutter & PRD v1.1 §3.1.A).
 */
function validateRegistrationInput(body = {}) {
  const { nama, email, password } = body;
  const rawConfirm =
    body.confirm_password !== undefined ? body.confirm_password : body.confirmPassword;
  const rawNim = body.nim;
  const rawProdi =
    body.program_studi !== undefined ? body.program_studi : body.programStudi;

  if (typeof nama !== 'string' || nama.trim().length < 3 || nama.trim().length > 100) {
    return {
      valid: false,
      message: 'Nama lengkap wajib diisi (minimal 3 hingga maksimal 100 karakter).',
    };
  }

  if (
    typeof email !== 'string' ||
    email.trim().length === 0 ||
    email.trim().length > 100 ||
    !EMAIL_REGEX.test(email.trim())
  ) {
    return {
      valid: false,
      message: 'Masukkan alamat email yang valid (maksimal 100 karakter).',
    };
  }

  if (typeof password !== 'string' || password.length < 6) {
    return {
      valid: false,
      message: 'Password minimal 6 karakter.',
    };
  }
  if (password.length > 128) {
    return {
      valid: false,
      message: 'Password maksimal 128 karakter.',
    };
  }

  if (rawConfirm !== undefined && rawConfirm !== null && rawConfirm !== password) {
    return {
      valid: false,
      message: 'Konfirmasi password harus sama dengan password.',
    };
  }

  const nim = normalizeOptionalString(rawNim);
  if (nim === Symbol.for('invalid_type') || (nim !== null && !NIM_REGEX.test(nim))) {
    return {
      valid: false,
      message: 'NIM wajib berupa tepat 10 digit angka.',
    };
  }

  const programStudi = normalizeOptionalString(rawProdi);
  if (
    programStudi === Symbol.for('invalid_type') ||
    (programStudi !== null && (programStudi.length < 3 || programStudi.length > 100))
  ) {
    return {
      valid: false,
      message: 'Program studi harus terdiri dari 3 hingga 100 karakter.',
    };
  }

  return {
    valid: true,
    data: {
      nama: nama.trim(),
      email: email.trim().toLowerCase(),
      password,
      nim,
      program_studi: programStudi,
    },
  };
}

// Register Pengguna Baru
async function register(req, res) {
  try {
    const check = validateRegistrationInput(req.body || {});
    if (!check.valid) {
      return res.status(400).json({ success: false, message: check.message });
    }

    const { nama, email: cleanEmail, password, nim, program_studi } = check.data;

    await ensureUserIdentityColumns();

    // Hash password — hanya hash yang disimpan di DB
    const passwordHash = await bcrypt.hash(password, 10);

    const [result] = await pool.query(
      'INSERT INTO users (nama, email, nim, program_studi, password_hash) VALUES (?, ?, ?, ?, ?)',
      [nama, cleanEmail, nim, program_studi, passwordHash]
    );

    const userId = result.insertId;
    const publicUser = toPublicUser({
      id_user: userId,
      nama,
      email: cleanEmail,
      nim,
      program_studi,
      foto_profil: null,
    });

    const token = jwt.sign(
      { id_user: userId, nama, email: cleanEmail },
      getJwtSecret(),
      { algorithm: 'HS256', expiresIn: getJwtExpiresIn() }
    );

    return res.status(201).json({
      success: true,
      message: 'Registrasi berhasil.',
      token,
      user: publicUser,
    });
  } catch (error) {
    if (error && error.code === 'ER_DUP_ENTRY') {
      const sqlMsg = String(error.sqlMessage || '').toLowerCase();
      if (sqlMsg.includes('nim')) {
        return res.status(409).json({
          success: false,
          message: 'NIM sudah terdaftar pada akun lain. Periksa kembali NIM Anda.',
        });
      }
      return res.status(409).json({
        success: false,
        message: 'Email sudah terdaftar. Silakan masuk atau gunakan email lain.',
      });
    }
    logSafeServerError('AuthRegister', error);
    return res.status(500).json({
      success: false,
      message: 'Terjadi kesalahan pada server saat registrasi.',
    });
  }
}

// Login Pengguna
async function login(req, res) {
  try {
    const { email, password } = req.body || {};

    if (
      typeof email !== 'string' ||
      !email.trim() ||
      typeof password !== 'string' ||
      !password ||
      password.length > 128
    ) {
      return res.status(400).json({ success: false, message: 'Email dan password wajib diisi.' });
    }

    await ensureUserIdentityColumns();

    const cleanEmail = email.trim().toLowerCase();

    const [rows] = await pool.query(
      'SELECT id_user, nama, email, nim, program_studi, foto_profil, password_hash FROM users WHERE email = ?',
      [cleanEmail]
    );

    if (rows.length === 0) {
      return res.status(401).json({ success: false, message: 'Email atau password salah.' });
    }

    const user = rows[0];
    const isPasswordMatch = await bcrypt.compare(password, user.password_hash);
    if (!isPasswordMatch) {
      return res.status(401).json({ success: false, message: 'Email atau password salah.' });
    }

    const token = jwt.sign(
      { id_user: user.id_user, nama: user.nama, email: user.email },
      getJwtSecret(),
      { algorithm: 'HS256', expiresIn: getJwtExpiresIn() }
    );

    return res.status(200).json({
      success: true,
      message: 'Login berhasil.',
      token,
      user: toPublicUser(user),
    });
  } catch (error) {
    logSafeServerError('AuthLogin', error);
    return res.status(500).json({
      success: false,
      message: 'Terjadi kesalahan pada server saat login.',
    });
  }
}

// Get Profile Saat Ini
async function getMe(req, res) {
  try {
    await ensureUserIdentityColumns();

    const [rows] = await pool.query(
      'SELECT id_user, nama, email, nim, program_studi, foto_profil FROM users WHERE id_user = ?',
      [req.user.id_user]
    );

    if (rows.length === 0) {
      return res.status(404).json({ success: false, message: 'Pengguna tidak ditemukan.' });
    }

    return res.status(200).json({
      success: true,
      user: toPublicUser(rows[0]),
    });
  } catch (error) {
    logSafeServerError('AuthGetMe', error);
    return res.status(500).json({
      success: false,
      message: 'Terjadi kesalahan pada server.',
    });
  }
}

module.exports = {
  register,
  login,
  getMe,
  validateRegistrationInput,
  toPublicUser,
  ensureUserIdentityColumns,
};
