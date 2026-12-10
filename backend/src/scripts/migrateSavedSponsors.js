const mysql = require('mysql2/promise');
require('dotenv').config();
const { databaseOptions } = require('../config/databaseOptions');

/**
 * Migrasi aditif & idempoten untuk tabel `sponsor_tersimpan` (Modul 3 - Bookmark & Catatan).
 */
async function migrateSavedSponsors(externalDb) {
  const dbName = process.env.DB_NAME || 'spontan_db';
  if (!/^[a-zA-Z0-9_-]+$/.test(dbName)) {
    throw new Error('Nama database tidak valid.');
  }
  const db = externalDb || await mysql.createConnection(databaseOptions(process.env));
  try {
    await db.query(`
      CREATE TABLE IF NOT EXISTS sponsor_tersimpan (
        id INT AUTO_INCREMENT PRIMARY KEY,
        id_user INT NOT NULL,
        id_event INT NOT NULL,
        id_sponsor VARCHAR(50) NOT NULL,
        catatan TEXT NULL DEFAULT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        UNIQUE KEY unique_user_event_sponsor (id_user, id_event, id_sponsor),
        INDEX idx_sponsor_tersimpan_user_event (id_user, id_event),
        FOREIGN KEY (id_user) REFERENCES users(id_user) ON DELETE CASCADE,
        FOREIGN KEY (id_event) REFERENCES events(id_event) ON DELETE CASCADE
      ) ENGINE=InnoDB;
    `);

    const [cols] = await db.query(
      `SELECT COLUMN_NAME, DATA_TYPE
       FROM INFORMATION_SCHEMA.COLUMNS
       WHERE TABLE_SCHEMA = ? AND TABLE_NAME = 'sponsor_tersimpan'`,
      [dbName]
    );
    const existing = new Map(cols.map((c) => [c.COLUMN_NAME, c.DATA_TYPE]));

    // Jika tabel lama belum punya kolom `id` atau `id_user`, buat ulang dengan skema standar
    if (!existing.has('id') || !existing.has('id_user')) {
      await db.query('DROP TABLE sponsor_tersimpan;');
      await db.query(`
        CREATE TABLE sponsor_tersimpan (
          id INT AUTO_INCREMENT PRIMARY KEY,
          id_user INT NOT NULL,
          id_event INT NOT NULL,
          id_sponsor VARCHAR(50) NOT NULL,
          catatan TEXT NULL DEFAULT NULL,
          created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
          UNIQUE KEY unique_user_event_sponsor (id_user, id_event, id_sponsor),
          INDEX idx_sponsor_tersimpan_user_event (id_user, id_event),
          FOREIGN KEY (id_user) REFERENCES users(id_user) ON DELETE CASCADE,
          FOREIGN KEY (id_event) REFERENCES events(id_event) ON DELETE CASCADE
        ) ENGINE=InnoDB;
      `);
      return;
    }

    if (existing.get('id_sponsor') && existing.get('id_sponsor').toLowerCase() === 'int') {
      await db.query('ALTER TABLE sponsor_tersimpan MODIFY COLUMN id_sponsor VARCHAR(50) NOT NULL;');
    }
    if (!existing.has('catatan')) {
      await db.query('ALTER TABLE sponsor_tersimpan ADD COLUMN catatan TEXT NULL DEFAULT NULL AFTER id_sponsor;');
    }
    if (!existing.has('created_at')) {
      await db.query('ALTER TABLE sponsor_tersimpan ADD COLUMN created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP;');
    }
  } finally {
    if (!externalDb) await db.end();
  }
}

if (require.main === module) {
  migrateSavedSponsors()
    .then(() => console.log('Migrasi tabel sponsor_tersimpan selesai.'))
    .catch((error) => {
      console.error('Migrasi sponsor_tersimpan gagal:', error.code || error.name);
      process.exitCode = 1;
    });
}

module.exports = migrateSavedSponsors;
