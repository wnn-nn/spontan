const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs/promises');
const { spawnSync } = require('node:child_process');
const { databaseOptions, shouldSeedDemo, assertLocalTestHost } = require('../src/config/databaseOptions');
const { validateRuntimeConfig } = require('../src/config/runtimeConfig');
const { assertSafeTestDbName, assertSafeTestMediaDir } = require('../src/scripts/resetModul1TestDataset');

test('P2/P6 nonlocal DB cannot silently connect without TLS', () => {
  assert.throws(() => databaseOptions({ DB_HOST: 'cluster.test.invalid' }), { code: 'DB_TLS_REQUIRED' });
  const options = databaseOptions({ DB_HOST: 'cluster.test.invalid', DB_SSL_ENABLED: 'true' });
  assert.deepEqual(options.ssl, { minVersion: 'TLSv1.2', rejectUnauthorized: true, verifyIdentity: true });
  assert.equal(options.dateStrings, true);
  assert.equal('database' in databaseOptions({}, { includeDatabase: false }), false);
});
test('P6 insecure TLS overrides, invalid flags and missing CA fail closed', () => {
  for (const unsafe of [{ NODE_TLS_REJECT_UNAUTHORIZED: '0' }, { DB_SSL_REJECT_UNAUTHORIZED: 'false' }, { DB_SSL_VERIFY_IDENTITY: 'false' }]) {
    assert.throws(() => databaseOptions({ DB_SSL_ENABLED: 'true', ...unsafe }), { code: 'DB_TLS_UNSAFE' });
  }
  assert.throws(() => databaseOptions({ DB_SSL_ENABLED: 'typo' }), { code: 'DB_TLS_FLAG_INVALID' });
  assert.throws(() => databaseOptions({ DB_PORT: '0' }), { code: 'DB_PORT_INVALID' });
  assert.throws(() => databaseOptions({ DB_SSL_ENABLED: 'true', DB_SSL_CA_FILE: path.join(__dirname, 'nonexistent-test-ca.pem') }), { code: 'DB_TLS_CA_UNREADABLE' });
});
test('P6 demo seed is explicit and cannot be enabled in release', () => {
  assert.equal(shouldSeedDemo({}), false);
  assert.equal(shouldSeedDemo({ NODE_ENV: 'test', ENABLE_DEV_SEED: 'true' }), true);
  assert.equal(shouldSeedDemo({ NODE_ENV: 'production', ENABLE_DEV_SEED: 'true' }), false);
  assert.equal(shouldSeedDemo({ APP_ENV: 'release', NODE_ENV: 'development', ENABLE_DEV_SEED: 'true' }), false);
  const release = { APP_ENV: 'release', DB_NAME: 'synthetic_test', DB_USER: 'synthetic', JWT_SECRET: 'unit-test-only-config-secret-32-characters' };
  assert.throws(() => validateRuntimeConfig({ ...release, JWT_SECRET: 'ganti_dengan_secret_acak_minimal_32_karakter_untuk_release' }), { name: 'RuntimeConfigError' });
  assert.throws(() => validateRuntimeConfig({ ...release, NODE_TLS_REJECT_UNAUTHORIZED: '0' }), { name: 'RuntimeConfigError' });
});
test('P1 local destructive fixtures reject cloud hosts and unsafe schema identifiers', () => {
  assert.throws(() => assertLocalTestHost({ DB_HOST: 'cluster.test.invalid' }), { code: 'LOCAL_TEST_ONLY' });
  for (const name of ['spontan_db', 'x`; DROP DATABASE x; --_test', '../data_test', '_test']) {
    assert.throws(() => assertSafeTestDbName(name));
  }
  assert.doesNotThrow(() => assertSafeTestDbName('spontan_db_test'));
});
test('P1 fixture media reset rejects workspace, traversal and junction targets', async () => {
  const workspace = path.resolve(__dirname, '../..');
  for (const target of [workspace, path.join(workspace, 'filepunyague'), path.join(workspace, '.phase4-build/test-media/../../')]) {
    await assert.rejects(assertSafeTestMediaDir(target));
  }
  const root = path.join(workspace, '.phase4-build/test-media');
  await fs.mkdir(root, { recursive: true });
  const fixture = await fs.mkdtemp(path.join(root, 'guard-'));
  const target = path.join(fixture, 'target');
  const link = path.join(fixture, 'link');
  try {
    await fs.mkdir(target);
    let createdRealLink = false;
    try {
      await fs.symlink(target, link, process.platform === 'win32' ? 'junction' : 'dir');
      createdRealLink = true;
    } catch (error) {
      if (error.code !== 'EPERM' && error.code !== 'EACCES') throw error;
    }
    if (createdRealLink) {
      await assert.rejects(
        assertSafeTestMediaDir(path.join(link, 'fixture')),
        /symlink\/junction/i,
      );
    } else {
      const normalizedLink = process.platform === 'win32' ? link.toLowerCase() : link;
      await assert.rejects(
        assertSafeTestMediaDir(path.join(link, 'fixture'), {
          lstatImpl: async (cursor) => {
            const normalizedCursor = process.platform === 'win32' ? cursor.toLowerCase() : cursor;
            if (normalizedCursor === normalizedLink) {
              return { isSymbolicLink: () => true };
            }
            return fs.lstat(cursor);
          },
        }),
        /symlink\/junction/i,
      );
    }
  } finally {
    await fs.unlink(link).catch((error) => { if (error.code !== 'ENOENT') throw error; });
    await fs.rmdir(target);
    await fs.rmdir(fixture);
  }
});
test('P6 init CLI reports failure with nonzero exit and no credential output', () => {
  const child = spawnSync(process.execPath, ['src/scripts/initDb.js'], {
    cwd: path.resolve(__dirname, '..'), encoding: 'utf8', windowsHide: true,
    env: { ...process.env, APP_ENV: 'test', DB_HOST: 'localhost', DB_PORT: '0', DB_PASSWORD: 'SYNTHETIC_NEVER_LOG_ME', DB_NAME: 'spontan_bootstrap_test' },
    timeout: 10000,
  });
  assert.equal(child.status, 1);
  assert.equal((child.stdout + child.stderr).includes('SYNTHETIC_NEVER_LOG_ME'), false);
});
test('P6 release auth checks schema without performing ALTER', async () => {
  const previous = process.env.APP_ENV;
  process.env.APP_ENV = 'release';
  const calls = [];
  try {
    const { ensureUserIdentityColumns } = require('../src/controllers/authController');
    await assert.rejects(ensureUserIdentityColumns({ query: async (sql) => { calls.push(sql); return [[{ COLUMN_NAME: 'nim' }]]; } }), { code: 'SCHEMA_MIGRATION_REQUIRED' });
    await ensureUserIdentityColumns({ query: async (sql) => { calls.push(sql); return [[{ COLUMN_NAME: 'nim' }, { COLUMN_NAME: 'program_studi' }, { COLUMN_NAME: 'foto_profil' }]]; } });
    assert.equal(calls.some((sql) => /ALTER|CREATE|DROP/i.test(sql)), false);
  } finally {
    if (previous === undefined) delete process.env.APP_ENV; else process.env.APP_ENV = previous;
    await require('../src/config/database').end();
  }
});
test('T-NEW-03 loginRateLimiter ignores spoofed X-Forwarded-For and enforces 429', () => {
  const { EventEmitter } = require('node:events');
  const { loginRateLimiter, resetLoginRateLimiter } = require('../src/middleware/loginRateLimiter');
  const prevMax = process.env.LOGIN_RATE_LIMIT_MAX_ATTEMPTS;
  process.env.LOGIN_RATE_LIMIT_MAX_ATTEMPTS = '3';
  resetLoginRateLimiter();
  try {
    const statuses = [];
    for (let i = 0; i < 4; i++) {
      const req = {
        ip: '127.0.0.1',
        headers: { 'x-forwarded-for': `203.0.113.${i + 1}` },
        body: { email: 'spoof.unit@test.invalid' },
        socket: { remoteAddress: '127.0.0.1' },
      };
      const res = Object.assign(new EventEmitter(), {
        statusCode: 200,
        headers: {},
        setHeader(k, v) { this.headers[k] = v; },
        status(code) { this.statusCode = code; return this; },
        json() { return this; },
      });
      let calledNext = false;
      loginRateLimiter(req, res, () => {
        calledNext = true;
        res.statusCode = 401;
        res.emit('finish');
      });
      statuses.push(calledNext ? 401 : res.statusCode);
    }
    assert.deepEqual(statuses, [401, 401, 401, 429]);
  } finally {
    resetLoginRateLimiter();
    if (prevMax === undefined) delete process.env.LOGIN_RATE_LIMIT_MAX_ATTEMPTS;
    else process.env.LOGIN_RATE_LIMIT_MAX_ATTEMPTS = prevMax;
  }
});
test('T-NEW-04 eventTransaction never calls release() after destroy() on uncertain commit or rollback failure', async () => {
  const pool = require('../src/config/database');
  const { transaction } = require('../src/services/eventTransaction');
  const originalGetConnection = pool.getConnection;
  try {
    for (const mode of ['commitFail', 'rollbackFail']) {
      let destroyedCount = 0;
      let releasedCount = 0;
      pool.getConnection = async () => ({
        query: async () => [[]],
        beginTransaction: async () => {},
        commit: async () => {
          if (mode === 'commitFail') throw Object.assign(new Error('lost ack'), { code: 'ECONNRESET' });
        },
        rollback: async () => {
          if (mode === 'rollbackFail') throw Object.assign(new Error('conn dead'), { code: 'ECONNRESET' });
        },
        destroy() { destroyedCount++; },
        release() { releasedCount++; },
      });
      await assert.rejects(
        transaction(async () => {
          if (mode === 'rollbackFail') throw new Error('work failed');
          return 'ok';
        })
      );
      assert.equal(destroyedCount, 1, `${mode} must destroy broken connection`);
      assert.equal(releasedCount, 0, `${mode} must not release destroyed connection`);
    }
  } finally {
    pool.getConnection = originalGetConnection;
  }
});
test('enforceHttpsForNonLocalMiddleware accepts Cloudflare HTTPS visitor and rejects cleartext HTTP', () => {
  const { EventEmitter } = require('node:events');
  const { enforceHttpsForNonLocalMiddleware } = require('../src/config/runtimeConfig');

  const runMiddleware = (headers) => {
    const res = Object.assign(new EventEmitter(), {
      statusCode: 200,
      status(code) { this.statusCode = code; return this; },
      json(body) { this.body = body; return this; },
    });
    let nextCalled = false;
    enforceHttpsForNonLocalMiddleware(
      { secure: false, headers },
      res,
      () => { nextCalled = true; },
    );
    return { statusCode: res.statusCode, nextCalled };
  };

  assert.deepEqual(
    runMiddleware({ host: 'api.spontan.invalid', 'cf-visitor': '{"scheme":"http"}' }),
    { statusCode: 403, nextCalled: false },
  );
  assert.deepEqual(
    runMiddleware({ host: 'api.spontan.invalid', 'cf-visitor': '{"scheme":"https"}' }),
    { statusCode: 200, nextCalled: true },
  );
  assert.deepEqual(
    runMiddleware({ host: 'api.spontan.invalid', 'x-forwarded-port': '443' }),
    { statusCode: 200, nextCalled: true },
  );
});

