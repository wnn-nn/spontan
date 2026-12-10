const { query, childMutation } = require('../services/childMutation');
const { MutationError } = require('../services/eventTransaction');

const JENIS_KEBUTUHAN = ['Dana', 'Barang', 'Media Partner', 'Lainnya'];
const STATUS_KEBUTUHAN = ['Terbuka', 'Terpenuhi'];

class KebutuhanError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

function parsePositiveInt(raw, label) {
  const value = Number(raw);
  if (!/^\d+$/.test(String(raw ?? '').trim()) || !Number.isSafeInteger(value) || value < 1) {
    throw new KebutuhanError(400, `${label} tidak valid.`);
  }
  return value;
}

function formatKebutuhan(row) {
  return {
    id_kebutuhan: String(row.id_kebutuhan),
    id_event: String(row.id_event),
    event_id: String(row.id_event),
    jenis_kebutuhan: row.jenis_kebutuhan,
    deskripsi: row.deskripsi,
    nilai_estimasi: Number(row.nilai_estimasi),
    satuan_keterangan: row.satuan_keterangan,
    status: row.status,
    created_at: row.created_at,
  };
}

function handle(action, mutating = true) {
  return async (req, res, next) => {
    try {
      if (mutating) await childMutation(req, res, 'kebutuhan', action);
      else await action(req, res);
    } catch (error) {
      if (!(error instanceof KebutuhanError || error instanceof MutationError)) return next(error);
      res.status(error.status).json({ success: false, message: error.message,
        ...(error.commitUncertain ? { code: 'COMMIT_UNCERTAIN', refresh_required: true } : {}) });
    }
  };
}

async function ensureEventOwned(userId, rawEventId) {
  const idEvent = parsePositiveInt(rawEventId, 'ID event');
  const [rows] = await query(
    'SELECT id_event FROM events WHERE id_event = ? AND id_pembuat = ? AND archived_at IS NULL',
    [idEvent, userId]
  );
  if (!rows.length) {
    throw new KebutuhanError(404, 'Event tidak ditemukan atau bukan milik Anda.');
  }
  return idEvent;
}

function validateKebutuhanPayload(body, { creating = false } = {}) {
  const fields = {};
  const has = (key) => creating || Object.hasOwn(body, key);

  if (has('jenis_kebutuhan')) {
    if (!JENIS_KEBUTUHAN.includes(body.jenis_kebutuhan)) {
      throw new KebutuhanError(400, `Jenis kebutuhan harus salah satu dari: ${JENIS_KEBUTUHAN.join(', ')}.`);
    }
    fields.jenis_kebutuhan = body.jenis_kebutuhan;
  }

  if (has('deskripsi')) {
    const deskripsi = typeof body.deskripsi === 'string' ? body.deskripsi.trim() : '';
    if (deskripsi.length < 5 || deskripsi.length > 250) {
      throw new KebutuhanError(400, 'Deskripsi kebutuhan minimal 5 dan maksimal 250 karakter.');
    }
    fields.deskripsi = deskripsi;
  }

  if (has('nilai_estimasi')) {
    const nilai = Number(body.nilai_estimasi);
    if (!Number.isFinite(nilai) || nilai < 0) {
      throw new KebutuhanError(400, 'Nilai estimasi harus berupa angka tidak negatif.');
    }
    fields.nilai_estimasi = nilai;
  }

  if (has('satuan_keterangan')) {
    const rawSatuan = body.satuan_keterangan;
    if (rawSatuan != null && typeof rawSatuan !== 'string') {
      throw new KebutuhanError(400, 'Satuan keterangan harus berupa teks.');
    }
    fields.satuan_keterangan = rawSatuan?.trim() || null;
  }

  if (has('status')) {
    const status = body.status || 'Terbuka';
    if (!STATUS_KEBUTUHAN.includes(status)) {
      throw new KebutuhanError(400, `Status kebutuhan harus salah satu dari: ${STATUS_KEBUTUHAN.join(', ')}.`);
    }
    fields.status = status;
  }

  return fields;
}

// GET /api/kebutuhan?id_event=...
const getKebutuhanByEvent = handle(async (req, res) => {
  const rawEventId = req.query.id_event ?? req.query.event_id;
  const idEvent = await ensureEventOwned(req.user.id_user, rawEventId);

  const [rows] = await query(
    'SELECT * FROM kebutuhan_sponsorship WHERE id_event = ? ORDER BY id_kebutuhan DESC',
    [idEvent]
  );

  res.json({ success: true, data: rows.map(formatKebutuhan) });
}, false);

// POST /api/kebutuhan
const createKebutuhan = handle(async (req, res) => {
  const body = req.body || {};
  const idEvent = await ensureEventOwned(req.user.id_user, body.id_event ?? body.event_id);
  const fields = validateKebutuhanPayload(body, { creating: true });

  const [result] = await query(
    'INSERT INTO kebutuhan_sponsorship SET ?',
    { id_event: idEvent, ...fields }
  );

  const [rows] = await query(
    'SELECT * FROM kebutuhan_sponsorship WHERE id_kebutuhan = ?',
    [result.insertId]
  );

  res.status(201).json({
    success: true,
    message: 'Kebutuhan sponsorship berhasil ditambahkan.',
    data: formatKebutuhan(rows[0]),
  });
});

// PUT /api/kebutuhan/:id
const updateKebutuhan = handle(async (req, res) => {
  const idKebutuhan = parsePositiveInt(req.params.id, 'ID kebutuhan');
  const [existingRows] = await query(
    `SELECT k.* FROM kebutuhan_sponsorship k
     INNER JOIN events e ON e.id_event = k.id_event
     WHERE k.id_kebutuhan = ? AND e.id_pembuat = ?`,
    [idKebutuhan, req.user.id_user]
  );

  if (!existingRows.length) {
    throw new KebutuhanError(404, 'Kebutuhan sponsorship tidak ditemukan atau bukan milik Anda.');
  }

  const fields = validateKebutuhanPayload(req.body || {}, { creating: false });
  if (Object.keys(fields).length > 0) {
    await query(
      'UPDATE kebutuhan_sponsorship SET ? WHERE id_kebutuhan = ?',
      [fields, idKebutuhan]
    );
  }

  const [updatedRows] = await query(
    'SELECT * FROM kebutuhan_sponsorship WHERE id_kebutuhan = ?',
    [idKebutuhan]
  );

  res.json({
    success: true,
    message: 'Kebutuhan sponsorship berhasil diperbarui.',
    data: formatKebutuhan(updatedRows[0]),
  });
});

// DELETE /api/kebutuhan/:id
const deleteKebutuhan = handle(async (req, res) => {
  const idKebutuhan = parsePositiveInt(req.params.id, 'ID kebutuhan');
  const [existingRows] = await query(
    `SELECT k.id_kebutuhan FROM kebutuhan_sponsorship k
     INNER JOIN events e ON e.id_event = k.id_event
     WHERE k.id_kebutuhan = ? AND e.id_pembuat = ?`,
    [idKebutuhan, req.user.id_user]
  );

  if (!existingRows.length) {
    throw new KebutuhanError(404, 'Kebutuhan sponsorship tidak ditemukan atau bukan milik Anda.');
  }

  await query('DELETE FROM kebutuhan_sponsorship WHERE id_kebutuhan = ?', [idKebutuhan]);

  res.json({
    success: true,
    message: 'Kebutuhan sponsorship berhasil dihapus.',
  });
});

module.exports = {
  getKebutuhanByEvent,
  createKebutuhan,
  updateKebutuhan,
  deleteKebutuhan,
};
