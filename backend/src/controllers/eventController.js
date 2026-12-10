const pool = require('../config/database');
const { CATEGORIES, TARGET_AUDIENCES } = require('../constants/referenceData');
const { validateEventTitle } = require('../utils/titleValidator');
const { validateEventDescription } = require('../utils/descriptionValidator');
const { transaction, lockEvent, MutationError } = require('../services/eventTransaction');
const { enqueuePoster, stagePoster, adoptPoster, drainPosterCleanup, managedUrlPath } = require('../services/posterCleanup');
const { removeProposalDocument } = require('../middleware/proposalDocumentUpload');
const { productToday } = require('../utils/productCalendar');
const { logSafeServerError } = require('../config/runtimeConfig');
const { notifyEventStatusPush } = require('../services/fcmPushService');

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

function normalizeInput(body, { creating = false, current = {}, now } = {}) {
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
      const refNow = now instanceof Date ? now : new Date();
      const today = productToday(refNow);
      if (start < today) invalid('Tanggal mulai tidak boleh sebelum hari ini.');
    }
    if (has('tanggal_mulai')) fields.tanggal_mulai = start;
    if (has('tanggal_selesai')) fields.tanggal_selesai = end;
  }
  if (!creating && Object.hasOwn(body, 'status')) {
    if (!STATUSES.includes(body.status)) invalid('Status event tidak valid.');
    const next = { draft: 'aktif', aktif: 'selesai', selesai: null };
    if (body.status !== current.status && body.status !== next[current.status]) {
      throw new EventError(409, 'Transisi status tidak sah. Gunakan Draft → Aktif → Selesai.');
    }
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

  if (creating || Object.hasOwn(body, 'poster_event')) {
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
      if (/\/api\/event-posters\//i.test(managedUrlPath(poster))) {
        invalid('Untuk mempertahankan foto terkelola, jangan kirim poster_event. Untuk mengganti, unggah foto baru.');
      }
    }
    fields.poster_event = poster;
  }
  if (creating) {
    if (Object.hasOwn(body, 'status') && body.status !== 'draft') invalid('Status awal event harus draft.');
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
    'WHERE e.id_pembuat = ? AND e.archived_at IS NULL' + predicate +
    ' ORDER BY e.created_at DESC, e.id_event DESC, a.id',
    params
  );
  const events = new Map();
  for (const row of rows) {
    const { target_audience, ...event } = row;
    if (!events.has(event.id_event)) {
      events.set(event.id_event, { ...event,
        status_changed_at: event.status_changed_at
          ? String(event.status_changed_at).replace(' ', 'T') + 'Z' : null,
        target_audiences: [] });
    }
    if (target_audience !== null) events.get(event.id_event).target_audiences.push(target_audience);
  }
  return [...events.values()];
}

async function checkProposalStatus(db, id, deleting) {
  let blocked;
  try {
    [blocked] = await db.query(
      'SELECT 1 FROM proposals WHERE id_event = ? AND status IN (?) LIMIT 1 FOR UPDATE',
      [id, deleting ? ['pending', 'accepted'] : ['accepted']]
    );
  } catch (error) {
    if (error.code === 'ER_NO_SUCH_TABLE') {
      throw new EventError(503, 'Event belum bisa diubah karena sumber status proposal belum tersedia.');
    }
    throw error;
  }
  if (blocked.length) {
    throw new EventError(403, deleting
      ? 'Event tidak dapat dihapus karena memiliki proposal pending atau accepted.'
      : 'Event tidak dapat diedit karena memiliki proposal accepted.');
  }
}

function handle(action) {
  return async (req, res, next) => {
    try {
      await action(req, res);
    } catch (error) {
      if (!(error instanceof EventError || error instanceof MutationError)) return next(error);
      res.status(error.status).json({ success: false, message: error.message,
        ...(error.commitUncertain ? { code: 'COMMIT_UNCERTAIN', refresh_required: true } : {}) });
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
      uploadedPoster = await stagePoster(req.file);
      fields.poster_event = uploadedPoster;
    } catch (error) {
      logSafeServerError('EventPosterStage', error);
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
      if (uploadedPoster) await adoptPoster(db, uploadedPoster);
      return (await readEvents(db, userId, result.insertId))[0];
    });
  } catch (error) {
    if (uploadedPoster && !error.commitUncertain) {
      await enqueuePoster(pool, uploadedPoster).catch(() => {});
      await drainPosterCleanup();
    }
    if (error instanceof MutationError) throw error;
    logSafeServerError('EventCreate', error);
    throw new EventError(500, 'Event gagal disimpan. Coba lagi dalam beberapa saat.');
  }
  res.status(201).json({ success: true, message: 'Event berhasil dibuat.', data: event });
});

