const pool = require('../config/database');

async function migratePhase3(db = pool) {
  await db.query(`CREATE TABLE IF NOT EXISTS event_poster_cleanup (
    reference VARCHAR(255) PRIMARY KEY,
    ready_after DATETIME NOT NULL,
    attempts INT NOT NULL DEFAULT 0,
    last_error VARCHAR(100) NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    INDEX idx_poster_cleanup_ready (ready_after)
  ) ENGINE=InnoDB`);
}

if (require.main === module) {
  migratePhase3().then(() => console.log('Migrasi Phase 3 selesai (tanpa perubahan FK/retensi).'))
    .catch((error) => { console.error('Migrasi gagal:', error.code); process.exitCode = 1; })
    .finally(() => pool.end());
}
module.exports = migratePhase3;
