const { randomUUID } = require('node:crypto');
const { mkdir, open, rm } = require('node:fs/promises');
const path = require('node:path');
const pool = require('../config/database');
const { posterDirectory } = require('../middleware/eventPosterUpload');

function isManagedPoster(reference) {
  return typeof reference === 'string' && /^event-posters\/[a-zA-Z0-9_-]+\.(png|jpe?g)$/.test(reference);
}

function managedUrlPath(value) {
  try {
    const uri = new URL(value);
    if (!['http:', 'https:'].includes(uri.protocol)) return '';
    return decodeURIComponent(uri.pathname);
  } catch { return ''; }
}

async function enqueuePoster(db, reference, delaySeconds = 0) {
  if (!isManagedPoster(reference)) return;
  await db.query(
    'INSERT INTO event_poster_cleanup (reference, ready_after) VALUES (?, TIMESTAMPADD(SECOND, ?, NOW())) ' +
    'ON DUPLICATE KEY UPDATE ready_after = LEAST(ready_after, VALUES(ready_after))',
    [reference, delaySeconds]
  );
}

const { deleteMediaBlob, posterContentType, saveMediaBlob } = require('./mediaStorage');

async function stagePoster(file) {
  const reference = 'event-posters/' + randomUUID() + file.extension;
  await enqueuePoster(pool, reference, 3600);
  try {
    await saveMediaBlob(reference, file.buffer, posterContentType(reference));
    await mkdir(posterDirectory, { recursive: true });
    const handle = await open(path.join(posterDirectory, path.basename(reference)), 'wx');
    try { await handle.writeFile(file.buffer); } finally { await handle.close(); }
  } catch (error) {
    await enqueuePoster(pool, reference).catch(() => {});
    await drainPosterCleanup();
    throw error;
  }
  return reference;
}

async function adoptPoster(db, reference) {
  await db.query('DELETE FROM event_poster_cleanup WHERE reference = ?', [reference]);
}

let running = false;
async function drainPosterCleanup() {
  if (running) return;
  running = true;
  try {
    const [jobs] = await pool.query(
      'SELECT reference FROM event_poster_cleanup WHERE ready_after <= NOW() ORDER BY ready_after LIMIT 100'
    );
    for (const { reference } of jobs) {
      try {
        if (!isManagedPoster(reference)) throw new Error('INVALID_MANAGED_REFERENCE');
        const [rows] = await pool.query('SELECT poster_event FROM events WHERE poster_event IS NOT NULL');
        const referenced = rows.some((row) => row.poster_event === reference ||
          managedUrlPath(row.poster_event).toLowerCase() === ('/api/' + reference).toLowerCase());
        if (referenced) {
          await pool.query('UPDATE event_poster_cleanup SET ready_after = TIMESTAMPADD(HOUR, 1, NOW()) WHERE reference = ?', [reference]);
          continue;
        }
        await rm(path.join(posterDirectory, path.basename(reference)), { force: true });
        await deleteMediaBlob(reference);
        await pool.query('DELETE FROM event_poster_cleanup WHERE reference = ?', [reference]);
      } catch (error) {
        await pool.query(
          'UPDATE event_poster_cleanup SET attempts = attempts + 1, last_error = ?, ready_after = TIMESTAMPADD(MINUTE, 5, NOW()) WHERE reference = ?',
          [String(error.code || 'CLEANUP_FAILED').slice(0, 100), reference]
        );
        console.error('[PosterCleanup] cleanup tertunda:', error.code || 'CLEANUP_FAILED');
      }
    }
  } catch (error) {
    console.error('[PosterCleanup] antrean belum tersedia:', error.code || 'CLEANUP_FAILED');
  } finally { running = false; }
}

module.exports = { isManagedPoster, managedUrlPath, enqueuePoster, stagePoster, adoptPoster, drainPosterCleanup };
