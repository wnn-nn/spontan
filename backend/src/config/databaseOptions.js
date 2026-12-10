const fs = require('node:fs');
const { isReleaseRuntime } = require('./runtimeConfig');

class DatabaseConfigError extends Error {
  constructor(code, message) { super(message); this.name = 'DatabaseConfigError'; this.code = code; }
}
const localHost = (host) => ['localhost', '127.0.0.1', '::1'].includes(String(host).toLowerCase());

function databaseOptions(env = process.env, { includeDatabase = true } = {}) {
  const host = env.DB_HOST || 'localhost';
  const port = Number(env.DB_PORT || 3306);
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new DatabaseConfigError('DB_PORT_INVALID', 'Port database tidak valid.');
  }
  const sslFlag = String(env.DB_SSL_ENABLED || 'false').toLowerCase();
  if (!['true', 'false'].includes(sslFlag)) {
    throw new DatabaseConfigError('DB_TLS_FLAG_INVALID', 'DB_SSL_ENABLED harus true atau false.');
  }
  if (!localHost(host) && sslFlag !== 'true') {
    throw new DatabaseConfigError('DB_TLS_REQUIRED', 'Database nonlokal wajib memakai TLS dengan verifikasi identitas.');
  }
  const options = {
    host, port, user: env.DB_USER || 'root', password: env.DB_PASSWORD || '', dateStrings: true,
    ...(includeDatabase ? { database: env.DB_NAME || 'spontan_db' } : {}),
  };
  if (sslFlag === 'true') {
    if (env.NODE_TLS_REJECT_UNAUTHORIZED === '0' || env.DB_SSL_REJECT_UNAUTHORIZED === 'false' || env.DB_SSL_VERIFY_IDENTITY === 'false') {
      throw new DatabaseConfigError('DB_TLS_UNSAFE', 'Verifikasi TLS database tidak boleh dimatikan.');
    }
    options.ssl = { minVersion: 'TLSv1.2', rejectUnauthorized: true, verifyIdentity: true };
    if (env.DB_SSL_CA_FILE) {
      try { options.ssl.ca = fs.readFileSync(env.DB_SSL_CA_FILE); }
      catch { throw new DatabaseConfigError('DB_TLS_CA_UNREADABLE', 'Sertifikat CA database tidak dapat dibaca.'); }
    }
  }
  return options;
}

function assertLocalTestHost(env = process.env) {
  if (!localHost(env.DB_HOST || 'localhost')) {
    throw new DatabaseConfigError('LOCAL_TEST_ONLY', 'Suite Laragon ini hanya boleh memakai host database lokal. Uji cloud memakai gate terpisah.');
  }
}

function shouldSeedDemo(env = process.env) {
  return !isReleaseRuntime(env) && String(env.ENABLE_DEV_SEED || '').toLowerCase() === 'true';
}

module.exports = { databaseOptions, assertLocalTestHost, shouldSeedDemo, DatabaseConfigError };
