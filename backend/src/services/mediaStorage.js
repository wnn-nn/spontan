const { mkdir, writeFile } = require('node:fs/promises');
const path = require('node:path');
const pool = require('../config/database');
const { logSafeServerError } = require('../config/runtimeConfig');

const MEDIA_CHUNK_BYTES = 1024 * 1024;
const MEDIA_TABLE_SQL = `
  CREATE TABLE IF NOT EXISTS media_blobs (
    reference VARCHAR(255) NOT NULL,
    chunk_index INT NOT NULL,
    content_type VARCHAR(100) NOT NULL,
    data LONGBLOB NOT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (reference, chunk_index)
  ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
`;

let poolTableReadyPromise = null;

async function ensureMediaTable(db = pool) {
  if (db !== pool) {
    await db.query(MEDIA_TABLE_SQL);
    return;
  }
  if (!poolTableReadyPromise) {
    poolTableReadyPromise = db.query(MEDIA_TABLE_SQL).catch((error) => {
      poolTableReadyPromise = null;
      throw error;
    });
  }
  await poolTableReadyPromise;
}

function splitBufferIntoChunks(buffer, chunkBytes = MEDIA_CHUNK_BYTES) {
  const source = Buffer.isBuffer(buffer) ? buffer : Buffer.from(buffer || '');
  if (!source.length) return [Buffer.alloc(0)];
  const chunks = [];
  for (let offset = 0; offset < source.length; offset += chunkBytes) {
    chunks.push(source.subarray(offset, offset + chunkBytes));
  }
  return chunks;
}

async function saveMediaBlob(reference, buffer, contentType = 'application/octet-stream', db = pool) {
  if (!reference || typeof reference !== 'string') {
    throw new Error('Referensi media tidak valid.');
  }
  await ensureMediaTable(db);
  const chunks = splitBufferIntoChunks(buffer);
  const hasPoolConnection = typeof db.getConnection === 'function';
  const connection = hasPoolConnection ? await db.getConnection() : db;
  try {
    if (hasPoolConnection && typeof connection.beginTransaction === 'function') {
      await connection.beginTransaction();
    }
    await connection.query('DELETE FROM media_blobs WHERE reference = ?', [reference]);
    for (let index = 0; index < chunks.length; index += 1) {
      await connection.query(
        'INSERT INTO media_blobs (reference, chunk_index, content_type, data) VALUES (?, ?, ?, ?)',
        [reference, index, contentType, chunks[index]]
      );
    }
    if (hasPoolConnection && typeof connection.commit === 'function') {
      await connection.commit();
    }
  } catch (error) {
    if (hasPoolConnection && typeof connection.rollback === 'function') {
      await connection.rollback().catch(() => {});
    }
    throw error;
  } finally {
    if (hasPoolConnection && typeof connection.release === 'function') {
      connection.release();
    }
  }
}

async function loadMediaBlob(reference, { db = pool, cacheDir } = {}) {
  if (!reference || typeof reference !== 'string') return null;
  try {
    const [rows] = await db.query(
      'SELECT content_type, data FROM media_blobs WHERE reference = ? ORDER BY chunk_index ASC',
      [reference]
    );
    if (!rows || !rows.length) return null;
    const parts = rows.map((row) => (Buffer.isBuffer(row.data) ? row.data : Buffer.from(row.data)));
    const buffer = Buffer.concat(parts);
    const contentType = rows[0].content_type || 'application/octet-stream';
    if (cacheDir) {
      try {
        await mkdir(cacheDir, { recursive: true });
        await writeFile(path.join(cacheDir, path.basename(reference)), buffer);
      } catch (_) {}
    }
    return { contentType, buffer };
  } catch (error) {
    if (error && error.code === 'ER_NO_SUCH_TABLE') return null;
    throw error;
  }
}

async function deleteMediaBlob(reference, db = pool) {
  if (!reference || typeof reference !== 'string') return;
  try {
    await db.query('DELETE FROM media_blobs WHERE reference = ?', [reference]);
  } catch (error) {
    if (!error || error.code !== 'ER_NO_SUCH_TABLE') {
      logSafeServerError('MediaBlobCleanup', error);
    }
  }
}

function posterContentType(filename) {
  return String(filename || '').toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
}

module.exports = {
  MEDIA_CHUNK_BYTES,
  MEDIA_TABLE_SQL,
  deleteMediaBlob,
  ensureMediaTable,
  loadMediaBlob,
  posterContentType,
  saveMediaBlob,
  splitBufferIntoChunks,
};
