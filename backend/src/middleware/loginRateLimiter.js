/**
 * Pembatas Percobaan Login (Rate Limiter) — Phase 2 (Task P2.1)
 *
 * Melindungi `POST /api/auth/login` dari brute-force tanpa membocorkan apakah
 * email terdaftar atau tidak, serta mereset penghitung kegagalan akun setelah
 * login sah sehingga penggunaan wajar tidak terganggu.
 */

const bucketsByAccountKey = new Map();
const bucketsByIp = new Map();

function getWindowMs(env = process.env) {
  const parsed = parseInt(env.LOGIN_RATE_LIMIT_WINDOW_MS || '', 10);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : 15 * 60 * 1000;
}

function getMaxAttempts(env = process.env) {
  const parsed = parseInt(env.LOGIN_RATE_LIMIT_MAX_ATTEMPTS || '', 10);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : 8;
}

function pruneExpired(map, now) {
  if (map.size < 500) return;
  for (const [key, entry] of map.entries()) {
    if (entry.resetAt <= now) {
      map.delete(key);
    }
  }
}

function getActiveBucket(map, key, now, windowMs) {
  const existing = map.get(key);
  if (!existing || existing.resetAt <= now) {
    const fresh = { failures: 0, resetAt: now + windowMs };
    map.set(key, fresh);
    return fresh;
  }
  return existing;
}

function resolveClientIp(req) {
  return req.ip || req.socket?.remoteAddress || 'unknown';
}

function loginRateLimiter(req, res, next) {
  const now = Date.now();
  const windowMs = getWindowMs();
  const maxAttempts = getMaxAttempts();
  const maxIpAttempts = maxAttempts * 3;

  pruneExpired(bucketsByAccountKey, now);
  pruneExpired(bucketsByIp, now);

  const ip = resolveClientIp(req);
  const rawEmail = typeof req.body?.email === 'string' ? req.body.email.trim().toLowerCase() : '_empty_';
  const accountKey = `${ip}|${rawEmail}`;

  const accountBucket = getActiveBucket(bucketsByAccountKey, accountKey, now, windowMs);
  const ipBucket = getActiveBucket(bucketsByIp, ip, now, windowMs);

  if (accountBucket.failures >= maxAttempts || ipBucket.failures >= maxIpAttempts) {
    const retryAfterSec = Math.max(
      1,
      Math.ceil(Math.max(accountBucket.resetAt, ipBucket.resetAt) - now) / 1000
    );
    res.setHeader('Retry-After', String(Math.ceil(retryAfterSec)));
    return res.status(429).json({
      success: false,
      message: 'Terlalu banyak percobaan login yang gagal. Silakan tunggu beberapa saat sebelum mencoba lagi.',
    });
  }

  res.on('finish', () => {
    if (res.statusCode === 401) {
      accountBucket.failures += 1;
      ipBucket.failures += 1;
    } else if (res.statusCode >= 200 && res.statusCode < 300) {
      bucketsByAccountKey.delete(accountKey);
    }
  });

  return next();
}

function resetLoginRateLimiter() {
  bucketsByAccountKey.clear();
  bucketsByIp.clear();
}

module.exports = {
  loginRateLimiter,
  resetLoginRateLimiter,
};