const updateEvent = handle(async (req, res) => {
  const userId = req.user.id_user;
  const id = eventId(req.params.id);
  if (req.file && Object.hasOwn(req.body || {}, 'poster_event')) {
    invalid('Pilih satu perubahan poster: foto atau URL/null.');
  }
  let uploadedPoster;
  if (req.file) {
    try {
      uploadedPoster = await stagePoster(req.file);
    } catch (error) {
      logSafeServerError('EventPosterStage', error);
      throw new EventError(503, 'Foto poster gagal diunggah. Coba lagi dalam beberapa saat.');
    }
  }
  let event;
  let statusChanged = false;
  try {
    event = await transaction(async (db) => {
      const current = await lockEvent(db, userId, id);
      await checkProposalStatus(db, id, false);
      const { fields, audiences } = normalizeInput(req.body || {}, { current });
      if (fields.status !== undefined && fields.status !== current.status) {
        statusChanged = true;
        fields.status_version = Number(current.status_version) + 1;
        fields.status_changed_at = new Date().toISOString().replace('T', ' ').replace('Z', '');
      }
      if (fields.tanggal_mulai !== undefined && fields.tanggal_mulai !== current.tanggal_mulai) {
        fields.schedule_version = Number(current.schedule_version) + 1;
      }
      if (uploadedPoster) {
        fields.poster_event = uploadedPoster;
        await adoptPoster(db, uploadedPoster);
      }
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
      if (Object.hasOwn(fields, 'poster_event') && fields.poster_event !== current.poster_event) {
        await enqueuePoster(db, current.poster_event);
      }
      return (await readEvents(db, userId, id))[0];
    });
  } catch (error) {
    if (uploadedPoster && !error.commitUncertain) {
      await enqueuePoster(pool, uploadedPoster).catch(() => {});
      await drainPosterCleanup();
    }
    throw error;
  }
  await drainPosterCleanup();
  if (statusChanged && event) {
    void notifyEventStatusPush(event);
  }
  res.json({ success: true, message: 'Event berhasil diperbarui.', data: event });
});

const deleteEvent = handle(async (req, res) => {
  const userId = req.user.id_user;
  const id = eventId(req.params.id);
  const outcome = await transaction(async (db) => {
    const current = await lockEvent(db, userId, id);
    await checkProposalStatus(db, id, true);
    const [historyRows] = await db.query(
      "SELECT 1 FROM proposals WHERE id_event = ? AND status IN ('rejected', 'cancelled') LIMIT 1 FOR UPDATE",
      [id]
    );
    if (historyRows.length > 0) {
      await db.query(
        'UPDATE events SET archived_at = UTC_TIMESTAMP(3) WHERE id_event = ? AND id_pembuat = ?',
        [id, userId]
      );
      return { disposition: 'archived', draftPdfRefs: [] };
    }
    const [draftRows] = await db.query(
      "SELECT file_dokumen FROM proposals WHERE id_event = ? AND status = 'draft' AND file_dokumen IS NOT NULL FOR UPDATE",
      [id]
    );
    await db.query('DELETE FROM events WHERE id_event = ? AND id_pembuat = ?', [id, userId]);
    await enqueuePoster(db, current.poster_event);
    return {
      disposition: 'deleted',
      draftPdfRefs: draftRows.map((row) => row.file_dokumen).filter(Boolean),
    };
  });
  if (outcome.disposition === 'deleted') {
    await drainPosterCleanup();
    for (const pdfRef of outcome.draftPdfRefs) {
      await removeProposalDocument(pdfRef);
    }
  }
  res.json({
    success: true,
    message:
      outcome.disposition === 'archived'
        ? 'Event diarsipkan untuk menjaga histori proposal.'
        : 'Event berhasil dihapus.',
    data: { id_event: id, disposition: outcome.disposition },
  });
});

module.exports = {
  getMyEvents,
  getEvent,
  createEvent,
  updateEvent,
  deleteEvent,
  normalizeInput,
  dateIsValid,
  eventId,
  EventError,
};
