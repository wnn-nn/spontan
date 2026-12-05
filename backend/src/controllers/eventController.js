const pool = require('../config/database');
const { CATEGORIES, TARGET_AUDIENCES } = require('../constants/referenceData');
const { validateEventTitle } = require('../utils/titleValidator');
const { validateEventDescription } = require('../utils/descriptionValidator');
const { saveEventPoster, removeEventPoster } = require('../middleware/eventPosterUpload');

const STATUSES = ['draft', 'aktif', 'selesai'];
class EventError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

function invalid(message) {
  throw new EventError(400, message);
}

function eventId(raw) {
  const id = Number(raw);
  if (!/^\d+$/.test(raw) || !Number.isSafeInteger(id) || id < 1) {
    invalid('ID event tidak valid.');
  }
  return id;
}

function dateIsValid(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  if (value < '1000-01-01') return false;
  const date = new Date(value + 'T00:00:00.000Z');
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value;
}

function normalizeInput(body, { creating = false, current = {} } = {}) {
  const fields = {};
  const has = (key) => creating || Object.hasOwn(body, key);

  if (has('judul')) {
    if (typeof body.judul !== 'string') invalid('Judul event wajib berupa teks.');
    const error = validateEventTitle(body.judul);
    if (error) invalid(error);
    fields.judul = body.judul.trim();
  }
  if (has('deskripsi')) {
    if (typeof body.deskripsi !== 'string') invalid('Deskripsi event wajib berupa teks.');
    const error = validateEventDescription(body.deskripsi);
    if (error) invalid(error);
    fields.deskripsi = body.deskripsi.trim();
  }
  if (has('kategori')) {
    if (!CATEGORIES.includes(body.kategori)) invalid('Kategori event tidak valid.');
    fields.kategori = body.kategori;
  }
  if (has('lokasi')) {
    const value = typeof body.lokasi === 'string' ? body.lokasi.trim() : '';
    if (!value || value.length > 150) invalid('Lokasi wajib diisi, maksimal 150 karakter.');
    fields.lokasi = value;
  }
  if (has('estimasi_peserta')) {
    const raw = body.estimasi_peserta;
    const count = typeof raw === 'string' && /^\d+$/.test(raw.trim()) ? Number(raw) : raw;
    if (!Number.isInteger(count) || count < 10 || count > 2147483647) {
      invalid('Estimasi peserta harus bilangan bulat minimal 10 yang dapat disimpan.');
    }
    fields.estimasi_peserta = count;
  }
  if (has('tanggal_mulai') || has('tanggal_selesai')) {
    const start = has('tanggal_mulai') ? body.tanggal_mulai : current.tanggal_mulai;
    const end = has('tanggal_selesai') ? body.tanggal_selesai : current.tanggal_selesai;
    if (!dateIsValid(start) || !dateIsValid(end)) {
      invalid('Tanggal mulai dan selesai harus berupa tanggal valid (YYYY-MM-DD).');
    }
    if (end < start) invalid('Tanggal selesai tidak boleh lebih awal dari tanggal mulai.');
    if (creating) {
      const now = new Date();
      const today = [
        now.getFullYear(),
        String(now.getMonth() + 1).padStart(2, '0'),
        String(now.getDate()).padStart(2, '0')
      ].join('-');
      if (start < today) invalid('Tanggal mulai tidak boleh sebelum hari ini.');
    }
    if (has('tanggal_mulai')) fields.tanggal_mulai = start;
    if (has('tanggal_selesai')) fields.tanggal_selesai = end;
  }
  if (!creating && Object.hasOwn(body, 'status')) {
    if (!STATUSES.includes(body.status)) invalid('Status event tidak valid.');
    fields.status = body.status;
  }

  let audiences;
  if (has('target_audiences')) {
    const supplied = body.target_audiences;
    if (!Array.isArray(supplied) || !supplied.length) invalid('Pilih minimal satu target audiens.');
    if (supplied.some((item) => !TARGET_AUDIENCES.includes(item))) {
      invalid('Target audiens tidak valid.');
    }
    audiences = [...new Set(supplied)];
  }

  if (creating) {
    const rawPoster = body.poster_event;
    if (rawPoster != null && typeof rawPoster !== 'string') invalid('Poster harus berupa URL.');
    const poster = rawPoster?.trim() || null;
    if (poster) {
      let uri;
      try {
        uri = new URL(poster);
      } catch (_) {
        invalid('Poster harus berupa URL HTTP atau HTTPS.');
      }
      if (!/^https?:\/\//i.test(poster) || !['http:', 'https:'].includes(uri.protocol) || poster.length > 255) {
        invalid('Poster harus berupa URL HTTP atau HTTPS, maksimal 255 karakter.');
      }
    }
    fields.poster_event = poster;
    fields.status = 'draft';
  }

  return { fields, audiences };
}

async function readEvents(db, userId, id) {
  const params = id === undefined ? [userId] : [userId, id];
  const predicate = id === undefined ? '' : ' AND e.id_event = ?';
  const [rows] = await db.query(
    'SELECT e.*, a.target_audience FROM events e ' +
    'LEFT JOIN event_target_audiences a ON a.id_event = e.id_event ' +
    'WHERE e.id_pembuat = ?' + predicate +
    ' ORDER BY e.created_at DESC, e.id_event DESC, a.id',
    params
  );
  const events = new Map();
  for (const row of rows) {
    const { target_audience, ...event } = row;
    if (!events.has(event.id_event)) {
      events.set(event.id_event, { ...event, target_audiences: [] });
    }
    if (target_audience !== null) events.get(event.id_event).target_audiences.push(target_audience);
  }
  return [...events.values()];
}

