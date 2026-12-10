const pool = require('../config/database');

async function migratePhase4(db = pool) {
  const [rows] = await db.query('SHOW COLUMNS FROM events');
  const columns = new Set(rows.map((row) => row.Field));
  for (const [name, definition] of Object.entries({
    schedule_version: 'INT UNSIGNED NOT NULL DEFAULT 1',
    status_version: 'INT UNSIGNED NOT NULL DEFAULT 0',
    status_changed_at: 'DATETIME(3) NULL',
  })) {
    if (!columns.has(name)) await db.query(`ALTER TABLE events ADD COLUMN ${name} ${definition}`);
  }
}
if (require.main === module) {
  migratePhase4().then(() => console.log('Migrasi versi notifikasi event Phase 4 selesai.'))
    .catch((error) => { console.error('Migrasi gagal:', error.code); process.exitCode = 1; })
    .finally(() => pool.end());
}
module.exports = migratePhase4;
