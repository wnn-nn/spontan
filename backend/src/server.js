const express = require('express');
const cors = require('cors');
require('dotenv').config();

const {
  isReleaseRuntime,
  validateRuntimeConfig,
  isDevDiagnosticsEnabled,
  enforceHttpsForNonLocalMiddleware,
  logSafeServerError,
} = require('./config/runtimeConfig');
const authMiddleware = require('./middleware/authMiddleware');
const authRoutes = require('./routes/authRoutes');
const referenceRoutes = require('./routes/referenceRoutes');
const eventRoutes = require('./routes/eventRoutes');
const kebutuhanRoutes = require('./routes/kebutuhanRoutes');
const proposalRoutes = require('./routes/proposalRoutes');
const savedSponsorRoutes = require('./routes/savedSponsorRoutes');
const notificationRoutes = require('./routes/notificationRoutes');
const { posterDirectory } = require('./middleware/eventPosterUpload');
const proposalDocumentRoutes = require('./routes/proposalDocumentRoutes');
const { drainPosterCleanup } = require('./services/posterCleanup');

// Validasi konfigurasi lingkungan sebelum membuka koneksi/listener
validateRuntimeConfig();

const app = express();
const PORT = process.env.PORT || 5000;

app.disable('x-powered-by');
if (process.env.TRUST_PROXY !== undefined && String(process.env.TRUST_PROXY).trim() !== '') {
  const rawTrust = String(process.env.TRUST_PROXY).trim().toLowerCase();
  if (rawTrust === 'false' || rawTrust === '0') {
    app.set('trust proxy', false);
  } else if (rawTrust === 'true') {
    app.set('trust proxy', 1);
  } else if (/^\d+$/.test(rawTrust)) {
    app.set('trust proxy', Number(rawTrust));
  } else {
    app.set('trust proxy', String(process.env.TRUST_PROXY).trim());
  }
} else if (isReleaseRuntime()) {
  app.set('trust proxy', 1);
}

// Middleware Global
app.use(cors());
app.use(enforceHttpsForNonLocalMiddleware);
app.use(express.json());
app.use(express.urlencoded({ extended: true }));

// Logging request tersanitasi (tanpa query sensitif, header auth, token, atau email)
app.use((req, res, next) => {
  console.log(`[${new Date().toLocaleTimeString()}] ${req.method} ${req.path}`);
  next();
});

// Root endpoint
app.get('/', (req, res) => {
  res.status(200).json({
    status: 'ok',
    message: '🚀 SPONTAN Backend REST API siap digunakan!',
    endpoints: {
      health: '/api/health',
      auth: '/api/auth',
      events: '/api/events',
      kebutuhan: '/api/kebutuhan',
      proposals: '/api/proposals',
      savedSponsors: '/api/saved-sponsors',
      notifications: '/api/notifications',
      referenceData: '/api/reference-data'
    }
  });
});

const pool = require('./config/database');

// Health check endpoint
app.get('/api/health', (req, res) => {
  res.status(200).json({
    status: 'ok',
    message: 'Backend SPONTAN berjalan dengan baik.',
    time: new Date().toISOString()
  });
});

// Diagnostik development terbatas: MATI secara default pada runtime biasa & release.
// Hanya aktif bila NODE_ENV=development DAN ENABLE_DEV_DIAGNOSTICS=true, wajib JWT valid,
// serta TIDAK PERNAH mengembalikan baris/email akun lain (hanya hitungan agregat & milik pemanggil).
if (isDevDiagnosticsEnabled()) {
  app.get('/api/debug/db', authMiddleware, async (req, res) => {
    try {
      const [[usersCnt]] = await pool.query('SELECT COUNT(*) AS total FROM users');
      const [[eventsCnt]] = await pool.query('SELECT COUNT(*) AS total FROM events');
      const [[ownEventsCnt]] = await pool.query(
        'SELECT COUNT(*) AS total FROM events WHERE id_pembuat = ?',
        [req.user.id_user]
      );

      return res.status(200).json({
        success: true,
        mode: 'development-diagnostics-scoped',
        timestamp: new Date().toISOString(),
        callerUserId: req.user.id_user,
        counts: {
          totalUsers: usersCnt.total,
          totalEvents: eventsCnt.total,
          callerOwnedEvents: ownEventsCnt.total,
        },
      });
    } catch (error) {
      logSafeServerError('DevDiagnostics', error);
      return res.status(500).json({
        success: false,
        message: 'Gagal memuat ringkasan diagnostik database.',
      });
    }
  });
}

// Routing API
app.use('/api/auth', authRoutes);
app.use('/api/reference-data', referenceRoutes);
app.use('/api/events', eventRoutes);
app.use('/api/kebutuhan', kebutuhanRoutes);
app.use('/api/proposals', proposalRoutes);
app.use('/api/saved-sponsors', savedSponsorRoutes);
app.use('/api/notifications', notificationRoutes);
app.use('/api/event-posters', express.static(posterDirectory, {
  index: false,
  redirect: false,
  setHeaders: (res) => res.setHeader('X-Content-Type-Options', 'nosniff'),
}));
app.use('/api/proposal-documents', proposalDocumentRoutes);

// 404 Route Handler
app.use((req, res) => {
  res.status(404).json({
    success: false,
    message: `Endpoint ${req.path} tidak ditemukan di server SPONTAN.`
  });
});

// Global Error Handler (tanpa membocorkan pesan internal SQL/stack/token ke klien)
app.use((err, req, res, next) => {
  logSafeServerError('UnhandledServerError', err);
  res.status(500).json({
    success: false,
    message: 'Terjadi kesalahan internal pada server.'
  });
});

function startServer({ port = PORT, host } = {}) {
  let posterCleanupTimer;
  const server = app.listen(port, host, () => {
    void drainPosterCleanup();
    posterCleanupTimer = setInterval(() => void drainPosterCleanup(), 60 * 1000);
    posterCleanupTimer.unref();
    console.log(`===============================================`);
    console.log(`🚀 SPONTAN Backend API running on port ${server.address().port}`);
    console.log(`📡 URL: http://localhost:${server.address().port}`);
    console.log(`===============================================`);
  });
  server.once('close', () => clearInterval(posterCleanupTimer));
  return server;
}

if (require.main === module) startServer();

module.exports = app;
module.exports.startServer = startServer;
