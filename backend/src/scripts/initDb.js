const mysql = require('mysql2/promise');
const bcrypt = require('bcryptjs');
require('dotenv').config();
const { databaseOptions, shouldSeedDemo } = require('../config/databaseOptions');
const { validateRuntimeConfig, logSafeServerError } = require('../config/runtimeConfig');

async function initDatabase() {
  validateRuntimeConfig();
  const dbName = process.env.DB_NAME || 'spontan_db';
  if (!/^[a-zA-Z0-9_-]+$/.test(dbName)) throw new Error('Nama database tidak valid.');
  console.log('[InitDB] Menghubungkan ke database...');
  let connection;
  try {
    connection = await mysql.createConnection(databaseOptions(process.env, { includeDatabase: false }));
    console.log('[InitDB] Berhasil terhubung ke server MySQL.');

    // 1. Buat Database jika belum ada
    await connection.query(`CREATE DATABASE IF NOT EXISTS \`${dbName}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;`);
    console.log('[InitDB] Database siap.');

    await connection.query(`USE \`${dbName}\`;`);

    // 2. Buat Tabel users (mendukung atribut akademik opsional agar kompatibel dengan akun legacy)
    await connection.query(`
      CREATE TABLE IF NOT EXISTS users (
        id_user INT AUTO_INCREMENT PRIMARY KEY,
        nama VARCHAR(100) NOT NULL,
        email VARCHAR(100) NOT NULL UNIQUE,
        nim VARCHAR(20) NULL UNIQUE,
        program_studi VARCHAR(100) NULL,
        foto_profil VARCHAR(255) NULL,
        password_hash VARCHAR(255) NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    `);
    const [userCols] = await connection.query(
      `SELECT COLUMN_NAME FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = ? AND TABLE_NAME = 'users'`,
      [dbName]
    );
    const existingUserCols = new Set(userCols.map((c) => c.COLUMN_NAME));
    if (!existingUserCols.has('nim')) {
      await connection.query('ALTER TABLE users ADD COLUMN nim VARCHAR(20) NULL UNIQUE AFTER email;');
    }
    if (!existingUserCols.has('program_studi')) {
      await connection.query('ALTER TABLE users ADD COLUMN program_studi VARCHAR(100) NULL AFTER nim;');
    }
    if (!existingUserCols.has('foto_profil')) {
      await connection.query('ALTER TABLE users ADD COLUMN foto_profil VARCHAR(255) NULL AFTER program_studi;');
    }
    console.log('[InitDB] Tabel `users` siap.');

    // 3. Buat Tabel events (dengan poster_event sesuai PRD v1.1 Modul 1)
    await connection.query(`
      CREATE TABLE IF NOT EXISTS events (
        id_event INT AUTO_INCREMENT PRIMARY KEY,
        id_pembuat INT NOT NULL,
        judul VARCHAR(150) NOT NULL,
        deskripsi TEXT NOT NULL,
        tanggal_mulai DATE NOT NULL,
        tanggal_selesai DATE NOT NULL,
        lokasi VARCHAR(150) NOT NULL,
        kategori VARCHAR(50) NOT NULL,
        estimasi_peserta INT NOT NULL,
        poster_event VARCHAR(255) NULL,
        status ENUM('draft', 'aktif', 'selesai') DEFAULT 'draft',
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (id_pembuat) REFERENCES users(id_user) ON DELETE CASCADE
      ) ENGINE=InnoDB;
    `);

    // Pastikan kolom poster_event ada jika tabel sudah terbuat sebelumnya
    const [columns] = await connection.query(`
      SELECT COLUMN_NAME 
      FROM INFORMATION_SCHEMA.COLUMNS 
      WHERE TABLE_SCHEMA = ? AND TABLE_NAME = 'events' AND COLUMN_NAME = 'poster_event'
    `, [dbName]);

    if (columns.length === 0) {
      await connection.query(`ALTER TABLE events ADD COLUMN poster_event VARCHAR(255) NULL AFTER estimasi_peserta;`);
      console.log('[InitDB] Kolom `poster_event` ditambahkan ke tabel `events`.');
    }
    console.log('[InitDB] Tabel `events` siap.');

    await require('./migratePhase3')(connection);
    await require('./migratePhase4')(connection);
    await require('./migratePhase3Retention')(connection);
    await require('./migrateNotificationsFcm')(connection);

    // 4. Buat Tabel event_target_audiences
    await connection.query(`
      CREATE TABLE IF NOT EXISTS event_target_audiences (
        id INT AUTO_INCREMENT PRIMARY KEY,
        id_event INT NOT NULL,
        target_audience VARCHAR(50) NOT NULL,
        UNIQUE KEY unique_event_audience (id_event, target_audience),
        FOREIGN KEY (id_event) REFERENCES events(id_event) ON DELETE CASCADE
      ) ENGINE=InnoDB;
    `);
    console.log('[InitDB] Tabel `event_target_audiences` siap.');

    // 5. Buat Tabel kebutuhan_sponsorship (Modul 2)
    await connection.query(`
      CREATE TABLE IF NOT EXISTS kebutuhan_sponsorship (
        id_kebutuhan INT AUTO_INCREMENT PRIMARY KEY,
        id_event INT NOT NULL,
        jenis_kebutuhan ENUM('Dana', 'Barang', 'Media Partner', 'Lainnya') NOT NULL,
        deskripsi VARCHAR(255) NOT NULL,
        nilai_estimasi DECIMAL(15, 2) NOT NULL DEFAULT 0,
        satuan_keterangan VARCHAR(100) NULL,
        status ENUM('Terbuka', 'Terpenuhi') DEFAULT 'Terbuka',
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (id_event) REFERENCES events(id_event) ON DELETE CASCADE
      ) ENGINE=InnoDB;
    `);
    console.log('[InitDB] Tabel `kebutuhan_sponsorship` siap.');

    // 6. Buat Tabel proposals (Modul 2 & 3, sekaligus sumber status proposal untuk Modul 1)
    await connection.query(`
      CREATE TABLE IF NOT EXISTS proposals (
        id_proposal INT AUTO_INCREMENT PRIMARY KEY,
        id_event INT NOT NULL,
        id_sponsor VARCHAR(50) NOT NULL,
        sponsor_name VARCHAR(150) NULL,
        event_name VARCHAR(150) NULL,
        jenis_kebutuhan VARCHAR(100) NULL,
        id_pengirim INT NOT NULL,
        isi_proposal TEXT NOT NULL,
        file_dokumen VARCHAR(255) NULL,
        status ENUM('draft', 'pending', 'accepted', 'rejected', 'cancelled') DEFAULT 'draft',
        alasan_pembatalan TEXT NULL DEFAULT NULL,
        catatan_sponsor TEXT NULL DEFAULT NULL,
        tanggal_kirim DATETIME NULL,
        status_diperbarui_pada DATETIME NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (id_event) REFERENCES events(id_event) ON DELETE CASCADE,
        FOREIGN KEY (id_pengirim) REFERENCES users(id_user) ON DELETE CASCADE
      ) ENGINE=InnoDB;
    `);
    const [proposalCols] = await connection.query(
      `SELECT COLUMN_NAME, DATA_TYPE, COLUMN_TYPE, IS_NULLABLE, COLUMN_DEFAULT, EXTRA
       FROM INFORMATION_SCHEMA.COLUMNS
       WHERE TABLE_SCHEMA = ? AND TABLE_NAME = 'proposals'`,
      [dbName]
    );
    const existingPropCols = new Map(proposalCols.map((c) => [c.COLUMN_NAME, c.DATA_TYPE]));
    const idPropCol = proposalCols.find((c) => c.COLUMN_NAME === 'id_proposal');
    if (idPropCol && String(idPropCol.DATA_TYPE || '').toLowerCase() !== 'int') {
      await connection.query("DELETE FROM proposals WHERE id_proposal NOT REGEXP '^[0-9]+$';");
      await connection.query('ALTER TABLE proposals MODIFY COLUMN id_proposal INT AUTO_INCREMENT;');
    } else if (
      idPropCol &&
      !String(idPropCol.EXTRA || '').toLowerCase().includes('auto_increment')
    ) {
      await connection.query('ALTER TABLE proposals MODIFY COLUMN id_proposal INT AUTO_INCREMENT;');
    }
    const coreProposalCols = new Set([
      'id_proposal',
      'id_event',
      'id_sponsor',
      'id_pengirim',
      'isi_proposal',
    ]);
    for (const col of proposalCols) {
      if (
        !coreProposalCols.has(col.COLUMN_NAME) &&
        /^[a-zA-Z0-9_]+$/.test(col.COLUMN_NAME) &&
        col.IS_NULLABLE === 'NO' &&
        col.COLUMN_DEFAULT === null &&
        !String(col.EXTRA || '').toLowerCase().includes('auto_increment')
      ) {
        await connection.query(
          `ALTER TABLE proposals MODIFY COLUMN \`${col.COLUMN_NAME}\` ${col.COLUMN_TYPE} NULL DEFAULT NULL;`
        );
      }
    }
    if (existingPropCols.get('id_sponsor')?.toLowerCase() === 'int') {
      await connection.query('ALTER TABLE proposals MODIFY COLUMN id_sponsor VARCHAR(50) NOT NULL;');
    }
    if (!existingPropCols.has('sponsor_name')) {
      await connection.query('ALTER TABLE proposals ADD COLUMN sponsor_name VARCHAR(150) NULL AFTER id_sponsor;');
    }
    if (!existingPropCols.has('event_name')) {
      await connection.query('ALTER TABLE proposals ADD COLUMN event_name VARCHAR(150) NULL AFTER sponsor_name;');
    }
    if (!existingPropCols.has('jenis_kebutuhan')) {
      await connection.query('ALTER TABLE proposals ADD COLUMN jenis_kebutuhan VARCHAR(100) NULL AFTER event_name;');
    }
    if (!existingPropCols.has('alasan_pembatalan')) {
      await connection.query('ALTER TABLE proposals ADD COLUMN alasan_pembatalan TEXT NULL DEFAULT NULL AFTER status;');
    }
    if (!existingPropCols.has('catatan_sponsor')) {
      await connection.query('ALTER TABLE proposals ADD COLUMN catatan_sponsor TEXT NULL DEFAULT NULL AFTER alasan_pembatalan;');
    }
    if (!existingPropCols.has('tanggal_kirim')) {
      await connection.query('ALTER TABLE proposals ADD COLUMN tanggal_kirim DATETIME NULL AFTER catatan_sponsor;');
    }
    if (!existingPropCols.has('status_diperbarui_pada')) {
      await connection.query('ALTER TABLE proposals ADD COLUMN status_diperbarui_pada DATETIME NULL AFTER tanggal_kirim;');
    }
    console.log('[InitDB] Tabel `proposals` siap.');

    // 7. Buat Tabel sponsor_tersimpan (Modul 3 - Bookmark & Catatan)
    await require('./migrateSavedSponsors')(connection);
    console.log('[InitDB] Tabel `sponsor_tersimpan` siap.');

    // 5. Seed Test User jika belum ada
    if (shouldSeedDemo()) {
      const [existing] = await connection.query('SELECT id_user FROM users WHERE email = ?', ['dhyva@student.unand.ac.id']);
      if (existing.length === 0) {
        const hash = await bcrypt.hash('password123', 10);
        await connection.query(
          'INSERT INTO users (nama, email, password_hash) VALUES (?, ?, ?)',
          ['Dhyva Aulia Hendri', 'dhyva@student.unand.ac.id', hash]
        );
        console.log('[InitDB] Akun demo development dibuat.');
      }
    }

    console.log('✅ Inisialisasi Database SPONTAN Berhasil Selesai!');
  } catch (error) {
    logSafeServerError('InitDB', error);
    throw error;
  } finally {
    if (connection) await connection.end();
  }
}

if (require.main === module) {
  initDatabase().catch((error) => { logSafeServerError('InitDBFailed', error); process.exitCode = 1; });
}

module.exports = initDatabase;
