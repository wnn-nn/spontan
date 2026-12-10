const pool = require('../config/database');

class MutationError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

// Every event/child writer acquires the parent first. Never retry an uncertain
// COMMIT: the caller must refresh the authoritative snapshot before retrying.
async function transaction(work) {
  const db = await pool.getConnection();
  let committing = false;
  let destroyed = false;
  try {
    // Discovery reads may precede waiting for the parent lock. Later duplicate
    // and status reads must see the winner's committed state, not that snapshot.
    await db.query('SET TRANSACTION ISOLATION LEVEL READ COMMITTED');
    await db.beginTransaction();
    const result = await work(db);
    committing = true;
    await db.commit();
    return result;
  } catch (error) {
    if (committing) {
      destroyed = true;
      db.destroy();
      const uncertain = new MutationError(503, 'Hasil penyimpanan belum dapat dipastikan. Muat ulang data server sebelum mencoba lagi.');
      uncertain.commitUncertain = true;
      throw uncertain;
    }
    try { await db.rollback(); } catch { destroyed = true; db.destroy(); }
    if (['ER_LOCK_DEADLOCK', 'ER_LOCK_WAIT_TIMEOUT'].includes(error.code)) {
      throw new MutationError(409, 'Data sedang diubah oleh permintaan lain. Muat ulang lalu coba lagi.');
    }
    throw error;
  } finally {
    if (!destroyed) db.release();
  }
}

async function lockEvent(db, userId, id) {
  const [rows] = await db.query(
    'SELECT * FROM events WHERE id_event = ? AND id_pembuat = ? AND archived_at IS NULL FOR UPDATE', [id, userId]
  );
  if (!rows.length) throw new MutationError(404, 'Event tidak ditemukan atau bukan milik Anda.');
  return rows[0];
}

module.exports = { transaction, lockEvent, MutationError };