test('mediaStorage splits, reassembles, and deletes multi-chunk blobs cleanly', async () => {
  const {
    MEDIA_CHUNK_BYTES,
    deleteMediaBlob,
    loadMediaBlob,
    posterContentType,
    saveMediaBlob,
  } = require('../src/services/mediaStorage');

  const store = new Map();
  const mockDb = {
    async query(sql, params = []) {
      const normalized = sql.replace(/\s+/g, ' ').trim();
      if (normalized.startsWith('CREATE TABLE IF NOT EXISTS media_blobs')) {
        return [[]];
      }
      if (normalized.startsWith('DELETE FROM media_blobs WHERE reference = ?')) {
        store.delete(params[0]);
        return [{ affectedRows: 1 }];
      }
      if (normalized.startsWith('INSERT INTO media_blobs')) {
        const [ref, idx, contentType, data] = params;
        const rows = store.get(ref) || [];
        rows.push({ chunk_index: idx, content_type: contentType, data: Buffer.from(data) });
        store.set(ref, rows);
        return [{ affectedRows: 1 }];
      }
      if (normalized.startsWith('SELECT content_type, data FROM media_blobs WHERE reference = ?')) {
        const rows = [...(store.get(params[0]) || [])].sort((a, b) => a.chunk_index - b.chunk_index);
        return [rows];
      }
      throw new Error('Unexpected SQL: ' + normalized);
    },
  };

  const payload = Buffer.alloc(MEDIA_CHUNK_BYTES + 4096, 0x42);
  await saveMediaBlob('event-posters/test-poster.png', payload, posterContentType('test-poster.png'), mockDb);
  assert.equal((store.get('event-posters/test-poster.png') || []).length, 2);

  const loaded = await loadMediaBlob('event-posters/test-poster.png', { db: mockDb });
  assert.ok(loaded);
  assert.equal(loaded.contentType, 'image/png');
  assert.equal(Buffer.compare(loaded.buffer, payload), 0);

  await deleteMediaBlob('event-posters/test-poster.png', mockDb);
  const missing = await loadMediaBlob('event-posters/test-poster.png', { db: mockDb });
  assert.equal(missing, null);
});
