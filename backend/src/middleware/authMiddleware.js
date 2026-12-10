const jwt = require('jsonwebtoken');
const { getJwtSecret } = require('../config/runtimeConfig');

function authMiddleware(req, res, next) {
  const authHeader = req.headers['authorization'];
  if (!authHeader) {
    return res.status(401).json({
      success: false,
      message: 'Akses ditolak: Token autentikasi tidak ditemukan.'
    });
  }

  const parts = authHeader.split(' ');
  if (parts.length !== 2 || parts[0] !== 'Bearer' || !parts[1].trim()) {
    return res.status(401).json({
      success: false,
      message: 'Format token tidak valid. Gunakan format Bearer <token>.'
    });
  }

  const token = parts[1].trim();

  try {
    const decoded = jwt.verify(token, getJwtSecret(), {
      algorithms: ['HS256'],
    });
    if (!decoded || !Number.isInteger(Number(decoded.id_user)) || Number(decoded.id_user) < 1) {
      return res.status(401).json({
        success: false,
        message: 'Token tidak valid atau telah kedaluwarsa.'
      });
    }
    req.user = {
      id_user: Number(decoded.id_user),
      nama: decoded.nama,
      email: decoded.email,
    };
    return next();
  } catch (_) {
    return res.status(401).json({
      success: false,
      message: 'Token tidak valid atau telah kedaluwarsa.'
    });
  }
}

module.exports = authMiddleware;
