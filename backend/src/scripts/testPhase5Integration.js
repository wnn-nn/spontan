// Production Express entrypoint, real HTTP/MySQL/media, generated test DB only.
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const os = require('node:os');
const { createHash } = require('node:crypto');
const mysql = require('mysql2/promise');
const bcrypt = require('bcryptjs');
require('dotenv').config();
const { databaseOptions, assertLocalTestHost } = require('../config/databaseOptions');

async function main() {
  assertLocalTestHost();
  const database = `spontan_phase5_${process.pid}_${Date.now()}_test`;
  assert.match(database, /^spontan_phase5_\d+_\d+_test$/);
  const media = await fs.mkdtemp(path.join(os.tmpdir(), 'spontan-phase5-'));
  process.env.DB_NAME = database;
  process.env.EVENT_POSTER_DIR = path.join(media, 'event-posters');
  process.env.PROPOSAL_DOC_DIR = path.join(media, 'proposal-documents');
  process.env.JWT_SECRET = 'phase5-isolated-synthetic-accounts-secret-2026';
  process.env.APP_ENV = 'test';
  process.env.ENABLE_DEV_SEED = 'false';
  process.env.ENABLE_TEST_TOOLS = 'false';
  process.env.ENABLE_DEV_DIAGNOSTICS = 'false';
  const admin = await mysql.createConnection(databaseOptions(process.env, { includeDatabase: false }));
  const pool = require('../config/database');
  const report = { started_at: new Date().toISOString(), database, transport: 'production Express HTTP + MySQL + media', checks: [] };
  let server;
  const check = (name, result, evidence = {}) => {
    report.checks.push({ name, passed: Boolean(result), ...evidence });
    console.log(`[${result ? 'PASS' : 'FAIL'}] ${name}`);
    assert.ok(result, name);
  };
  try {
    await require('./initDb')();
    const [[emptyUsers]] = await pool.query('SELECT COUNT(*) AS total FROM users');
    check('P6 bootstrap default creates no demo credentials', emptyUsers.total === 0);
    await require('./initDb')();
    const [schemaTables] = await pool.query('SHOW TABLES');
    check('P6 additive bootstrap can be rerun without data loss', schemaTables.length === 7);
    server = require('../server').startServer({ port: 0, host: '127.0.0.1' });
    await new Promise((resolve, reject) => { server.once('listening', resolve); server.once('error', reject); });
    const base = `http://127.0.0.1:${server.address().port}/api`;
    async function request(method, route, body, token) {
      const response = await fetch(base + route, {
        method, headers: { ...(token ? { Authorization: `Bearer ${token}` } : {}), ...(body && !(body instanceof FormData) ? { 'Content-Type': 'application/json' } : {}) },
        body: body == null ? undefined : body instanceof FormData ? body : JSON.stringify(body),
        signal: AbortSignal.timeout(15000), redirect: 'manual',
      });
      const bytes = Buffer.from(await response.arrayBuffer());
      return { status: response.status, headers: response.headers, bytes, json: response.headers.get('content-type')?.includes('application/json') ? JSON.parse(bytes) : null };
    }
    const password = 'SyntheticPhase5Only!2026';
    const accounts = [];
    for (const [index, label] of ['A', 'B'].entries()) {
      const email = `phase5.${label.toLowerCase()}@test.invalid`;
      const registered = await request('POST', '/auth/register', {
        nama: `Synthetic QA ${label}`, email, password, confirm_password: password,
        nim: `951234567${index}`, program_studi: 'Sistem Informasi',
      });
      check(`T5.1 register synthetic account ${label}`, registered.status === 201, { http: registered.status });
      const login = await request('POST', '/auth/login', { email, password });
      check(`T5.1 bcrypt login ${label}`, login.status === 200 && Boolean(login.json.token || login.json.data?.token), { http: login.status });
      const token = login.json.token || login.json.data.token;
      const me = await request('GET', '/auth/me', null, token);
      accounts.push({ token, user: me.json.data || me.json.user });
    }
    const [a, b] = accounts;
    const [hashes] = await pool.query('SELECT password_hash FROM users WHERE email LIKE ?', ['phase5.%@test.invalid']);
    check('T5.1 DB stores bcrypt hashes, not plaintext', hashes.length === 2 && (await Promise.all(hashes.map((r) => bcrypt.compare(password, r.password_hash)))).every(Boolean) && hashes.every((r) => r.password_hash !== password));
    check('T5.1 wrong password rejected', (await request('POST', '/auth/login', { email: 'phase5.a@test.invalid', password: 'wrong' })).status === 401);
    const fixture = require('./modul1TestFixtures');
    const { productToday } = require('../utils/productCalendar');
    const payload = fixture.createValidEventPayload(fixture.createTestClock(productToday()), { poster_event: null });
    const eventResponse = await request('POST', '/events', payload, a.token);
    assert.equal(eventResponse.status, 201);
    const event = eventResponse.json.data;
    check('T5.1 cross-account event read blocked', (await request('GET', `/events/${event.id_event}`, null, b.token)).status === 404);
    const need = { event_id: event.id_event, jenis_kebutuhan: 'Dana', deskripsi: 'Dana konsumsi peserta QA', nilai_estimasi: 500000, status: 'Terbuka' };
    check('T5.2 need references confirmed event', (await request('POST', '/kebutuhan', need, a.token)).status === 201);
    check('T5.2 cross-account need write blocked', (await request('POST', '/kebutuhan', need, b.token)).status === 404);
    const pdf = fixture.createSyntheticPdfBuffer('Synthetic Phase Five');
    function upload(sponsor = 'SPON-001') {
      const form = new FormData();
      form.set('event_id', String(event.id_event)); form.set('sponsor_id', sponsor);
      form.set('isi_proposal', 'Permohonan dukungan kegiatan sintetis untuk verifikasi integrasi.');
      form.set('proposal_file', new Blob([pdf], { type: 'application/pdf' }), 'phase5.pdf');
      return form;
    }
    const created = await request('POST', '/proposals', upload(), a.token);
    assert.equal(created.status, 201);
    const proposal = created.json.data;
    report.entities = {
      owner_a: a.user?.id_user, owner_b: b.user?.id_user,
      event_a: event.id_event, proposal: proposal.id_proposal,
    };
    check('T5.2 real PDF upload creates draft', proposal.status === 'Draft' && proposal.file_dokumen.startsWith('proposal-documents/'));
    const route = '/' + proposal.file_dokumen;
    check('T5.2 PDF anonymous access rejected', (await request('GET', route)).status === 401);
    check('T5.2 PDF account B access rejected', (await request('GET', route, null, b.token)).status === 404);
    const otherEvent = await request('POST', '/events', payload, b.token);
    check('T5.2 account B cannot claim another PDF by filename', (await request('POST', '/proposals', {
      event_id: otherEvent.json.data.id_event, sponsor_id: 'SPON-009',
      isi_proposal: 'Pengajuan sintetis untuk menguji pembatasan referensi dokumen.',
      file_dokumen: proposal.file_dokumen,
    }, b.token)).status === 400);
    const ownPdf = await request('GET', route, null, a.token);
    check('T5.2 owner downloads identical PDF privately', ownPdf.status === 200 && ownPdf.bytes.equals(pdf) && ownPdf.headers.get('cache-control') === 'private, no-store', { http: ownPdf.status, sha256: createHash('sha256').update(ownPdf.bytes).digest('hex') });
    const beforeDuplicate = await fs.readdir(process.env.PROPOSAL_DOC_DIR);
    check('T5.2 duplicate multipart rejected', (await request('POST', '/proposals', upload(), a.token)).status === 409);
    check('T5.2 duplicate upload leaves no orphan PDF', (await fs.readdir(process.env.PROPOSAL_DOC_DIR)).length === beforeDuplicate.length);
    const replaced = await request('PUT', `/proposals/${proposal.id_proposal}`, upload(), a.token);
    assert.equal(replaced.status, 200);
    const replacement = replaced.json.data.file_dokumen;
    check('T5.2 PDF replacement removes old managed file', replacement !== proposal.file_dokumen && !(await fs.access(path.join(process.env.PROPOSAL_DOC_DIR, path.basename(proposal.file_dokumen))).then(() => true, () => false)));
    check('T5.2 old PDF reference cannot be downloaded', (await request('GET', route, null, a.token)).status === 404);
    check('T5.2 submit draft -> Pending', (await request('PATCH', `/proposals/${proposal.id_proposal}/submit`, {}, a.token)).json.data?.status === 'Pending');
    const blockedDelete = await request('DELETE', `/events/${event.id_event}`, null, a.token);
    check('T5.2 Pending blocks event deletion', blockedDelete.status === 403, { http: blockedDelete.status });
    check('T5.2 simulation endpoint closed by default', (await request('PATCH', `/proposals/${proposal.id_proposal}/simulate-status`, { status: 'accepted' }, a.token)).status === 404);
    const { isTestToolsEnabled } = require('../config/runtimeConfig');
    check('T5.2 simulation cannot be enabled in release', !isTestToolsEnabled({ APP_ENV: 'release', ENABLE_TEST_TOOLS: 'true' }) && isTestToolsEnabled({ APP_ENV: 'test', ENABLE_TEST_TOOLS: 'true' }));
    check('T5.3 cancel requires a valid reason', (await request('PATCH', `/proposals/${proposal.id_proposal}/cancel`, { alasan_pembatalan: 'x' }, a.token)).status === 400);
    const reason = 'Panitia membatalkan pengajuan sintetis QA.';
    const cancelled = await request('PATCH', `/proposals/${proposal.id_proposal}/cancel`, { alasan_pembatalan: reason }, a.token);
    check('T5.3 real tracking API retains Cancelled reason', cancelled.status === 200 && cancelled.json.data.status === 'Cancelled' && cancelled.json.data.alasan_pembatalan === reason);
    const refreshed = await request('GET', '/proposals', null, a.token);
    check('T5.3 refresh retains cancelled history and PDF', refreshed.json.data.some((p) => p.id_proposal === proposal.id_proposal && p.alasan_pembatalan === reason && p.file_dokumen === replacement));
    check('T5.2 cancelled PDF still owner-readable', (await request('GET', '/' + replacement, null, a.token)).status === 200);
    check('T5.3 account B cannot read tracking history', (await request('GET', '/proposals', null, b.token)).json.data.length === 0);
    // Rejected/Cancelled event deletion is deliberately not changed or approved here.
    const second = await request('POST', '/proposals', upload('SPON-002'), a.token);
    const draft = second.json.data;
    // Test-only adapter failure before the write; the transaction still runs real
    // rollback SQL. No trigger, cloud-specific DDL, or production fault endpoint.
    const originalGetConnection = pool.getConnection;
    pool.getConnection = async function () {
      const connection = await originalGetConnection.call(pool);
      const originalQuery = connection.query;
      const originalRelease = connection.release;
      connection.query = function (sql, params) {
        if (sql.startsWith('UPDATE proposals SET') && params?.[0]?.isi_proposal === 'PHASE5_REJECT_UPLOAD_ROLLBACK') {
          const error = new Error('synthetic test database write failure');
          error.code = 'QA_FORCED_WRITE_FAILURE';
          throw error;
        }
        return originalQuery.apply(connection, arguments);
      };
      connection.release = function () {
        connection.query = originalQuery;
        connection.release = originalRelease;
        return originalRelease.call(connection);
      };
      return connection;
    };
    const filesBeforeRollback = (await fs.readdir(process.env.PROPOSAL_DOC_DIR)).sort();
    const failedUpload = upload('SPON-002');
    failedUpload.set('isi_proposal', 'PHASE5_REJECT_UPLOAD_ROLLBACK');
    let failed;
    try { failed = await request('PUT', `/proposals/${draft.id_proposal}`, failedUpload, a.token); }
    finally { pool.getConnection = originalGetConnection; }
    check('T5.2 failed PDF replacement rolls back row and new file', failed.status === 500 && JSON.stringify((await fs.readdir(process.env.PROPOSAL_DOC_DIR)).sort()) === JSON.stringify(filesBeforeRollback));
    check('T5.2 rollback preserves original readable PDF', (await request('GET', '/' + draft.file_dokumen, null, a.token)).status === 200);
    check('T5.2 removing Draft attachment cleans its managed PDF', (await request('PUT', `/proposals/${draft.id_proposal}`, { file_dokumen: null }, a.token)).status === 200 && !(await fs.access(path.join(process.env.PROPOSAL_DOC_DIR, path.basename(draft.file_dokumen))).then(() => true, () => false)));
    const reattached = await request('PUT', `/proposals/${draft.id_proposal}`, upload('SPON-002'), a.token);
    assert.equal(reattached.status, 200);
    check('T5.2 deleting Draft removes its PDF', (await request('DELETE', `/proposals/${draft.id_proposal}`, null, a.token)).status === 200 && !(await fs.access(path.join(process.env.PROPOSAL_DOC_DIR, path.basename(reattached.json.data.file_dokumen))).then(() => true, () => false)));
    // Simulate a legacy shared reference; cleanup must preserve remaining history.
    const legacy = await request('POST', '/proposals', {
      event_id: event.id_event, sponsor_id: 'SPON-LEGACY', isi_proposal: 'Pengajuan sintetis untuk memeriksa referensi dokumen legacy.',
    }, a.token);
    assert.equal(legacy.status, 201);
    await pool.query('UPDATE proposals SET file_dokumen = ? WHERE id_proposal = ?', [replacement, legacy.json.data.id_proposal]);
    check('T5.2 deleting legacy shared draft preserves referenced history PDF', (await request('DELETE', `/proposals/${legacy.json.data.id_proposal}`, null, a.token)).status === 200 && (await request('GET', '/' + replacement, null, a.token)).status === 200);
    const [[counts]] = await pool.query('SELECT (SELECT COUNT(*) FROM events) events, (SELECT COUNT(*) FROM kebutuhan_sponsorship) needs, (SELECT COUNT(*) FROM proposals) proposals');
    report.aggregates = { ...counts, managed_pdf_files: (await fs.readdir(process.env.PROPOSAL_DOC_DIR)).length };
    check('T5.2 aggregate rows/media stay consistent', counts.proposals === 1 && report.aggregates.managed_pdf_files === 1);

    // T-NEW-06 integrasi penuh: hapus event dengan proposal Cancelled -> soft archive, PDF & alasan tetap utuh
    const archived = await request('DELETE', `/events/${event.id_event}`, null, a.token);
    const activeEventsAfterArchive = await request('GET', '/events', null, a.token);
    const historyAfterArchive = await request('GET', '/proposals', null, a.token);
    const archivedPdfAfter = await request('GET', '/' + replacement, null, a.token);
    check(
      'T-NEW-06 deleting event with Cancelled proposal archives event and preserves history + private PDF',
      archived.status === 200 &&
        archived.json.data?.disposition === 'archived' &&
        activeEventsAfterArchive.status === 200 &&
        !activeEventsAfterArchive.json.data.some((e) => e.id_event === event.id_event) &&
        historyAfterArchive.status === 200 &&
        historyAfterArchive.json.data.length === 1 &&
        historyAfterArchive.json.data[0].status === 'Cancelled' &&
        archivedPdfAfter.status === 200 &&
        archivedPdfAfter.bytes.equals(pdf)
    );

    // T-NOTIF-BE: Device token lifecycle, cross-account transfer, fail-safe FCM push & logout revoke
    const fcmPushService = require('../services/fcmPushService');
    const badTokenRes = await request('POST', '/notifications/device-token', { fcm_token: 'short' }, a.token);
    check('T-NOTIF-BE-01 invalid fcm_token rejected with 400', badTokenRes.status === 400);

    const sharedDeviceToken = 'fcm-test-device-token-spontan-2411521001-0001';
    const regA = await request(
      'POST',
      '/notifications/device-token',
      { fcm_token: sharedDeviceToken, platform: 'android' },
      a.token
    );
    const statusA1 = await request('GET', '/notifications/push-status', null, a.token);
    check(
      'T-NOTIF-BE-02 register device token binds to account A and targets project notifikasi-2411521001',
      regA.status === 200 &&
        regA.json.data?.projectId === 'notifikasi-2411521001' &&
        statusA1.status === 200 &&
        statusA1.json.data?.activeDevices === 1
    );

    // Transfer same physical device token from A to B (prevents cross-account push leaks)
    const regB = await request(
      'POST',
      '/notifications/device-token',
      { fcm_token: sharedDeviceToken, platform: 'android' },
      b.token
    );
    const statusA2 = await request('GET', '/notifications/push-status', null, a.token);
    const statusB1 = await request('GET', '/notifications/push-status', null, b.token);
    check(
      'T-NOTIF-BE-03 device token reassigned atomically from account A to account B',
      regB.status === 200 &&
        statusA2.json.data?.activeDevices === 0 &&
        statusB1.json.data?.activeDevices === 1
    );

    const bEventId = otherEvent.json.data.id_event;
    // Verify FCM push dispatch & invalid token pruning via injectable test transport
    const dispatched = [];
    fcmPushService.setPushTransportForTesting(async (packet) => {
      dispatched.push(packet);
      return { sent: packet.tokens.length, invalidTokens: [] };
    });
    try {
      const bEventRes = await request(
        'PUT',
        `/events/${bEventId}`,
        { status: 'aktif' },
        b.token
      );
      await new Promise((resolve) => setTimeout(resolve, 60));
      check(
        'T-NOTIF-BE-04 event status transition dispatches scoped FCM data payload with relevant title/body',
        bEventRes.status === 200 &&
          dispatched.length === 1 &&
          dispatched[0].data.ownerId === String(b.user.id_user) &&
          dispatched[0].data.eventId === String(bEventId) &&
          dispatched[0].data.title === 'Status event diperbarui' &&
          dispatched[0].data.body.includes('Aktif')
      );
    } finally {
      fcmPushService.resetFcmStateForTesting();
    }

    // Revoke token on logout & verify fail-safe no-op without credentials
    const revokeB = await request(
      'DELETE',
      '/notifications/device-token',
      { fcm_token: sharedDeviceToken },
      b.token
    );
    const statusB2 = await request('GET', '/notifications/push-status', null, b.token);
    const noOpResult = await fcmPushService.sendPushToUser(b.user.id_user, {
      type: 'event_status',
      eventId: String(bEventId),
    });
    check(
      'T-NOTIF-BE-05 logout revokes device token and push service stays fail-safe without credentials',
      revokeB.status === 200 &&
        revokeB.json.data?.removed === 1 &&
        statusB2.json.data?.activeDevices === 0 &&
        noOpResult.skipped === true
    );
  } finally {
    if (server) await new Promise((resolve) => server.close(resolve));
    await pool.end();
    await admin.query(`DROP DATABASE IF EXISTS \`${database}\``);
    await admin.end();
    await fs.rm(media, { recursive: true, force: true });
    report.finished_at = new Date().toISOString();
    report.cleaned_up = true;
    if (process.env.PHASE5_REPORT) {
      await fs.mkdir(path.dirname(process.env.PHASE5_REPORT), { recursive: true });
      await fs.writeFile(process.env.PHASE5_REPORT, JSON.stringify(report, null, 2) + '\n');
    }
    console.log(`Phase 5 HTTP: ${report.checks.filter((c) => c.passed).length}/${report.checks.length} passed; isolated DB/media removed.`);
  }
}
if (require.main === module) main().catch((error) => { console.error(error.name, error.message); process.exitCode = 1; });
module.exports = main;
