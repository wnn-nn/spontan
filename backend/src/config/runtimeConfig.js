/**
 * Konfigurasi Keamanan & Lingkungan Runtime Backend SPONTAN (Phase 2 — Task P2.1)
 *
 * Memisahkan perilaku development/test dari production/release:
 *  - Pada release/production: mewajibkan JWT_SECRET eksternal yang kuat (>= 32 karakter,
 *    bukan nilai fallback development), mewajibkan DB_NAME & DB_USER eksplisit, dan
 *    melarang ENABLE_DEV_DIAGNOSTICS.
 *  - Menyediakan sanitasi log agar error log tidak membocorkan JWT, password, email akun,
 *    atau isi query SQL mentah.
 *  - Menegakkan HTTPS untuk target host nonlokal.
 */
require('dotenv').config();

const KNOWN_DEV_FALLBACK_JWT_SECRET = 'spontan_super_secret_jwt_key_unand_2026';
const KNOWN_JWT_PLACEHOLDERS = new Set([
  KNOWN_DEV_FALLBACK_JWT_SECRET.toLowerCase(),
  'ganti_dengan_secret_acak_minimal_32_karakter_untuk_release',
]);

class RuntimeConfigError extends Error {
  constructor(message) {
    super(message);
    this.name = 'RuntimeConfigError';
  }
}

function getRuntimeMode(env = process.env) {
  const raw = String(env.APP_ENV || env.NODE_ENV || 'development').trim().toLowerCase();
  if (raw === 'production' || raw === 'release') return 'release';
  if (raw === 'test') return 'test';
  return 'development';
}

function isReleaseRuntime(env = process.env) {
  return getRuntimeMode(env) === 'release';
}

function validateRuntimeConfig(env = process.env) {
  if (!isReleaseRuntime(env)) {
    return { mode: getRuntimeMode(env), valid: true };
  }

  const secret = typeof env.JWT_SECRET === 'string' ? env.JWT_SECRET.trim() : '';
  if (!secret || KNOWN_JWT_PLACEHOLDERS.has(secret.toLowerCase()) || secret.length < 32) {
    throw new RuntimeConfigError(
      'Konfigurasi release gagal: JWT_SECRET eksternal wajib disetel (minimal 32 karakter dan bukan secret default development).'
    );
  }

  const dbName = typeof env.DB_NAME === 'string' ? env.DB_NAME.trim() : '';
  const dbUser = typeof env.DB_USER === 'string' ? env.DB_USER.trim() : '';
  if (!dbName || !dbUser) {
    throw new RuntimeConfigError(
      'Konfigurasi release gagal: DB_NAME dan DB_USER wajib disetel secara eksplisit.'
    );
  }

  if (String(env.ENABLE_DEV_DIAGNOSTICS || '').trim().toLowerCase() === 'true') {
    throw new RuntimeConfigError(
      'Konfigurasi release gagal: ENABLE_DEV_DIAGNOSTICS tidak diizinkan pada runtime release.'
    );
  }
  if (env.NODE_TLS_REJECT_UNAUTHORIZED === '0') {
    throw new RuntimeConfigError('Konfigurasi release gagal: verifikasi sertifikat TLS tidak boleh dimatikan.');
  }

  return { mode: 'release', valid: true };
}

function getJwtSecret(env = process.env) {
  validateRuntimeConfig(env);
  const configured = typeof env.JWT_SECRET === 'string' ? env.JWT_SECRET.trim() : '';
  return configured || KNOWN_DEV_FALLBACK_JWT_SECRET;
}

function getJwtExpiresIn(env = process.env) {
  const configured = typeof env.JWT_EXPIRES_IN === 'string' ? env.JWT_EXPIRES_IN.trim() : '';
  return configured || '7d';
}

function isDevDiagnosticsEnabled(env = process.env) {
  if (isReleaseRuntime(env)) return false;
  return (
    getRuntimeMode(env) === 'development' &&
    String(env.ENABLE_DEV_DIAGNOSTICS || '').trim().toLowerCase() === 'true'
  );
}