async function lockOwnedEvent(db, userId, id) {
  const [rows] = await db.query(
    'SELECT * FROM events WHERE id_event = ? AND id_pembuat = ? FOR UPDATE',
    [id, userId]
  );
  if (!rows.length) throw new EventError(404, 'Event tidak ditemukan atau bukan milik Anda.');
  return rows[0];
}

async function checkProposalStatus(db, id, deleting) {
  let blocked;
  try {
    [blocked] = await db.query(
      'SELECT 1 FROM proposals WHERE id_event = ? AND status IN (?) LIMIT 1 FOR UPDATE',
      [id, deleting ? ['pending', 'accepted'] : ['accepted']]
    );
  } catch (error) {
    // On the Module 1 schema there are no persisted proposals. Keep editing
    // available, but never delete without the authoritative status source.
    if (error.code === 'ER_NO_SUCH_TABLE' && !deleting) return;
    if (error.code === 'ER_NO_SUCH_TABLE') {
      throw new EventError(503, 'Event belum bisa dihapus karena sumber status proposal belum tersedia.');
    }
    throw error;
  }
  if (blocked.length) {
    throw new EventError(403, deleting
      ? 'Event tidak dapat dihapus karena memiliki proposal pending atau accepted.'
      : 'Event tidak dapat diedit karena memiliki proposal accepted.');
  }
}

async function transaction(work) {
  const db = await pool.getConnection();
  try {
    await db.beginTransaction();
    const result = await work(db);
    await db.commit();
    return result;
  } catch (error) {
    await db.rollback();
    throw error;
  } finally {
    db.release();
  }
}

function handle(action) {
  return async (req, res, next) => {
    try {
      await action(req, res);
    } catch (error) {
      if (!(error instanceof EventError)) return next(error);
      res.status(error.status).json({ success: false, message: error.message });
    }
  };
}

const getMyEvents = handle(async (req, res) => {
  res.json({ success: true, data: await readEvents(pool, req.user.id_user) });
});

const getEvent = handle(async (req, res) => {
  const [event] = await readEvents(pool, req.user.id_user, eventId(req.params.id));
  if (!event) throw new EventError(404, 'Event tidak ditemukan atau bukan milik Anda.');
  res.json({ success: true, data: event });
});

const createEvent = handle(async (req, res) => {
  const userId = req.user.id_user;
  const { fields, audiences } = normalizeInput(req.body || {}, { creating: true });
  let uploadedPoster;
  if (req.file) {
    try {
      uploadedPoster = await saveEventPoster(req.file);
      fields.poster_event = uploadedPoster;
    } catch (error) {
      console.error('Gagal menyimpan foto poster event:', error);
      throw new EventError(503, 'Foto poster gagal diunggah. Coba lagi atau hapus foto untuk menyimpan event.');
    }
  }
  let event;
  try {
    event = await transaction(async (db) => {
      const [result] = await db.query('INSERT INTO events SET ?', { ...fields, id_pembuat: userId });
      await db.query(
        'INSERT INTO event_target_audiences (id_event, target_audience) VALUES ?',
        [audiences.map((audience) => [result.insertId, audience])]
      );
      return (await readEvents(db, userId, result.insertId))[0];
    });
  } catch (error) {
    if (uploadedPoster) await removeEventPoster(uploadedPoster);
    console.error('Gagal menyimpan event:', error);
    throw new EventError(500, 'Event gagal disimpan. Coba lagi dalam beberapa saat.');
  }
  res.status(201).json({ success: true, message: 'Event berhasil dibuat.', data: event });
});

const updateEvent = handle(async (req, res) => {
  const userId = req.user.id_user;
  const id = eventId(req.params.id);
  const event = await transaction(async (db) => {
    const current = await lockOwnedEvent(db, userId, id);
    await checkProposalStatus(db, id, false);
    const { fields, audiences } = normalizeInput(req.body || {}, { current });
    if (Object.keys(fields).length > 0) {
      await db.query('UPDATE events SET ? WHERE id_event = ? AND id_pembuat = ?', [fields, id, userId]);
    }
    if (audiences) {
      await db.query('DELETE FROM event_target_audiences WHERE id_event = ?', [id]);
      await db.query(
        'INSERT INTO event_target_audiences (id_event, target_audience) VALUES ?',
        [audiences.map((audience) => [id, audience])]
      );
    }
    return (await readEvents(db, userId, id))[0];
  });
  res.json({ success: true, message: 'Event berhasil diperbarui.', data: event });
});

const deleteEvent = handle(async (req, res) => {
  const userId = req.user.id_user;
  const id = eventId(req.params.id);
  await transaction(async (db) => {
    await lockOwnedEvent(db, userId, id);
    await checkProposalStatus(db, id, true);
    await db.query('DELETE FROM events WHERE id_event = ? AND id_pembuat = ?', [id, userId]);
  });
  res.json({ success: true, message: 'Event berhasil dihapus.' });
});

module.exports = { getMyEvents, getEvent, createEvent, updateEvent, deleteEvent };
