const express = require('express');
const pool = require('../config/database');
const authMiddleware = require('../middleware/authMiddleware');
const { proposalDirectory, proposalReferencePrefix } = require('../middleware/proposalDocumentUpload');

const router = express.Router();
router.use(authMiddleware);
router.get('/:filename', async (req, res, next) => {
  const filename = req.params.filename;
  if (!/^[a-zA-Z0-9][a-zA-Z0-9._-]{0,240}\.pdf$/.test(filename)) {
    return res.status(404).json({ success: false, message: 'Dokumen tidak ditemukan.' });
  }
  try {
    const reference = proposalReferencePrefix + filename;
    const [rows] = await pool.query(
      'SELECT id_proposal FROM proposals WHERE id_pengirim = ? AND file_dokumen IN (?, ?) LIMIT 1',
      [req.user.id_user, reference, '/api/' + reference]
    );
    if (!rows.length) return res.status(404).json({ success: false, message: 'Dokumen tidak ditemukan.' });
    res.set({ 'Cache-Control': 'private, no-store', 'X-Content-Type-Options': 'nosniff' });
    return res.sendFile(filename, { root: proposalDirectory, dotfiles: 'deny' }, async (error) => {
      if (!error) return;
      if (res.headersSent) return next(error);
      if (error.status === 404 || error.statusCode === 404 || error.code === 'ENOENT') {
        try {
          const { loadMediaBlob } = require('../services/mediaStorage');
          const blob = await loadMediaBlob('proposal-documents/' + filename, { cacheDir: proposalDirectory });
          if (blob) {
            return res.type(blob.contentType || 'application/pdf').send(blob.buffer);
          }
        } catch (restoreError) {
          return next(restoreError);
        }
        return res.status(404).json({ success: false, message: 'Dokumen tidak ditemukan.' });
      }
      return next(error);
    });
  } catch (error) { return next(error); }
});
module.exports = router;
