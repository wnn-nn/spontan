const mysql = require('mysql2/promise');
require('dotenv').config();
const { databaseOptions } = require('../config/databaseOptions');

/**
 * Migrasi aditif & idempoten untuk penyimpanan device token FCM (`user_device_tokens`).
 * Tidak mengubah tabel/FK milik Modul 1, Modul 2, maupun Modul 3.
 */
async function migrateNotificationsFcm(externalDb) {
  const dbName = process.env.DB_NAME || 'spontan_db';
  if (!/^[a-zA-Z0-9_-]+$/.test(dbName)) {
    throw new Error('Nama database tidak valid.');
  }
  const db = externalDb || await mysql.createConnection(databaseOptions(process.env));
  try {
    await db.query(`
      CREATE TABLE IF NOT EXISTS user_device_tokens (
        id INT AUTO_INCREMENT PRIMARY KEY,
        id_user INT NOT NULL,
        fcm_token VARCHAR(512) NOT NULL UNIQUE,
        platform ENUM('android', 'ios', 'web') NOT NULL DEFAULT 'android',
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        INDEX idx_user_device_tokens_user (id_user),
        CONSTRAINT fk_user_device_tokens_user
          FOREIGN KEY (id_user) REFERENCES users(id_user) ON DELETE CASCADE
      ) ENGINE=InnoDB;
    `);
  } finally {
    if (!externalDb) await db.end();
  }
}

if (require.main === module) {
  migrateNotificationsFcm()
    .then(() => console.log('Migrasi tabel user_device_tokens (FCM) selesai.'))
    .catch((error) => {
      console.error('Migrasi FCM gagal:', error.code || error.name);
      process.exitCode = 1;
    });
}

module.exports = migrateNotificationsFcm;
