const { AsyncLocalStorage } = require('node:async_hooks');
const pool = require('../config/database');
const { transaction, lockEvent, MutationError } = require('./eventTransaction');
const scope = new AsyncLocalStorage();

const query = (...args) => (scope.getStore()?.db || pool).query(...args);
const isMutating = () => Boolean(scope.getStore());
const afterCommit = (action) => scope.getStore().afterCommit.push(action);

const CHILD_TARGETS = {
  proposal: { table: 'proposals', idColumn: 'id_proposal' },
  kebutuhan: { table: 'kebutuhan_sponsorship', idColumn: 'id_kebutuhan' },
  saved_sponsor: { table: 'sponsor_tersimpan', idColumn: 'id' },
};

// Buffer HTTP output until COMMIT succeeds; all SQL in the async scope uses
// the same connection. Discovery reads do not lock children before the parent.
async function childMutation(req, res, kind, action) {
  const callbacks = [];
  const output = await transaction(async (db) => {
    let idEvent;
    if (req.params.id === undefined) {
      idEvent = req.body?.id_event ?? req.body?.event_id;
    } else {
      const target = CHILD_TARGETS[kind];
      if (!target) throw new MutationError(400, 'Tipe data tidak valid.');
      const [rows] = await db.query(
        `SELECT c.id_event FROM ${target.table} c INNER JOIN events e ON e.id_event = c.id_event ` +
        `WHERE c.${target.idColumn} = ? AND e.id_pembuat = ?`, [req.params.id, req.user.id_user]
      );
      if (!rows.length) throw new MutationError(404, 'Data tidak ditemukan atau bukan milik Anda.');
      idEvent = rows[0].id_event;
    }
    if (!/^\d+$/.test(String(idEvent)) || !Number.isSafeInteger(Number(idEvent)) || Number(idEvent) < 1) {
      throw new MutationError(400, 'ID event tidak valid.');
    }
    await lockEvent(db, req.user.id_user, Number(idEvent));
    const result = { status: 200, body: null };
    const buffered = {
      status(value) { result.status = value; return this; },
      json(value) { result.body = value; return this; },
    };
    await scope.run({ db, afterCommit: callbacks }, () => action(req, buffered));
    return result;
  });
  for (const callback of callbacks) {
    try { await callback(); } catch (error) { console.error('[ChildCleanup]', error.code || 'CLEANUP_FAILED'); }
  }
  res.status(output.status).json(output.body);
}

module.exports = { query, childMutation, isMutating, afterCommit };
