/**
 * Reset Dataset Uji Terisolasi Phase 1 (Task P1.3)
 *
 * PERINGATAN KEAMANAN:
 *  - Skrip ini MENOLAK berjalan pada `spontan_db` atau nama database mana pun
 *    yang tidak berakhiran `_test`.
 *  - Default target DB : `spontan_db_test`
 *  - Default media dir : `<repo_root>/filepunyague/test_media` (di dalam .gitignore)
 *
 * Dataset yang disiapkan (sinkron dengan schema Modul 1 Anggun & Modul 2 Dhyva):
 *  - Akun A (id_user=1, pemilik utama) & Akun B (id_user=2, penguji isolasi lintas akun)
 *  - Event 101 (Akun A, draft, masa depan, tanpa proposal -> bebas edit & hapus)
 *  - Event 102 (Akun A, draft, masa depan, 1 kebutuhan Dana + 1 proposal PENDING -> boleh edit, blokir hapus 403)
 *  - Event 103 (Akun A, aktif, masa depan, poster PNG, 1 proposal ACCEPTED -> blokir edit 403 & blokir hapus 403)
 *  - Event 104 (Akun A, selesai, tanggal historis masa lalu, 1 proposal REJECTED -> uji baca/edit historis & retensi P3.3)
 *  - Event 201 (Akun B, draft, masa depan -> uji isolasi 404 terhadap Akun A)
 */
const path = require('node:path');
const { rm, lstat } = require('node:fs/promises');
const { databaseOptions, assertLocalTestHost } = require('../config/databaseOptions');
const mysql = require('mysql2/promise');
const bcrypt = require('bcryptjs');
require('dotenv').config({ path: path.join(__dirname, '../../.env') });

const {
  createTestClock,
  TEST_ACCOUNTS,
  materializeSyntheticMedia,
} = require('./modul1TestFixtures');

function assertSafeTestDbName(dbName) {
  if (typeof dbName !== 'string' || !/^[a-zA-Z0-9_]+_test$/.test(dbName)) {
    throw new Error(
      '[SAFETY BLOCK] Reset hanya boleh memakai identifier database uji yang aman dan berakhiran _test.'
    );
  }
}

async function assertSafeTestMediaDir(target, { lstatImpl = lstat } = {}) {
  const workspace = path.resolve(__dirname, '../../..');
  const resolved = path.resolve(target);
  const normalize = (value) => process.platform === 'win32' ? value.toLowerCase() : value;
  const defaultTarget = path.join(workspace, 'filepunyague/test_media');
  const dedicatedRoot = path.join(workspace, '.phase4-build/test-media');
  if (normalize(resolved) !== normalize(defaultTarget) &&
      !normalize(resolved).startsWith(normalize(dedicatedRoot + path.sep))) {
    throw new Error('Media reset hanya boleh menarget direktori fixture uji khusus.');
  }
  let cursor = workspace;
  for (const part of path.relative(workspace, resolved).split(path.sep)) {
    cursor = path.join(cursor, part);
    try { if ((await lstatImpl(cursor)).isSymbolicLink()) throw new Error('Media reset tidak boleh melewati symlink/junction.'); }
    catch (error) { if (error.code !== 'ENOENT') throw error; }
  }
  return resolved;
}

