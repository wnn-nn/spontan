/**
 * Smoke & Contract Verification Phase 1 (Uji T1.1 & T1.3 — Integrasi Nyata)
 *
 * Mode Bukti: API EXPRESS NYATA + MYSQL 8.4.3 TERISOLASI (`spontan_db_test`) + MEDIA TERISOLASI.
 *  - TIDAK memodifikasi `spontan_db` (hanya melakukan pemeriksaan baca-saja `SHOW TABLES`
 *    untuk memastikan database dev bersama tidak tersentuh).
 *  - Menjalankan `src/server.js` pada port uji terisolasi (default `5059`) dengan
 *    `DB_NAME=spontan_db_test` dan folder media `filepunyague/test_media/`.
 *  - Pada akhir pengujian, server uji dihentikan dan `spontan_db_test` di-reset kembali.
 */
const { spawn } = require('node:child_process');
const net = require('node:net');
const path = require('node:path');
const mysql = require('mysql2/promise');
const { databaseOptions, assertLocalTestHost } = require('../config/databaseOptions');
require('dotenv').config({ path: path.join(__dirname, '../../.env') });

const {
  createTestClock,
  TEST_ACCOUNTS,
  createValidEventPayload,
  createSyntheticPngBuffer,
  createCorruptImageBuffer,
  createOversizedPosterBuffer,
} = require('./modul1TestFixtures');
const { resetModul1TestDataset } = require('./resetModul1TestDataset');

let TEST_PORT = Number(process.env.SMOKE_TEST_PORT || 0);
const TEST_DB = process.env.TEST_DB_NAME || 'spontan_db_test';
const MEDIA_ROOT = path.resolve(__dirname, '../../../filepunyague/test_media');

async function waitForHealth(baseUrl, timeoutMs = 8000, child) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (child && child.exitCode !== null) throw new Error('Server smoke berhenti sebelum siap.');
    try {
      const res = await fetch(`${baseUrl}/api/health`);
      if (res.status === 200) return await res.json();
    } catch (_) {
      // tunggu server siap
    }
    await new Promise((r) => setTimeout(r, 150));
  }
  throw new Error(`Server uji tidak merespons di ${baseUrl}/api/health dalam ${timeoutMs}ms`);
}

async function inspectDbCounts(dbName) {
  const conn = await mysql.createConnection({
    ...databaseOptions(),
    database: dbName,
  });
  try {
    const [[ver]] = await conn.query('SELECT VERSION() AS version');
    const [tables] = await conn.query('SHOW TABLES');
    const tableNames = tables.map((row) => Object.values(row)[0]).sort();
    const counts = {};
    for (const t of tableNames) {
      const [[c]] = await conn.query(`SELECT COUNT(*) AS total FROM \`${t}\``);
      counts[t] = c.total;
    }
    return { mysqlVersion: ver.version, tableNames, counts };
  } finally {
    await conn.end();
  }
}

