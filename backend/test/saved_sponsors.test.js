const test = require('node:test');
const assert = require('node:assert/strict');

const migrateSavedSponsors = require('../src/scripts/migrateSavedSponsors');

function createRes() {
  return {
    statusCode: 200,
    body: null,
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(payload) {
      this.body = payload;
      return this;
    },
  };
}

function loadControllerWithMock(queryHandler) {
  const childMutationPath = require.resolve('../src/services/childMutation');
  const controllerPath = require.resolve('../src/controllers/savedSponsorController');
  delete require.cache[controllerPath];
  const originalChildMutation = require.cache[childMutationPath];

  let mutating = false;
  require.cache[childMutationPath] = {
    id: childMutationPath,
    filename: childMutationPath,
    loaded: true,
    exports: {
      query: (sql, params) => queryHandler(sql, params, mutating),
      isMutating: () => mutating,
      afterCommit: (fn) => fn(),
      childMutation: async (req, res, _label, action) => {
        mutating = true;
        try {
          return await action(req, res);
        } finally {
          mutating = false;
        }
      },
    },
  };

  const controller = require('../src/controllers/savedSponsorController');

  return {
    controller,
    restore() {
      delete require.cache[controllerPath];
      if (originalChildMutation) {
        require.cache[childMutationPath] = originalChildMutation;
      } else {
        delete require.cache[childMutationPath];
      }
    },
  };
}

test('migrateSavedSponsors creates sponsor_tersimpan table idempotently', async () => {
  const queries = [];
  await migrateSavedSponsors({
    query: async (sql) => {
      queries.push(sql);
      if (/INFORMATION_SCHEMA\.COLUMNS/i.test(sql)) {
        return [[
          { COLUMN_NAME: 'id', DATA_TYPE: 'int' },
          { COLUMN_NAME: 'id_user', DATA_TYPE: 'int' },
          { COLUMN_NAME: 'id_event', DATA_TYPE: 'int' },
          { COLUMN_NAME: 'id_sponsor', DATA_TYPE: 'varchar' },
          { COLUMN_NAME: 'catatan', DATA_TYPE: 'text' },
          { COLUMN_NAME: 'created_at', DATA_TYPE: 'timestamp' },
        ]];
      }
      return [[]];
    },
  });
  assert.equal(queries.length, 2);
  assert.match(queries[0], /CREATE TABLE IF NOT EXISTS sponsor_tersimpan/i);
  assert.match(queries[0], /id_sponsor VARCHAR\(50\) NOT NULL/i);
  assert.match(queries[0], /unique_user_event_sponsor/i);
  assert.match(queries[1], /INFORMATION_SCHEMA\.COLUMNS/i);
});