async function resetModul1TestDataset({
  dbName = process.env.TEST_DB_NAME || 'spontan_db_test',
  mediaRootDir = process.env.TEST_MEDIA_DIR ||
    path.resolve(__dirname, '../../../filepunyague/test_media'),
  clockRef = process.env.TEST_CLOCK || '2026-12-09',
  silent = false,
} = {}) {
  assertSafeTestDbName(dbName);
  assertLocalTestHost();
  mediaRootDir = await assertSafeTestMediaDir(mediaRootDir);

  const clock = createTestClock(clockRef);

  // 1. Bersihkan & buat ulang direktori media uji terisolasi
  await rm(mediaRootDir, { recursive: true, force: true });
  const media = await materializeSyntheticMedia(mediaRootDir);

  // 2. Bangun ulang schema & data deterministik pada database *_test
  const conn = await mysql.createConnection(databaseOptions(process.env, { includeDatabase: false }));
  try {
    await conn.query(
      `CREATE DATABASE IF NOT EXISTS \`${dbName}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;`
    );
    await conn.query(`USE \`${dbName}\`;`);

    await conn.query('SET FOREIGN_KEY_CHECKS = 0;');
    await conn.query('DROP TABLE IF EXISTS user_device_tokens;');
    await conn.query('DROP TABLE IF EXISTS proposals;');
    await conn.query('DROP TABLE IF EXISTS kebutuhan_sponsorship;');
    await conn.query('DROP TABLE IF EXISTS event_target_audiences;');
    await conn.query('DROP TABLE IF EXISTS event_poster_cleanup;');
    await conn.query('DROP TABLE IF EXISTS events;');
    await conn.query('DROP TABLE IF EXISTS users;');
    await conn.query('SET FOREIGN_KEY_CHECKS = 1;');

    await conn.query(`
      CREATE TABLE users (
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

    await conn.query(`
      CREATE TABLE events (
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

    await conn.query(`
      CREATE TABLE event_target_audiences (
        id INT AUTO_INCREMENT PRIMARY KEY,
        id_event INT NOT NULL,
        target_audience VARCHAR(50) NOT NULL,
        UNIQUE KEY unique_event_audience (id_event, target_audience),
        FOREIGN KEY (id_event) REFERENCES events(id_event) ON DELETE CASCADE
      ) ENGINE=InnoDB;
    `);

    await require('./migratePhase3')(conn);
    await require('./migratePhase4')(conn);
    await require('./migratePhase3Retention')(conn);
    await require('./migrateNotificationsFcm')(conn);

    await conn.query(`
      CREATE TABLE kebutuhan_sponsorship (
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

    await conn.query(`
      CREATE TABLE proposals (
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

    const hashA = await bcrypt.hash(TEST_ACCOUNTS.accountA.password, 10);
    const hashB = await bcrypt.hash(TEST_ACCOUNTS.accountB.password, 10);

    await conn.query(
      'INSERT INTO users (id_user, nama, email, nim, program_studi, password_hash) VALUES (?, ?, ?, ?, ?, ?), (?, ?, ?, ?, ?, ?)',
      [
        TEST_ACCOUNTS.accountA.id_user,
        TEST_ACCOUNTS.accountA.nama,
        TEST_ACCOUNTS.accountA.email,
        TEST_ACCOUNTS.accountA.nim,
        TEST_ACCOUNTS.accountA.program_studi,
        hashA,
        TEST_ACCOUNTS.accountB.id_user,
        TEST_ACCOUNTS.accountB.nama,
        TEST_ACCOUNTS.accountB.email,
        TEST_ACCOUNTS.accountB.nim,
        TEST_ACCOUNTS.accountB.program_studi,
        hashB,
      ]
    );

    const eventsSeed = [
      [
        101,
        1,
        'Workshop Cloud Native Kampus Unand',
        'Pelatihan intensif arsitektur cloud dan containerization bagi mahasiswa Fakultas Teknologi Informasi.',
        clock.offsetDays(14),
        clock.offsetDays(15),
        'Gedung FTI Universitas Andalas',
        'Seminar',
        80,
        null,
        'draft',
      ],
      [
        102,
        1,
        'Kompetisi Inovasi Digital Mahasiswa',
        'Kompetisi pengembangan solusi teknologi terapan tingkat nasional antar perguruan tinggi.',
        clock.offsetDays(20),
        clock.offsetDays(22),
        'Auditorium Universitas Andalas',
        'Kompetisi',
        150,
        null,
        'draft',
      ],
      [
        103,
        1,
        'Seminar Nasional Keamanan Siber 2026',
        'Seminar edukasi literasi keamanan informasi bersama praktisi industri dan komunitas kampus.',
        clock.offsetDays(30),
        clock.offsetDays(30),
        'Convention Hall Universitas Andalas',
        'Seminar',
        300,
        media.references.posterPng,
        'aktif',
      ],
      [
        104,
        1,
        'Pekan Kreativitas Mahasiswa Riset Terapan',
        'Kegiatan pameran hasil riset terapan dan karya inovasi mahasiswa lintas departemen.',
        clock.offsetDays(-15),
        clock.offsetDays(-14),
        ' Aula PKM Universitas Andalas',
        'PKM',
        120,
        null,
        'selesai',
      ],
      [
        201,
        2,
        'Musyawarah Kerja Organisasi Mahasiswa',
        'Kegiatan perencanaan program kerja tahunan pengurus himpunan mahasiswa tingkat fakultas.',
        clock.offsetDays(18),
        clock.offsetDays(19),
        'Ruang Sidang Dekanat Lt. 2',
        'Kegiatan Organisasi',
        45,
        media.references.posterJpg,
        'draft',
      ],
    ];

    await conn.query(
      `INSERT INTO events
       (id_event, id_pembuat, judul, deskripsi, tanggal_mulai, tanggal_selesai, lokasi, kategori, estimasi_peserta, poster_event, status)
       VALUES ?`,
      [eventsSeed]
    );

    const audiencesSeed = [
      [101, 'Mahasiswa'],
      [102, 'Mahasiswa'],
      [102, 'Pelajar (SMA/SMK)'],
      [103, 'Mahasiswa'],
      [103, 'Masyarakat Umum'],
      [104, 'Mahasiswa'],
      [201, 'Mahasiswa'],
    ];
    await conn.query(
      'INSERT INTO event_target_audiences (id_event, target_audience) VALUES ?',
      [audiencesSeed]
    );

    await conn.query(
      `INSERT INTO kebutuhan_sponsorship
       (id_kebutuhan, id_event, jenis_kebutuhan, deskripsi, nilai_estimasi, satuan_keterangan, status)
       VALUES ?`,
      [
        [
          [501, 102, 'Dana', 'Dukungan dana hadiah utama kompetisi inovasi digital', 2500000, 'Rupiah', 'Terbuka'],
          [502, 103, 'Media Partner', 'Publikasi poster dan liputan acara seminar nasional', 0, 'Paket Publikasi', 'Terpenuhi'],
        ],
      ]
    );

    await conn.query(
      `INSERT INTO proposals
       (id_proposal, id_event, id_sponsor, sponsor_name, event_name, jenis_kebutuhan, id_pengirim, isi_proposal, file_dokumen, status, catatan_sponsor, tanggal_kirim)
       VALUES ?`,
      [
        [
          [
            901,
            102,
            'SP001',
            'PT Telkomsel Regional Sumbagteng',
            'Kompetisi Inovasi Digital Mahasiswa',
            'Dana',
            1,
            'Pengajuan dukungan sponsorship dana pembinaan dan hadiah utama kompetisi inovasi digital mahasiswa.',
            media.references.proposalPendingPdf,
            'pending',
            null,
            `${clock.today} 09:00:00`,
          ],
          [
            902,
            103,
            'SP002',
            'Bank Nagari Sumatera Barat',
            'Seminar Nasional Keamanan Siber 2026',
            'Media Partner',
            1,
            'Permohonan kerja sama dukungan penyelenggaraan seminar nasional keamanan siber bagi mahasiswa.',
            media.references.proposalAcceptedPdf,
            'accepted',
            'Disetujui sebagai sponsor pendukung kegiatan seminar nasional.',
            `${clock.today} 08:30:00`,
          ],
          [
            903,
            104,
            'SP003',
            'PT Semen Padang',
            'Pekan Kreativitas Mahasiswa Riset Terapan',
            'Barang',
            1,
            'Pengajuan kemitraan perlengkapan pameran pekan kreativitas mahasiswa riset terapan kampus.',
            null,
            'rejected',
            'Kuota sponsorship periode berjalan telah terpenuhi.',
            `${clock.offsetDays(-25)} 10:00:00`,
          ],
        ],
      ]
    );

    const summary = {
      database: dbName,
      clock: clock.today,
      mediaRootDir,
      posterDir: media.posterDir,
      proposalDir: media.proposalDir,
      seeded: {
        users: 2,
        events: eventsSeed.length,
        audiences: audiencesSeed.length,
        kebutuhan_sponsorship: 2,
        proposals: 3,
      },
    };

    if (!silent) {
      console.log('[ResetTestDB] Dataset uji terisolasi siap digunakan:');
      console.log(JSON.stringify(summary, null, 2));
    }
    return summary;
  } finally {
    await conn.end();
  }
}

if (require.main === module) {
  resetModul1TestDataset().catch((err) => {
    console.error(err.message);
    process.exit(1);
  });
}

module.exports = {
  assertSafeTestDbName,
  assertSafeTestMediaDir,
  resetModul1TestDataset,
};
