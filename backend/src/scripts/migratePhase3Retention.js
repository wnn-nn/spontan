const pool = require('../config/database');

async function migratePhase3Retention(db = pool) {
  const [cols] = await db.query('SHOW COLUMNS FROM events');
  const columnNames = new Set(cols.map((row) => row.Field));
  if (!columnNames.has('archived_at')) {
    await db.query('ALTER TABLE events ADD COLUMN archived_at DATETIME(3) NULL');
  }

  const [indexes] = await db.query(
    "SHOW INDEX FROM events WHERE Key_name = 'idx_events_owner_archived'"
  );
  if (indexes.length === 0) {
    await db.query(
      'ALTER TABLE events ADD INDEX idx_events_owner_archived (id_pembuat, archived_at)'
    );
  }
}

if (require.main === module) {
  migratePhase3Retention()
    .then(() => console.log('Migrasi retensi Phase 3B (events.archived_at) selesai.'))
    .catch((error) => {
      console.error('Migrasi retensi gagal:', error.code || 'MIGRATION_FAILED');
      process.exitCode = 1;
    })
    .finally(() => pool.end());
}

module.exports = migratePhase3Retention;
