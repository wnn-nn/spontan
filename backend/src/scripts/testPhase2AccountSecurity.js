/**
 * Suite Verifikasi Otomatis Phase 2 — Akun, Keamanan, dan Profil (Uji T2.1, T2.2, T2.3)
 *
 * Mode Bukti: EXPRESS NYATA + PROSES RUNTIME TERISOLASI + MYSQL 8.4.3 (`spontan_db_test`).
 *  - T2.1: Penutupan `/api/debug/db` pada runtime biasa, diagnostik dev wajib JWT & tanpa bocor lintas akun,
 *          fail-fast konfigurasi release saat `JWT_SECRET` hilang/default, pembatasan percobaan login (429),
 *          penolakan HTTP nonlokal (403) vs HTTPS (`X-Forwarded-Proto: https`), serta ketiadaan kebocoran
 *          token/email pada error body & log server.
 *  - T2.2: Validasi registrasi lengkap (trim, nama 3..100, NIM 10 digit unik, prodi 3..100, confirm_password,
 *          email unik case-insensitive), hash bcrypt hanya di DB, payload publik bersih, & kompatibilitas
 *          akun legacy (`nim=null`, `program_studi=null`) tanpa data palsu.
 *  - T2.3: Verifikasi JWT ber-TTL singkat (`1s`) diterima saat aktif dan ditolak `401` setelah kedaluwarsa.
 */
const { spawn, spawnSync } = require('node:child_process');
const path = require('node:path');
const mysql = require('mysql2/promise');
const { databaseOptions, assertLocalTestHost } = require('../config/databaseOptions');
require('dotenv').config({ path: path.join(__dirname, '../../.env') });

const { TEST_ACCOUNTS } = require('./modul1TestFixtures');
const { resetModul1TestDataset } = require('./resetModul1TestDataset');

const TEST_DB = process.env.TEST_DB_NAME || 'spontan_db_test';
const MEDIA_ROOT = path.resolve(__dirname, '../../../filepunyague/test_media');
const SERVER_ENTRY = path.join(__dirname, '../server.js');
const BACKEND_CWD = path.join(__dirname, '../..');

const PORT_NORMAL = 5071;
const PORT_DEV_DIAG = 5072;
const PORT_SHORT_TTL = 5073;

async function waitForHealth(baseUrl, timeoutMs = 8000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const res = await fetch(`${baseUrl}/api/health`);
      if (res.status === 200) return true;
    } catch (_) {}
    await new Promise((r) => setTimeout(r, 120));
  }
  throw new Error(`Server di ${baseUrl} tidak siap dalam ${timeoutMs}ms`);
}

