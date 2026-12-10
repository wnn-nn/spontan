const { query, childMutation, isMutating } = require('../services/childMutation');
const { MutationError } = require('../services/eventTransaction');

class SavedSponsorError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

function parsePositiveInt(raw, label) {
  const value = Number(raw);
  if (!/^\d+$/.test(String(raw ?? '').trim()) || !Number.isSafeInteger(value) || value < 1) {
    throw new SavedSponsorError(400, `${label} tidak valid.`);
  }
  return value;
}

function normalizeSponsorId(raw) {
  const idSponsor = typeof raw === 'string' ? raw.trim() : '';
  if (!idSponsor || idSponsor.length > 50) {
    throw new SavedSponsorError(400, 'ID sponsor tidak valid.');
  }
  return idSponsor;
}

function normalizeNote(raw) {
  if (raw === undefined || raw === null) return null;
  if (typeof raw !== 'string') {
    throw new SavedSponsorError(400, 'Catatan bookmark harus berupa teks.');
  }
  const trimmed = raw.trim();
  if (!trimmed) return null;
  if (trimmed.length > 500) {
    throw new SavedSponsorError(400, 'Catatan bookmark maksimal 500 karakter.');
  }
  return trimmed;
}

function formatBookmark(row) {
  return {
    id: String(row.id),
    id_user: String(row.id_user),
    id_event: String(row.id_event),
    event_id: String(row.id_event),
    id_sponsor: String(row.id_sponsor),
    sponsor_id: String(row.id_sponsor),
    catatan: row.catatan ?? null,
    created_at: row.created_at,
  };
}

function handle(action, mutating = true) {
  return async (req, res, next) => {
    try {
      if (mutating) await childMutation(req, res, 'saved_sponsor', action);
      else await action(req, res);
    } catch (error) {
      if (!(error instanceof SavedSponsorError || error instanceof MutationError)) return next(error);
      res.status(error.status).json({
        success: false,
        message: error.message,
        ...(error.commitUncertain ? { code: 'COMMIT_UNCERTAIN', refresh_required: true } : {}),
      });
    }
  };
}

async function ensureEventAccessible(userId, rawEventId) {
  const idEvent = parsePositiveInt(rawEventId, 'ID event');
  const [rows] = await query(
    `SELECT id_event
     FROM events
     WHERE id_event = ? AND id_pembuat = ? AND archived_at IS NULL${isMutating() ? ' FOR UPDATE' : ''}`,
    [idEvent, userId]
  );
  if (!rows.length) {
    throw new SavedSponsorError(404, 'Event tidak ditemukan atau sudah tidak tersedia.');
  }
  return idEvent;
}

async function getOwnedBookmark(userId, rawId, { requireActiveEvent = false } = {}) {
  const id = parsePositiveInt(rawId, 'ID bookmark');
  const [rows] = await query(
    `SELECT s.*, e.archived_at AS event_archived_at
     FROM sponsor_tersimpan s
     INNER JOIN events e ON e.id_event = s.id_event
     WHERE s.id = ? AND s.id_user = ?${isMutating() ? ' FOR UPDATE' : ''}`,
    [id, userId]
  );
  if (!rows.length) {
    throw new SavedSponsorError(404, 'Bookmark sponsor tidak ditemukan atau bukan milik Anda.');
  }
  if (requireActiveEvent && rows[0].event_archived_at != null) {
    throw new SavedSponsorError(404, 'Event untuk bookmark ini sudah tidak tersedia.');
  }
  return rows[0];
}

// GET /api/saved-sponsors (FR-M3-02)
const getSavedSponsors = handle(async (req, res) => {
  const params = [req.user.id_user, req.user.id_user];
  let filterSql = '';

  const rawEventId = req.query.id_event ?? req.query.event_id;
  if (rawEventId !== undefined && String(rawEventId).trim() !== '') {
    filterSql += ' AND s.id_event = ?';
    params.push(parsePositiveInt(rawEventId, 'ID event'));
  }

  const [rows] = await query(
    `SELECT s.*
     FROM sponsor_tersimpan s
     INNER JOIN events e ON e.id_event = s.id_event
     WHERE s.id_user = ?
       AND e.id_pembuat = ?
       AND e.archived_at IS NULL${filterSql}
     ORDER BY s.created_at DESC, s.id DESC`,
    params
  );

  res.json({
    success: true,
    data: rows.map(formatBookmark),
  });
}, false);

// POST /api/saved-sponsors (FR-M3-01)
const createSavedSponsor = handle(async (req, res) => {
  const idEvent = await ensureEventAccessible(
    req.user.id_user,
    req.body?.id_event ?? req.body?.event_id
  );
  const idSponsor = normalizeSponsorId(req.body?.id_sponsor ?? req.body?.sponsor_id);
  const catatan = normalizeNote(req.body?.catatan);

  const [existing] = await query(
    `SELECT id
     FROM sponsor_tersimpan
     WHERE id_user = ? AND id_event = ? AND id_sponsor = ?
     LIMIT 1`,
    [req.user.id_user, idEvent, idSponsor]
  );
  if (existing.length > 0) {
    throw new SavedSponsorError(409, 'Sponsor sudah tersimpan di daftar bookmark event ini.');
  }

  const [result] = await query(
    `INSERT INTO sponsor_tersimpan (id_user, id_event, id_sponsor, catatan)
     VALUES (?, ?, ?, ?)`,
    [req.user.id_user, idEvent, idSponsor, catatan]
  );

  const [createdRows] = await query(
    'SELECT * FROM sponsor_tersimpan WHERE id = ?',
    [result.insertId]
  );
  const formatted = formatBookmark(createdRows[0]);

  res.status(201).json({
    success: true,
    message: 'Sponsor berhasil disimpan ke bookmark.',
    data: formatted,
    bookmark: formatted,
  });
});

// PATCH /api/saved-sponsors/:id/note (FR-M3-03)
const updateSavedSponsorNote = handle(async (req, res) => {
  const existing = await getOwnedBookmark(req.user.id_user, req.params.id, {
    requireActiveEvent: true,
  });
  const catatan = normalizeNote(req.body?.catatan);

  await query(
    'UPDATE sponsor_tersimpan SET catatan = ? WHERE id = ? AND id_user = ?',
    [catatan, existing.id, req.user.id_user]
  );

  const [updatedRows] = await query(
    'SELECT * FROM sponsor_tersimpan WHERE id = ? AND id_user = ?',
    [existing.id, req.user.id_user]
  );
  const formatted = formatBookmark(updatedRows[0]);

  res.json({
    success: true,
    message: 'Catatan bookmark berhasil diperbarui.',
    data: formatted,
    catatan: formatted.catatan,
  });
});

// DELETE /api/saved-sponsors/:id (FR-M3-04)
const deleteSavedSponsor = handle(async (req, res) => {
  const existing = await getOwnedBookmark(req.user.id_user, req.params.id);

  await query(
    'DELETE FROM sponsor_tersimpan WHERE id = ? AND id_user = ?',
    [existing.id, req.user.id_user]
  );

  res.json({
    success: true,
    message: 'Bookmark berhasil dihapus.',
  });
});

module.exports = {
  getSavedSponsors,
  createSavedSponsor,
  updateSavedSponsorNote,
  deleteSavedSponsor,
};