async function main() {
  assertLocalTestHost();
  const portProbe = net.createServer();
  await new Promise((resolve, reject) => {
    portProbe.once('error', reject);
    portProbe.listen(TEST_PORT, '127.0.0.1', resolve);
  });
  TEST_PORT = portProbe.address().port;
  await new Promise((resolve) => portProbe.close(resolve));
  const clock = createTestClock(process.env.TEST_CLOCK || '2026-12-09');
  const devDbName = process.env.DB_NAME || 'spontan_db';

  console.log('=========================================================================');
  console.log(' SMOKE & VERIFIKASI INTEGRASI NYATA PHASE 1 (T1.1 & T1.3)');
  console.log(` Mode Bukti : EXPRESS NYATA (port ${TEST_PORT}) + MYSQL (${TEST_DB})`);
  console.log('=========================================================================\n');

  let passed = 0;
  let failed = 0;
  let total = 0;

  function record(name, condition, detail = '') {
    total++;
    if (condition) {
      passed++;
      console.log(`[PASS] ${name}`);
    } else {
      failed++;
      console.error(`[FAIL] ${name} -> ${detail}`);
    }
  }

  // 1. Snapshot baca-saja database dev utama sebelum tes (untuk bukti tidak tersentuh)
  const devBefore = await inspectDbCounts(devDbName);
  const expectedTables = [
    'event_poster_cleanup',
    'event_target_audiences',
    'events',
    'kebutuhan_sponsorship',
    'proposals',
    'users',
  ];
  record(
    `[Schema Dev Read-Only] MySQL ${devBefore.mysqlVersion} pada \`${devDbName}\` memuat tabel kontrak kandidat`,
    expectedTables.every((name) => devBefore.tableNames.includes(name)),
    JSON.stringify(devBefore)
  );

  // 2. Reset database uji terisolasi spontan_db_test
  const resetInfo = await resetModul1TestDataset({
    dbName: TEST_DB,
    mediaRootDir: MEDIA_ROOT,
    clockRef: clock.today,
    silent: true,
  });
  const expectedTestTables = [...expectedTables, 'user_device_tokens'].sort();
  const testSchema = await inspectDbCounts(TEST_DB);
  record(
    `[Schema Test Isolated] \`${TEST_DB}\` siap dengan 7 tabel & seed deterministik (2 user, 5 event, 3 proposal)`,
    JSON.stringify(testSchema.tableNames) === JSON.stringify(expectedTestTables) &&
      testSchema.counts.users === 2 &&
      testSchema.counts.events === 5 &&
      testSchema.counts.proposals === 3,
    JSON.stringify(testSchema)
  );

  // 3. Jalankan server Express nyata dengan env terisolasi
  const serverPath = path.join(__dirname, '../server.js');
  const child = spawn(process.execPath, [serverPath], {
    cwd: path.join(__dirname, '../..'),
    env: {
      ...process.env,
      APP_ENV: 'test',
      ENABLE_DEV_SEED: 'false',
      PORT: String(TEST_PORT),
      DB_NAME: TEST_DB,
      EVENT_POSTER_DIR: resetInfo.posterDir,
      PROPOSAL_DOC_DIR: resetInfo.proposalDir,
    },
    stdio: ['ignore', 'pipe', 'pipe'],
  });

  const baseUrl = `http://127.0.0.1:${TEST_PORT}`;

  try {
    // 4. Health & Reference Data
    const health = await waitForHealth(baseUrl, 8000, child);
    record(
      '[Health API] GET /api/health mengembalikan status ok (200)',
      health.status === 'ok',
      JSON.stringify(health)
    );

    const refRes = await fetch(`${baseUrl}/api/reference-data`);
    const refBody = await refRes.json();
    const refData = refBody.data || refBody;
    record(
      '[Reference API] GET /api/reference-data memuat 5 kategori & 4 target audiens baku (200)',
      refRes.status === 200 &&
        refData.categories?.length === 5 &&
        refData.targetAudiences?.length === 4,
      JSON.stringify(refBody)
    );

    // 5. Login Akun A & Akun B, GET /api/auth/me, penolakan token invalid (401), & duplikasi email (409)
    const loginARes = await fetch(`${baseUrl}/api/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: TEST_ACCOUNTS.accountA.email,
        password: TEST_ACCOUNTS.accountA.password,
      }),
    });
    const loginABody = await loginARes.json();
    const tokenA = loginABody.token;

    const loginBRes = await fetch(`${baseUrl}/api/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: TEST_ACCOUNTS.accountB.email,
        password: TEST_ACCOUNTS.accountB.password,
      }),
    });
    const loginBBody = await loginBRes.json();
    const tokenB = loginBBody.token;

    record(
      '[Auth API] Login pasangan Akun A & Akun B menerbitkan JWT terpisah (200)',
      loginARes.status === 200 &&
        loginBRes.status === 200 &&
        Boolean(tokenA) &&
        Boolean(tokenB) &&
        tokenA !== tokenB,
      'Gagal memperoleh token A/B'
    );

    const meARes = await fetch(`${baseUrl}/api/auth/me`, {
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    const meABody = await meARes.json();
    record(
      '[Auth API] GET /api/auth/me mengembalikan identitas Akun A yang sah (200)',
      meARes.status === 200 && meABody.user?.email === TEST_ACCOUNTS.accountA.email,
      JSON.stringify(meABody)
    );

    const unauthRes = await fetch(`${baseUrl}/api/events`, {
      headers: { Authorization: 'Bearer token.palsu.invalid' },
    });
    record(
      '[Auth Guard] Endpoint terproteksi menolak JWT tidak valid dengan 401',
      unauthRes.status === 401,
      `Status aktual: ${unauthRes.status}`
    );

    const dupRegRes = await fetch(`${baseUrl}/api/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        nama: 'Duplikat Akun A',
        email: TEST_ACCOUNTS.accountA.email.toUpperCase(),
        password: 'password123',
      }),
    });
    record(
      '[Auth API] Register email duplikat (case-insensitive) ditolak 409',
      dupRegRes.status === 409,
      `Status aktual: ${dupRegRes.status}`
    );

    // 6. Unggah Event baru dengan poster PNG sintetis via multipart/form-data + verifikasi akses statis
    const validPayload = createValidEventPayload(clock, { poster_event: '' });
    const form = new FormData();
    form.append('judul', validPayload.judul);
    form.append('deskripsi', validPayload.deskripsi);
    form.append('kategori', validPayload.kategori);
    form.append('target_audiences', JSON.stringify(validPayload.target_audiences));
    form.append('tanggal_mulai', validPayload.tanggal_mulai);
    form.append('tanggal_selesai', validPayload.tanggal_selesai);
    form.append('lokasi', validPayload.lokasi);
    form.append('estimasi_peserta', String(validPayload.estimasi_peserta));
    form.append('poster_file', new Blob([createSyntheticPngBuffer()]), 'smoke-poster.png');

    const createRes = await fetch(`${baseUrl}/api/events`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${tokenA}` },
      body: form,
    });
    const createBody = await createRes.json();
    const createdPosterRef = createBody.data?.poster_event;
    record(
      '[Events API + Media] POST /api/events multipart menyimpan event draft & poster PNG ke direktori uji (201)',
      createRes.status === 201 &&
        createBody.data?.status === 'draft' &&
        typeof createdPosterRef === 'string' &&
        createdPosterRef.startsWith('event-posters/'),
      JSON.stringify(createBody)
    );

    if (createdPosterRef) {
      const staticRes = await fetch(`${baseUrl}/api/${createdPosterRef}`);
      record(
        '[Poster Static] GET /api/event-posters/<file> menyajikan gambar dengan header X-Content-Type-Options: nosniff (200)',
        staticRes.status === 200 &&
          staticRes.headers.get('x-content-type-options') === 'nosniff',
        `Status: ${staticRes.status}`
      );
    }

    // Penolakan gambar rusak (400) & > 5 MB (413) pada route nyata
    const badImgForm = new FormData();
    badImgForm.append('judul', validPayload.judul);
    badImgForm.append('deskripsi', validPayload.deskripsi);
    badImgForm.append('kategori', validPayload.kategori);
    badImgForm.append('target_audiences', JSON.stringify(validPayload.target_audiences));
    badImgForm.append('tanggal_mulai', validPayload.tanggal_mulai);
    badImgForm.append('tanggal_selesai', validPayload.tanggal_selesai);
    badImgForm.append('lokasi', validPayload.lokasi);
    badImgForm.append('estimasi_peserta', '50');
    badImgForm.append('poster_file', new Blob([createCorruptImageBuffer()]), 'rusak.png');
    const badImgRes = await fetch(`${baseUrl}/api/events`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${tokenA}` },
      body: badImgForm,
    });
    record(
      '[Events API] POST /api/events menolak file gambar rusak dengan 400',
      badImgRes.status === 400,
      `Status: ${badImgRes.status}`
    );

    const hugeImgForm = new FormData();
    hugeImgForm.append('judul', validPayload.judul);
    hugeImgForm.append('deskripsi', validPayload.deskripsi);
    hugeImgForm.append('kategori', validPayload.kategori);
    hugeImgForm.append('target_audiences', JSON.stringify(validPayload.target_audiences));
    hugeImgForm.append('tanggal_mulai', validPayload.tanggal_mulai);
    hugeImgForm.append('tanggal_selesai', validPayload.tanggal_selesai);
    hugeImgForm.append('lokasi', validPayload.lokasi);
    hugeImgForm.append('estimasi_peserta', '50');
    hugeImgForm.append('poster_file', new Blob([createOversizedPosterBuffer()]), 'besar.png');
    const hugeImgRes = await fetch(`${baseUrl}/api/events`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${tokenA}` },
      body: hugeImgForm,
    });
    record(
      '[Events API] POST /api/events menolak poster > 5 MB dengan 413',
      hugeImgRes.status === 413,
      `Status: ${hugeImgRes.status}`
    );

    // 7. Isolasi Kepemilikan Lintas Akun (Akun A mengakses Event 201 milik Akun B -> 404)
    const crossGet = await fetch(`${baseUrl}/api/events/201`, {
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    const crossPut = await fetch(`${baseUrl}/api/events/201`, {
      method: 'PUT',
      headers: {
        Authorization: `Bearer ${tokenA}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ lokasi: 'Lokasi Bajakan' }),
    });
    const crossDel = await fetch(`${baseUrl}/api/events/201`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    record(
      '[Ownership Isolation] Akun A ditolak (404) saat GET/PUT/DELETE event milik Akun B',
      crossGet.status === 404 && crossPut.status === 404 && crossDel.status === 404,
      `GET=${crossGet.status}, PUT=${crossPut.status}, DELETE=${crossDel.status}`
    );

    // 8. Edit Metadata Event Historis (Event 104 memiliki tanggal lampau & proposal rejected -> 200)
    const histPut = await fetch(`${baseUrl}/api/events/104`, {
      method: 'PUT',
      headers: {
        Authorization: `Bearer ${tokenA}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ lokasi: 'Aula PKM Universitas Andalas (Terverifikasi)' }),
    });
    const histBody = await histPut.json();
    record(
      '[Historical Event Edit] PUT /api/events/104 memperbarui lokasi event historis sambil menjaga jadwal & audiens (200)',
      histPut.status === 200 &&
        histBody.data?.lokasi === 'Aula PKM Universitas Andalas (Terverifikasi)' &&
        histBody.data?.tanggal_mulai === clock.offsetDays(-15) &&
        histBody.data?.target_audiences?.includes('Mahasiswa'),
      JSON.stringify(histBody)
    );

    // 9. Guard Proposal Sinkron Modul 2 Dhyva (pending vs accepted vs tanpa proposal)
    const editAccepted = await fetch(`${baseUrl}/api/events/103`, {
      method: 'PUT',
      headers: {
        Authorization: `Bearer ${tokenA}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ lokasi: 'Gedung Baru' }),
    });
    const delAccepted = await fetch(`${baseUrl}/api/events/103`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    record(
      '[Proposal Guard] Event 103 dengan proposal ACCEPTED memblokir PUT (403) dan DELETE (403)',
      editAccepted.status === 403 && delAccepted.status === 403,
      `PUT=${editAccepted.status}, DELETE=${delAccepted.status}`
    );

    const editPending = await fetch(`${baseUrl}/api/events/102`, {
      method: 'PUT',
      headers: {
        Authorization: `Bearer ${tokenA}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ estimasi_peserta: 180 }),
    });
    const delPending = await fetch(`${baseUrl}/api/events/102`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    record(
      '[Proposal Guard] Event 102 dengan proposal PENDING mengizinkan PUT (200) namun memblokir DELETE (403)',
      editPending.status === 200 && delPending.status === 403,
      `PUT=${editPending.status}, DELETE=${delPending.status}`
    );

    const delClean = await fetch(`${baseUrl}/api/events/101`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    record(
      '[Delete Event] Event 101 tanpa proposal aktif berhasil dihapus oleh pemilik (200)',
      delClean.status === 200,
      `DELETE=${delClean.status}`
    );
  } finally {
    child.kill();
    await new Promise((resolve) => {
      child.once('exit', resolve);
      setTimeout(resolve, 1000);
    });
    // Kembalikan dataset uji ke state awal yang bersih untuk pemakaian berikutnya
    await resetModul1TestDataset({
      dbName: TEST_DB,
      mediaRootDir: MEDIA_ROOT,
      clockRef: clock.today,
      silent: true,
    });
  }

  // 10. Verifikasi database dev utama sama sekali tidak berubah
  const devAfter = await inspectDbCounts(devDbName);
  record(
    `[Dev DB Integrity] Jumlah baris pada \`${devDbName}\` tidak berubah sedikit pun selama smoke test`,
    JSON.stringify(devBefore.counts) === JSON.stringify(devAfter.counts),
    `Sebelum=${JSON.stringify(devBefore.counts)}, Sesudah=${JSON.stringify(devAfter.counts)}`
  );

  console.log('\n-------------------------------------------------------------------------');
  console.log(
    `Ringkasan Smoke Integrasi Nyata: ${passed}/${total} Lulus, ${failed} Gagal ` +
      `(Target DB Uji: ${TEST_DB}, Dev DB \`${devDbName}\` Aman)`
  );
  console.log('-------------------------------------------------------------------------');

  process.exit(failed === 0 && passed === total ? 0 : 1);
}

if (require.main === module) {
  main().catch((err) => {
    console.error('Fatal error saat menjalankan smokePhase1Baseline:', err);
    process.exit(1);
  });
}