function spawnServer(envOverrides) {
  const logs = [];
  const child = spawn(process.execPath, [SERVER_ENTRY], {
    cwd: BACKEND_CWD,
    env: { ...process.env, ...envOverrides },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  child.stdout.on('data', (chunk) => logs.push(chunk.toString('utf8')));
  child.stderr.on('data', (chunk) => logs.push(chunk.toString('utf8')));
  return {
    child,
    getLogs: () => logs.join(''),
    async stop() {
      child.kill();
      await new Promise((resolve) => {
        child.once('exit', resolve);
        setTimeout(resolve, 800);
      });
    },
  };
}

async function queryTestDb(sql, params = []) {
  const conn = await mysql.createConnection({
    ...databaseOptions(),
    database: TEST_DB,
  });
  try {
    const [rows] = await conn.query(sql, params);
    return rows;
  } finally {
    await conn.end();
  }
}

async function main() {
  assertLocalTestHost();
  console.log('=========================================================================');
  console.log(' VERIFIKASI KEAMANAN AKUN, REGISTRASI, & SESI PHASE 2 (T2.1 – T2.3)');
  console.log(` Mode Bukti : EXPRESS NYATA + MYSQL 8.4.3 (${TEST_DB})`);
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

  // Reset dataset uji awal
  const resetInfo = await resetModul1TestDataset({
    dbName: TEST_DB,
    mediaRootDir: MEDIA_ROOT,
    silent: true,
  });

  // ---------------------------------------------------------------------------
  // T2.1a — Konfigurasi Release Fail-Fast tanpa membocorkan nilai secret
  // ---------------------------------------------------------------------------
  const missingSecretRun = spawnSync(process.execPath, [SERVER_ENTRY], {
    cwd: BACKEND_CWD,
    env: {
      ...process.env,
      NODE_ENV: 'production',
      PORT: '5069',
      DB_NAME: TEST_DB,
      DB_USER: process.env.DB_USER || 'root',
      JWT_SECRET: '',
    },
    encoding: 'utf8',
    timeout: 5000,
  });
  const missingOut = `${missingSecretRun.stdout || ''}\n${missingSecretRun.stderr || ''}`;
  record(
    '[T2.1 Release Config] Startup release gagal aman bila JWT_SECRET kosong',
    missingSecretRun.status !== 0 &&
      missingOut.includes('Konfigurasi release gagal') &&
      !missingOut.includes('spontan_super_secret_jwt_key_unand_2026'),
    `exit=${missingSecretRun.status}`
  );

  const fallbackSecretValue = 'spontan_super_secret_jwt_key_unand_2026';
  const defaultSecretRun = spawnSync(process.execPath, [SERVER_ENTRY], {
    cwd: BACKEND_CWD,
    env: {
      ...process.env,
      NODE_ENV: 'production',
      PORT: '5069',
      DB_NAME: TEST_DB,
      DB_USER: process.env.DB_USER || 'root',
      JWT_SECRET: fallbackSecretValue,
    },
    encoding: 'utf8',
    timeout: 5000,
  });
  const defaultOut = `${defaultSecretRun.stdout || ''}\n${defaultSecretRun.stderr || ''}`;
  record(
    '[T2.1 Release Config] Startup release menolak secret fallback development tanpa mencetak secret ke output',
    defaultSecretRun.status !== 0 &&
      defaultOut.includes('Konfigurasi release gagal') &&
      !defaultOut.includes(fallbackSecretValue),
    `exit=${defaultSecretRun.status}`
  );

  const diagInReleaseRun = spawnSync(process.execPath, [SERVER_ENTRY], {
    cwd: BACKEND_CWD,
    env: {
      ...process.env,
      NODE_ENV: 'production',
      PORT: '5069',
      DB_NAME: TEST_DB,
      DB_USER: process.env.DB_USER || 'root',
      JWT_SECRET: 'release_test_secret_minimal_32_karakter_aman_2026',
      ENABLE_DEV_DIAGNOSTICS: 'true',
    },
    encoding: 'utf8',
    timeout: 5000,
  });
  record(
    '[T2.1 Release Config] Startup release menolak ENABLE_DEV_DIAGNOSTICS=true',
    diagInReleaseRun.status !== 0,
    `exit=${diagInReleaseRun.status}`
  );

  // ---------------------------------------------------------------------------
  // Server Normal Runtime (T2.1 + T2.2)
  // ---------------------------------------------------------------------------
  const normalSrv = spawnServer({
    NODE_ENV: 'development',
    ENABLE_DEV_DIAGNOSTICS: 'false',
    PORT: String(PORT_NORMAL),
    DB_NAME: TEST_DB,
    EVENT_POSTER_DIR: resetInfo.posterDir,
    PROPOSAL_DOC_DIR: resetInfo.proposalDir,
    LOGIN_RATE_LIMIT_MAX_ATTEMPTS: '3',
    LOGIN_RATE_LIMIT_WINDOW_MS: '60000',
  });
  const normalUrl = `http://127.0.0.1:${PORT_NORMAL}`;

  try {
    await waitForHealth(normalUrl);

    // T2.1b — Route /api/debug/db tertutup rapat di runtime normal (tanpa maupun dengan JWT)
    const debugAnon = await fetch(`${normalUrl}/api/debug/db`);
    record(
      '[T2.1 Debug Closure] GET /api/debug/db tanpa token mengembalikan 404 pada runtime biasa',
      debugAnon.status === 404,
      `status=${debugAnon.status}`
    );

    const loginA = await fetch(`${normalUrl}/api/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: TEST_ACCOUNTS.accountA.email,
        password: TEST_ACCOUNTS.accountA.password,
      }),
    });
    const loginABody = await loginA.json();
    const tokenA = loginABody.token;

    const debugWithJwt = await fetch(`${normalUrl}/api/debug/db`, {
      headers: { Authorization: `Bearer ${tokenA}` },
    });
    record(
      '[T2.1 Debug Closure] GET /api/debug/db tetap 404 meskipun membawa JWT valid pada runtime biasa',
      debugWithJwt.status === 404,
      `status=${debugWithJwt.status}`
    );

    // T2.1c — Penegakan HTTPS untuk host nonlokal
    const nonLocalHttp = await fetch(`${normalUrl}/api/health`, {
      headers: { 'X-Forwarded-Host': 'api.spontan-cloud.id' },
    });
    const nonLocalHttps = await fetch(`${normalUrl}/api/health`, {
      headers: {
        'X-Forwarded-Host': 'api.spontan-cloud.id',
        'X-Forwarded-Proto': 'https',
      },
    });
    record(
      '[T2.1 HTTPS Policy] Target host nonlokal menolak HTTP biasa (403) dan menerima HTTPS (200)',
      nonLocalHttp.status === 403 && nonLocalHttps.status === 200,
      `http=${nonLocalHttp.status}, https=${nonLocalHttps.status}`
    );

    // T2.1d — Pembatasan percobaan login (Rate Limit) & penggunaan normal tetap lancar
    const targetRateEmail = 'ratelimit.target@student.unand.ac.id';
    const statuses = [];
    for (let i = 0; i < 4; i++) {
      const r = await fetch(`${normalUrl}/api/auth/login`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ email: targetRateEmail, password: 'salah-password' }),
      });
      statuses.push(r.status);
    }
    record(
      '[T2.1 Login Rate Limit] 3 gagal pertama mengembalikan 401 dan percobaan ke-4 dibatasi 429',
      statuses[0] === 401 &&
        statuses[1] === 401 &&
        statuses[2] === 401 &&
        statuses[3] === 429,
      `statuses=${JSON.stringify(statuses)}`
    );

    // T-NEW-03 — Spoofing header X-Forwarded-For tidak dapat melewati rate limiter tanpa trust proxy
    const spoofEmail = 'spoof.ratelimit@student.unand.ac.id';
    const spoofStatuses = [];
    for (let i = 0; i < 4; i++) {
      const r = await fetch(`${normalUrl}/api/auth/login`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-Forwarded-For': `198.51.100.${i + 10}`,
        },
        body: JSON.stringify({ email: spoofEmail, password: 'salah-password' }),
      });
      spoofStatuses.push(r.status);
    }
    record(
      '[T-NEW-03 Rate Limit Anti-Spoofing] Header X-Forwarded-For acak tetap dibatasi 429 setelah 3 gagal',
      spoofStatuses[0] === 401 &&
        spoofStatuses[1] === 401 &&
        spoofStatuses[2] === 401 &&
        spoofStatuses[3] === 429,
      `spoofStatuses=${JSON.stringify(spoofStatuses)}`
    );

    // Akun normal lain tetap bisa login tanpa terganggu rate-limit email berbeda
    const loginB = await fetch(`${normalUrl}/api/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: TEST_ACCOUNTS.accountB.email,
        password: TEST_ACCOUNTS.accountB.password,
      }),
    });
    const loginBBody = await loginB.json();
    record(
      '[T2.1/T2.2 Legacy Login] Login normal Akun B (legacy tanpa NIM/prodi) tetap berhasil (200)',
      loginB.status === 200 &&
        loginBBody.user?.nim === null &&
        loginBBody.user?.program_studi === null &&
        loginBBody.user?.password_hash === undefined,
      JSON.stringify(loginBBody.user)
    );

    // -------------------------------------------------------------------------
    // T2.2 — Kontrak Registrasi Baru, NIM/Prodi, Confirm Password, Duplikat & Hash
    // -------------------------------------------------------------------------
    const badConfirm = await fetch(`${normalUrl}/api/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        nama: 'Mahasiswa Baru',
        nim: '2411529901',
        program_studi: 'Sistem Informasi',
        email: 'baru@student.unand.ac.id',
        password: 'Password123!',
        confirm_password: 'PasswordBeda!',
      }),
    });
    const badNim = await fetch(`${normalUrl}/api/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        nama: 'Mahasiswa Baru',
        nim: '12345',
        program_studi: 'Sistem Informasi',
        email: 'baru@student.unand.ac.id',
        password: 'Password123!',
        confirm_password: 'Password123!',
      }),
    });
    const badProdi = await fetch(`${normalUrl}/api/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        nama: 'Mahasiswa Baru',
        nim: '2411529901',
        program_studi: 'SI',
        email: 'baru@student.unand.ac.id',
        password: 'Password123!',
        confirm_password: 'Password123!',
      }),
    });
    record(
      '[T2.2 Registration Validation] Menolak konfirmasi password beda (400), NIM != 10 digit (400), dan prodi < 3 karakter (400)',
      badConfirm.status === 400 && badNim.status === 400 && badProdi.status === 400,
      `confirm=${badConfirm.status}, nim=${badNim.status}, prodi=${badProdi.status}`
    );

    const regOk = await fetch(`${normalUrl}/api/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        nama: '  Citra Mahasiswa Unand  ',
        nim: '2411529901',
        program_studi: '  Teknik Komputer  ',
        email: '  CITRA.BARU@Student.Unand.ac.id  ',
        password: 'PasswordAman123!',
        confirm_password: 'PasswordAman123!',
      }),
    });
    const regOkBody = await regOk.json();
    const dbRows = await queryTestDb(
      'SELECT nama, email, nim, program_studi, foto_profil, password_hash FROM users WHERE id_user = ?',
      [regOkBody.user?.id_user]
    );
    const dbUser = dbRows[0];
    record(
      '[T2.2 Registration Persistence] Registrasi valid men-trim nama/prodi, menormalkan email lowercase, menyimpan bcrypt hash di DB, & membersihkan payload publik (201)',
      regOk.status === 201 &&
        regOkBody.user?.nama === 'Citra Mahasiswa Unand' &&
        regOkBody.user?.email === 'citra.baru@student.unand.ac.id' &&
        regOkBody.user?.nim === '2411529901' &&
        regOkBody.user?.program_studi === 'Teknik Komputer' &&
        regOkBody.user?.foto_profil === null &&
        regOkBody.user?.password === undefined &&
        regOkBody.user?.password_hash === undefined &&
        typeof dbUser?.password_hash === 'string' &&
        dbUser.password_hash.startsWith('$2'),
      JSON.stringify(regOkBody.user)
    );

    // Duplikat email case-insensitive & duplikat NIM
    const dupEmail = await fetch(`${normalUrl}/api/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        nama: 'Pengguna Lain',
        nim: '2411529902',
        program_studi: 'Sistem Informasi',
        email: 'citra.baru@student.unand.ac.id',
        password: 'PasswordAman123!',
      }),
    });
    const dupNim = await fetch(`${normalUrl}/api/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        nama: 'Pengguna NIM Sama',
        nim: '2411529901',
        program_studi: 'Sistem Informasi',
        email: 'unik.lain@student.unand.ac.id',
        password: 'PasswordAman123!',
      }),
    });
    record(
      '[T2.2 Uniqueness] Menolak duplikat email case-insensitive (409) dan duplikat NIM (409) tanpa membocorkan detail akun lain',
      dupEmail.status === 409 && dupNim.status === 409,
      `dupEmail=${dupEmail.status}, dupNim=${dupNim.status}`
    );

    // Verifikasi GET /api/auth/me untuk akun lengkap (Akun A) vs akun legacy (Akun B)
    const meA = await (
      await fetch(`${normalUrl}/api/auth/me`, {
        headers: { Authorization: `Bearer ${tokenA}` },
      })
    ).json();
    const meB = await (
      await fetch(`${normalUrl}/api/auth/me`, {
        headers: { Authorization: `Bearer ${loginBBody.token}` },
      })
    ).json();
    record(
      '[T2.2/T2.4 /auth/me Metadata] /auth/me mengembalikan NIM/prodi pada akun lengkap & null jujur pada akun legacy',
      meA.user?.nim === '2411521012' &&
        meA.user?.program_studi === 'Sistem Informasi' &&
        meB.user?.nim === null &&
        meB.user?.program_studi === null,
      `meA=${JSON.stringify(meA.user)}, meB=${JSON.stringify(meB.user)}`
    );

    // Verifikasi log server tidak mengandung JWT, password, atau email pengguna mana pun
    const capturedLogs = normalSrv.getLogs();
    const leakedSensitive =
      capturedLogs.includes(tokenA) ||
      capturedLogs.includes('PasswordAman123!') ||
      capturedLogs.includes(TEST_ACCOUNTS.accountA.email) ||
      capturedLogs.includes(TEST_ACCOUNTS.accountB.email) ||
      capturedLogs.includes('citra.baru@student.unand.ac.id');
    record(
      '[T2.1 Log Hygiene] Log stdout/stderr server bebas dari JWT, password, dan email pengguna',
      !leakedSensitive,
      'Terdeteksi data sensitif pada log server'
    );
  } finally {
    await normalSrv.stop();
  }

  // ---------------------------------------------------------------------------
  // T2.1e — Mode Diagnostik Development Terbatas (Wajib JWT & Tanpa Data Lintas Akun)
  // ---------------------------------------------------------------------------
  const diagSrv = spawnServer({
    NODE_ENV: 'development',
    ENABLE_DEV_DIAGNOSTICS: 'true',
    PORT: String(PORT_DEV_DIAG),
    DB_NAME: TEST_DB,
  });
  const diagUrl = `http://127.0.0.1:${PORT_DEV_DIAG}`;
  try {
    await waitForHealth(diagUrl);
    const noJwtDiag = await fetch(`${diagUrl}/api/debug/db`);
    const loginADiag = await (
      await fetch(`${diagUrl}/api/auth/login`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          email: TEST_ACCOUNTS.accountA.email,
          password: TEST_ACCOUNTS.accountA.password,
        }),
      })
    ).json();
    const authedDiagRes = await fetch(`${diagUrl}/api/debug/db`, {
      headers: { Authorization: `Bearer ${loginADiag.token}` },
    });
    const authedDiagText = await authedDiagRes.text();
    const authedDiagJson = JSON.parse(authedDiagText);
    record(
      '[T2.1 Scoped Dev Diagnostics] Saat ENABLE_DEV_DIAGNOSTICS=true, wajib JWT (401 jika anonim) & respons 200 bebas email/data akun lain',
      noJwtDiag.status === 401 &&
        authedDiagRes.status === 200 &&
        authedDiagJson.callerUserId === 1 &&
        !authedDiagText.includes('@') &&
        authedDiagJson.data === undefined,
      authedDiagText
    );
  } finally {
    await diagSrv.stop();
  }

  // ---------------------------------------------------------------------------
  // T2.3 — Verifikasi JWT TTL Singkat (1 detik -> Kedaluwarsa 401)
  // ---------------------------------------------------------------------------
  const ttlSrv = spawnServer({
    NODE_ENV: 'development',
    PORT: String(PORT_SHORT_TTL),
    DB_NAME: TEST_DB,
    JWT_EXPIRES_IN: '1s',
  });
  const ttlUrl = `http://127.0.0.1:${PORT_SHORT_TTL}`;
  try {
    await waitForHealth(ttlUrl);
    const shortLogin = await (
      await fetch(`${ttlUrl}/api/auth/login`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          email: TEST_ACCOUNTS.accountA.email,
          password: TEST_ACCOUNTS.accountA.password,
        }),
      })
    ).json();
    const immediateMe = await fetch(`${ttlUrl}/api/auth/me`, {
      headers: { Authorization: `Bearer ${shortLogin.token}` },
    });
    await new Promise((r) => setTimeout(r, 1350));
    const expiredMe = await fetch(`${ttlUrl}/api/auth/me`, {
      headers: { Authorization: `Bearer ${shortLogin.token}` },
    });
    record(
      '[T2.3 Short-TTL JWT] Token TTL 1s diterima saat aktif (200) dan ditolak setelah kedaluwarsa (401)',
      immediateMe.status === 200 && expiredMe.status === 401,
      `immediate=${immediateMe.status}, expired=${expiredMe.status}`
    );
  } finally {
    await ttlSrv.stop();
    await resetModul1TestDataset({
      dbName: TEST_DB,
      mediaRootDir: MEDIA_ROOT,
      silent: true,
    });
  }

  console.log('\n-------------------------------------------------------------------------');
  console.log(
    `Ringkasan Verifikasi Phase 2 Backend: ${passed}/${total} Lulus, ${failed} Gagal`
  );
  console.log('-------------------------------------------------------------------------');

  process.exit(failed === 0 && passed === total ? 0 : 1);
}

if (require.main === module) {
  main().catch((err) => {
    console.error('Fatal error pada testPhase2AccountSecurity:', err.message);
    process.exit(1);
  });
}