test('savedSponsorController create, duplicate 409, note update/clear, and delete', async () => {
  const rows = [];
  let nextId = 1;
  const { controller, restore } = loadControllerWithMock(async (sql, params) => {
    if (/FROM events/i.test(sql)) {
      const [idEvent, idUser] = params;
      if (idEvent === 10 && idUser === 1) return [[{ id_event: 10 }]];
      return [[]];
    }
    if (/SELECT id\s+FROM sponsor_tersimpan/i.test(sql)) {
      const [idUser, idEvent, idSponsor] = params;
      const hit = rows.find(
        (r) => r.id_user === idUser && r.id_event === idEvent && r.id_sponsor === idSponsor
      );
      return [hit ? [{ id: hit.id }] : []];
    }
    if (/INSERT INTO sponsor_tersimpan/i.test(sql)) {
      const [idUser, idEvent, idSponsor, catatan] = params;
      const row = {
        id: nextId++,
        id_user: idUser,
        id_event: idEvent,
        id_sponsor: idSponsor,
        catatan,
        created_at: '2026-12-10T00:00:00.000Z',
      };
      rows.push(row);
      return [{ insertId: row.id }];
    }
    if (/SELECT \* FROM sponsor_tersimpan WHERE id = \?/i.test(sql)) {
      const id = params[0];
      const userId = params[1];
      const hit = rows.find((r) => r.id === id && (userId == null || r.id_user === userId));
      return [hit ? [hit] : []];
    }
    if (/FROM sponsor_tersimpan s\s+INNER JOIN events e/i.test(sql) && /WHERE s\.id = \?/i.test(sql)) {
      const [id, idUser] = params;
      const hit = rows.find((r) => r.id === id && r.id_user === idUser);
      return [hit ? [{ ...hit, event_archived_at: hit.archived ? '2026-12-10' : null }] : []];
    }
    if (/FROM sponsor_tersimpan s\s+INNER JOIN events e/i.test(sql)) {
      const [idUser] = params;
      return [rows.filter((r) => r.id_user === idUser && !r.archived)];
    }
    if (/UPDATE sponsor_tersimpan SET catatan = \?/i.test(sql)) {
      const [catatan, id, idUser] = params;
      const hit = rows.find((r) => r.id === id && r.id_user === idUser);
      if (hit) hit.catatan = catatan;
      return [{ affectedRows: hit ? 1 : 0 }];
    }
    if (/DELETE FROM sponsor_tersimpan/i.test(sql)) {
      const [id, idUser] = params;
      const idx = rows.findIndex((r) => r.id === id && r.id_user === idUser);
      if (idx >= 0) rows.splice(idx, 1);
      return [{ affectedRows: idx >= 0 ? 1 : 0 }];
    }
    throw new Error(`Unexpected SQL: ${sql}`);
  });

  try {
    // 1. Create bookmark with empty catatan -> null
    const addRes = createRes();
    await controller.createSavedSponsor(
      { user: { id_user: 1 }, body: { id_event: 10, id_sponsor: 'SPON-001', catatan: '   ' } },
      addRes,
      (err) => { throw err; }
    );
    assert.equal(addRes.statusCode, 201);
    assert.equal(addRes.body.data.catatan, null);
    assert.equal(addRes.body.data.id_sponsor, 'SPON-001');

    // 2. Duplicate bookmark -> 409
    const dupRes = createRes();
    await controller.createSavedSponsor(
      { user: { id_user: 1 }, body: { id_event: 10, id_sponsor: 'SPON-001' } },
      dupRes,
      (err) => { throw err; }
    );
    assert.equal(dupRes.statusCode, 409);

    // 3. Unowned/archived event -> 404
    const unownedRes = createRes();
    await controller.createSavedSponsor(
      { user: { id_user: 2 }, body: { id_event: 10, id_sponsor: 'SPON-001' } },
      unownedRes,
      (err) => { throw err; }
    );
    assert.equal(unownedRes.statusCode, 404);

    // 4. Note > 500 chars -> 400
    const longNoteRes = createRes();
    await controller.updateSavedSponsorNote(
      { user: { id_user: 1 }, params: { id: '1' }, body: { catatan: 'a'.repeat(501) } },
      longNoteRes,
      (err) => { throw err; }
    );
    assert.equal(longNoteRes.statusCode, 400);

    // 5. Update note -> 200, then clear to null -> 200
    const updateRes = createRes();
    await controller.updateSavedSponsorNote(
      { user: { id_user: 1 }, params: { id: '1' }, body: { catatan: 'Follow up PIC minggu depan' } },
      updateRes,
      (err) => { throw err; }
    );
    assert.equal(updateRes.statusCode, 200);
    assert.equal(updateRes.body.catatan, 'Follow up PIC minggu depan');

    const clearRes = createRes();
    await controller.updateSavedSponsorNote(
      { user: { id_user: 1 }, params: { id: '1' }, body: { catatan: null } },
      clearRes,
      (err) => { throw err; }
    );
    assert.equal(clearRes.statusCode, 200);
    assert.equal(clearRes.body.catatan, null);

    // 6. Another user cannot delete -> 404
    const otherDelRes = createRes();
    await controller.deleteSavedSponsor(
      { user: { id_user: 2 }, params: { id: '1' } },
      otherDelRes,
      (err) => { throw err; }
    );
    assert.equal(otherDelRes.statusCode, 404);

    // 7. Owner deletes -> 200
    const delRes = createRes();
    await controller.deleteSavedSponsor(
      { user: { id_user: 1 }, params: { id: '1' } },
      delRes,
      (err) => { throw err; }
    );
    assert.equal(delRes.statusCode, 200);
    assert.equal(rows.length, 0);
  } finally {
    restore();
  }
});