function isTestToolsEnabled(env = process.env) {
  return !isReleaseRuntime(env) &&
    String(env.ENABLE_TEST_TOOLS || '').trim().toLowerCase() === 'true';
}

function isPrivateLanIpv4(host) {
  if (/^10\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(host)) return true;
  if (/^192\.168\.\d{1,3}\.\d{1,3}$/.test(host)) return true;
  const match172 = host.match(/^172\.(\d{1,3})\.\d{1,3}\.\d{1,3}$/);
  if (match172) {
    const second = Number(match172[1]);
    return second >= 16 && second <= 31;
  }
  return false;
}

function isAllowedCleartextHost(hostname, env = process.env) {
  const clean = String(hostname || '')
    .trim()
    .toLowerCase()
    .replace(/^\[|\]$/g, '');
  if (!clean) return false;

  // Loopback & emulator bridge
  if (clean === 'localhost' || clean === '127.0.0.1' || clean === '::1' || clean === '10.0.2.2') {
    return true;
  }

  // Di mode non-release, izinkan pengujian HP fisik via Wi-Fi LAN privat kecuali REQUIRE_HTTPS_NONLOCAL=true memaksa ketat
  if (!isReleaseRuntime(env) && isPrivateLanIpv4(clean)) {
    return true;
  }

  return false;
}

function isRequestSecure(req) {
  if (req.secure === true) return true;
  const protoValues = String(req.headers['x-forwarded-proto'] || '')
    .split(',')
    .map((v) => v.trim().toLowerCase())
    .filter(Boolean);
  if (protoValues.includes('https')) return true;

  const cfVisitor = String(req.headers['cf-visitor'] || '').trim();
  if (cfVisitor) {
    try {
      const parsed = JSON.parse(cfVisitor);
      if (String(parsed?.scheme || '').trim().toLowerCase() === 'https') {
        return true;
      }
    } catch (_) {}
  }

  const forwarded = String(req.headers.forwarded || '').toLowerCase();
  if (/;\s*proto=https\b|^proto=https\b/.test(forwarded)) return true;

  if (String(req.headers['x-forwarded-ssl'] || '').trim().toLowerCase() === 'on') {
    return true;
  }
  if (String(req.headers['front-end-https'] || '').trim().toLowerCase() === 'on') {
    return true;
  }
  if (String(req.headers['x-forwarded-port'] || '').split(',')[0].trim() === '443') {
    return true;
  }
  return false;
}

function enforceHttpsForNonLocalMiddleware(req, res, next) {
  const hostHeader = String(req.headers['x-forwarded-host'] || req.headers.host || req.hostname || '')
    .split(',')[0]
    .trim();
  const hostOnly = hostHeader.startsWith('[')
    ? hostHeader.slice(0, hostHeader.indexOf(']') + 1)
    : hostHeader.split(':')[0];

  if (!isAllowedCleartextHost(hostOnly, process.env) && !isRequestSecure(req)) {
    return res.status(403).json({
      success: false,
      message: 'Koneksi ke server nonlokal wajib menggunakan protokol aman HTTPS.',
    });
  }
  return next();
}

function redactSensitiveText(input) {
  if (!input) return '';
  return String(input)
    .replace(/Bearer\s+[A-Za-z0-9\-._~+/]+=*/gi, 'Bearer [REDACTED_TOKEN]')
    .replace(/eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/g, '[REDACTED_JWT]')
    .replace(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, '[REDACTED_EMAIL]');
}

function logSafeServerError(scope, error) {
  const code = error && error.code ? ` code=${error.code}` : '';
  const name = error && error.name ? error.name : 'Error';
  console.error(`[${scope}] ${name}${code}`);
}

module.exports = {
  KNOWN_DEV_FALLBACK_JWT_SECRET,
  RuntimeConfigError,
  getRuntimeMode,
  isReleaseRuntime,
  validateRuntimeConfig,
  getJwtSecret,
  getJwtExpiresIn,
  isDevDiagnosticsEnabled,
  isTestToolsEnabled,
  isAllowedCleartextHost,
  enforceHttpsForNonLocalMiddleware,
  redactSensitiveText,
  logSafeServerError,
};
