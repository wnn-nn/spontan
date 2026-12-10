const pool = require('../config/database');
const { logSafeServerError } = require('../config/runtimeConfig');
const { getFcmConfigStatus } = require('../services/fcmPushService');

const ALLOWED_PLATFORMS = new Set(['android', 'ios', 'web']);

function validateFcmToken(raw) {
  const token = typeof raw === 'string' ? raw.trim() : '';
  if (token.length < 16 || token.length > 512 || /\s/.test(token)) {
    return null;
  }
  return token;
}

// POST /api/notifications/device-token
// Menyimpan token perangkat FCM untuk akun aktif; jika token sama sebelumnya
// terikat pada akun lain di perangkat yang sama, kepemilikan dialihkan ke akun aktif.
const registerDeviceToken = async (req, res) => {
  try {
    const userId = req.user.id_user;
    const token = validateFcmToken(req.body?.fcm_token);
    if (!token) {
      return res.status(400).json({
        success: false,
        message: 'Format fcm_token tidak valid.',
      });
    }
    const rawPlatform = String(req.body?.platform || 'android').trim().toLowerCase();
    const platform = ALLOWED_PLATFORMS.has(rawPlatform) ? rawPlatform : 'android';

    await pool.query(
      `INSERT INTO user_device_tokens (id_user, fcm_token, platform)
       VALUES (?, ?, ?)
       ON DUPLICATE KEY UPDATE
         id_user = VALUES(id_user),
         platform = VALUES(platform),
         updated_at = CURRENT_TIMESTAMP`,
      [userId, token, platform]
    );

    return res.status(200).json({
      success: true,
      message: 'Token perangkat notifikasi berhasil disimpan.',
      data: {
        platform,
        ...getFcmConfigStatus(),
      },
    });
  } catch (error) {
    logSafeServerError('RegisterDeviceToken', error);
    return res.status(500).json({
      success: false,
      message: 'Gagal menyimpan token perangkat notifikasi.',
    });
  }
};

// DELETE /api/notifications/device-token
// Mencabut token perangkat saat logout agar akun lama tidak lagi menerima push.
const unregisterDeviceToken = async (req, res) => {
  try {
    const userId = req.user.id_user;
    const rawToken = typeof req.body?.fcm_token === 'string' ? req.body.fcm_token.trim() : '';
    let result;
    if (rawToken) {
      [result] = await pool.query(
        'DELETE FROM user_device_tokens WHERE id_user = ? AND fcm_token = ?',
        [userId, rawToken]
      );
    } else {
      [result] = await pool.query(
        'DELETE FROM user_device_tokens WHERE id_user = ?',
        [userId]
      );
    }
    return res.status(200).json({
      success: true,
      message: 'Token perangkat notifikasi berhasil dicabut.',
      data: { removed: Number(result.affectedRows || 0) },
    });
  } catch (error) {
    logSafeServerError('UnregisterDeviceToken', error);
    return res.status(500).json({
      success: false,
      message: 'Gagal mencabut token perangkat notifikasi.',
    });
  }
};

// GET /api/notifications/push-status
// Mengembalikan status kesiapan FCM & jumlah perangkat aktif milik akun pemanggil (tanpa token/rahasia).
const getPushStatus = async (req, res) => {
  try {
    const userId = req.user.id_user;
    const [[row]] = await pool.query(
      'SELECT COUNT(*) AS active_devices FROM user_device_tokens WHERE id_user = ?',
      [userId]
    );
    return res.status(200).json({
      success: true,
      data: {
        ...getFcmConfigStatus(),
        activeDevices: Number(row?.active_devices || 0),
      },
    });
  } catch (error) {
    logSafeServerError('GetPushStatus', error);
    return res.status(500).json({
      success: false,
      message: 'Gagal memeriksa status push notifikasi.',
    });
  }
};

module.exports = {
  registerDeviceToken,
  unregisterDeviceToken,
  getPushStatus,
};
