// Real HTTP + isolated MySQL database + isolated media. Never resets the app DB.
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const os = require('node:os');
const path = require('node:path');
const mysql = require('mysql2/promise');
const express = require('express');
const jwt = require('jsonwebtoken');
require('dotenv').config();
const { databaseOptions, assertLocalTestHost } = require('../config/databaseOptions');

async function main({ phase4 = false } = {}) {
  assertLocalTestHost();
  const database = `spontan_phase3_test_${process.pid}_${Date.now()}`;
  assert.match(database, /^spontan_phase3_test_\d+_\d+$/);
  const media = await fs.mkdtemp(path.join(os.tmpdir(), 'spontan-phase3-'));
  process.env.DB_NAME = database;
  process.env.JWT_SECRET = 'phase3-isolated-test-secret-with-at-least-32-characters';
  process.env.ENABLE_TEST_TOOLS = 'true';
  process.env.EVENT_POSTER_DIR = path.join(media, 'event-posters');
  process.env.PROPOSAL_DOC_DIR = path.join(media, 'proposal-documents');
  const admin = await mysql.createConnection(databaseOptions(process.env, { includeDatabase: false }));
  let server;
  const pool = require('../config/database');
  let checks = 0;
  const check = (name, action) => {
    assert.ok(action, name); checks++; console.log(`[PASS] ${name}`);
  };
  try {
    await require('./initDb')();
    const [users] = await pool.query('INSERT INTO users (nama,email,password_hash) VALUES (?, ?, ?)', ['Owner', 'phase3@test.invalid', 'unused']);
    const uid = users.insertId;
    const token = jwt.sign({ id_user: uid }, process.env.JWT_SECRET);
    const other = jwt.sign({ id_user: uid + 1000 }, process.env.JWT_SECRET);
    const app = express();
    app.use(express.json());
    app.use('/api/events', require('../routes/eventRoutes'));
    app.use('/api/proposals', require('../routes/proposalRoutes'));
    app.use('/api/kebutuhan', require('../routes/kebutuhanRoutes'));
    app.use((error, req, res, next) => res.status(500).json({ success: false, code: error.code }));
    server = await new Promise((resolve) => { const s = app.listen(0, '127.0.0.1', () => resolve(s)); });
    const base = `http://127.0.0.1:${server.address().port}/api`;
    async function request(method, route, body, auth = token) {
      const response = await fetch(base + route, {
        method, headers: { Authorization: `Bearer ${auth}`, ...(body instanceof FormData ? {} : { 'Content-Type': 'application/json' }) },
        body: body === undefined ? undefined : body instanceof FormData ? body : JSON.stringify(body),
        signal: AbortSignal.timeout(15000),
      });
      return { status: response.status, ...(await response.json()) };
    }
    const fixtures = require('./modul1TestFixtures');
    const { productToday } = require('../utils/productCalendar');
    const { normalizeInput } = require('../controllers/eventController');
    const { drainPosterCleanup, enqueuePoster, isManagedPoster } = require('../services/posterCleanup');
    const payload = fixtures.createValidEventPayload(fixtures.createTestClock(productToday()));
    const create = async () => {
      const r = await request('POST', '/events', payload);
      assert.equal(r.status, 201, JSON.stringify(r)); return r.data;
    };
    const upload = (bytes = fixtures.createSyntheticPngBuffer(), name = 'poster.png', extra = {}) => {
      const form = new FormData();
      form.set('poster_file', new Blob([bytes]), name);
      for (const [key, value] of Object.entries(extra)) form.set(key, typeof value === 'object' ? JSON.stringify(value) : String(value));
      return form;
    };
    const posterPath = (ref) => path.join(process.env.EVENT_POSTER_DIR, path.basename(ref));
    const exists = async (ref) => fs.access(posterPath(ref)).then(() => true, () => false);
    const proposal = async (event, sponsor = 'SP-1', status = 'draft') => {
      const r = await request('POST', '/proposals', {
        event_id: event.id_event, sponsor_id: sponsor, status,
        isi_proposal: 'Permohonan dukungan untuk kegiatan mahasiswa kampus.',
        file_dokumen: 'https://example.invalid/proposal.pdf',
      });
      assert.equal(r.status, 201, JSON.stringify(r)); return r.data;
    };

    const first = await create();
    if (phase4) check('T4.5 create starts status_version=0, schedule_version=1', first.status_version === 0 && first.schedule_version === 1 && first.status_changed_at === null);
    const twin = await create();
    check('T3.1 judul kembar memiliki ID berbeda', first.id_event !== twin.id_event);
    let r = await request('PUT', `/events/${first.id_event}`, { lokasi: 'Gedung Baru' });
    check('T3.1 partial update menjaga ID, tanggal, audiens, poster', r.status === 200 && r.data.id_event === first.id_event && r.data.poster_event === first.poster_event && r.data.tanggal_mulai === first.tanggal_mulai && JSON.stringify(r.data.target_audiences) === JSON.stringify(first.target_audiences));
    if (phase4) check('T4.5 metadata-only PUT keeps notification versions unchanged', r.data.status_version === 0 && r.data.schedule_version === 1);
    check('T3.1 lintas akun tidak dapat edit', (await request('PUT', `/events/${first.id_event}`, { lokasi: 'Gedung Lain' }, other)).status === 404);
    check('T3.2 tolak status awal aktif', (await request('POST', '/events', { ...payload, status: 'aktif' })).status === 400);
    check('T3.2 tolak lompat draft ke selesai', (await request('PUT', `/events/${first.id_event}`, { status: 'selesai' })).status === 409);
    check('T3.2 draft ke aktif sah', (await request('PUT', `/events/${first.id_event}`, { status: 'aktif' })).status === 200);
    check('T3.2 aktif ke selesai sah', (await request('PUT', `/events/${first.id_event}`, { status: 'selesai' })).status === 200);
    if (phase4) {
      const statusSnapshot = (await request('GET', `/events/${first.id_event}`)).data;
      check('T4.5 confirmed transitions increment version with UTC occurrence', statusSnapshot.status_version === 2 && /Z$/.test(statusSnapshot.status_changed_at) && Number.isFinite(Date.parse(statusSnapshot.status_changed_at)));
      const repeated = await request('PUT', `/events/${first.id_event}`, { status: 'selesai', status_version: 99999 });
      check('T4.5 retry and forged payload cannot increment notification version', repeated.data.status_version === 2 && repeated.data.status_changed_at === statusSnapshot.status_changed_at);
    }
    check('T3.2 selesai tidak dapat mundur', (await request('PUT', `/events/${first.id_event}`, { status: 'draft' })).status === 409);
    await pool.query('UPDATE events SET tanggal_mulai = ?, tanggal_selesai = ? WHERE id_event = ?', ['2020-01-01', '2020-01-02', first.id_event]);
    check('T3.2 edit historis mempertahankan tanggal lama', (await request('PUT', `/events/${first.id_event}`, { lokasi: 'Gedung Sejarah' })).data.tanggal_mulai === '2020-01-01');
    if (phase4) {
      const changed = await request('PUT', `/events/${first.id_event}`, { tanggal_mulai: payload.tanggal_mulai, tanggal_selesai: payload.tanggal_selesai });
      const repeated = await request('PUT', `/events/${first.id_event}`, { tanggal_mulai: payload.tanggal_mulai, tanggal_selesai: payload.tanggal_selesai });
      check('T4.4 schedule version changes once for a new start DATE', changed.data.schedule_version === 2 && repeated.data.schedule_version === 2);
    }
    check('T3.2 hari produk memakai Jakarta pada batas tengah malam UTC', productToday(new Date('2026-12-08T17:00:00Z')) === '2026-12-09' && productToday(new Date('2026-12-08T16:59:59Z')) === '2026-12-08');
    assert.throws(() => normalizeInput({ ...payload, tanggal_mulai: '2026-12-08', tanggal_selesai: '2026-12-09' }, { creating: true, now: new Date('2026-12-08T17:00:00Z') }));

    r = await request('PUT', `/events/${first.id_event}`, upload(undefined, undefined, { kategori: 'Kompetisi', target_audiences: ['Mahasiswa'] }));
    assert.equal(r.status, 200, JSON.stringify(r));
    const oldPoster = r.data.poster_event;
    check('T3.3 multipart edit memperbarui foto dan matching fields bersama', await exists(oldPoster) && r.data.kategori === 'Kompetisi' && r.data.target_audiences.length === 1 && r.data.lokasi === 'Gedung Sejarah');
    r = await request('PUT', `/events/${first.id_event}`, upload(fixtures.createSyntheticJpegBuffer(), 'new.jpeg'));
    const newPoster = r.data.poster_event;
    check('T3.3 ganti foto membersihkan foto lama sesudah commit', r.status === 200 && await exists(newPoster) && !await exists(oldPoster));
    check('T3.4 berkas rusak ditolak tanpa mengganti poster', (await request('PUT', `/events/${first.id_event}`, upload(fixtures.createCorruptImageBuffer()))).status === 400 && await exists(newPoster));
    check('T3.4 lebih dari 5 MiB ditolak', (await request('PUT', `/events/${first.id_event}`, upload(fixtures.createOversizedPosterBuffer()))).status === 413);
    const exact = Buffer.concat([fixtures.createSyntheticPngBuffer().subarray(0, -12), Buffer.alloc(5 * 1024 * 1024 - fixtures.createSyntheticPngBuffer().length), fixtures.createSyntheticPngBuffer().subarray(-12)]);
    check('T3.3 tepat 5 MiB diterima', (await request('PUT', `/events/${twin.id_event}`, upload(exact))).status === 200);
    const beforeRollback = await fs.readdir(process.env.EVENT_POSTER_DIR);
    await pool.query("CREATE TRIGGER phase3_fail_update BEFORE UPDATE ON events FOR EACH ROW BEGIN IF NEW.lokasi = 'Force rollback' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'phase3 rollback'; END IF; END");
    if (phase4) {
      const failedEvent = await create();
      const failed = await request('PUT', `/events/${failedEvent.id_event}`, { status: 'aktif', lokasi: 'Force rollback' });
      const unchanged = (await request('GET', `/events/${failedEvent.id_event}`)).data;
      check('T4.5 rollback produces no committed transition or occurrence', failed.status === 500 && unchanged.status === 'draft' && unchanged.status_version === 0 && unchanged.status_changed_at === null);
    }
    r = await request('PUT', `/events/${first.id_event}`, upload(undefined, undefined, { lokasi: 'Force rollback' }));
    check('T3.4 rollback mempertahankan poster lama dan membersihkan foto baru', r.status === 500 && await exists(newPoster) && JSON.stringify((await fs.readdir(process.env.EVENT_POSTER_DIR)).sort()) === JSON.stringify(beforeRollback.sort()));
    await pool.query('DROP TRIGGER phase3_fail_update');
    await enqueuePoster(pool, newPoster);
    await drainPosterCleanup();
    check('T3.9 worker tidak menghapus file yang masih dirujuk', await exists(newPoster));
    const blockedRef = 'event-posters/cleanup-storage-failure.png';
    await fs.mkdir(posterPath(blockedRef));
    await enqueuePoster(pool, blockedRef);
    await drainPosterCleanup();
    const [failedJobs] = await pool.query('SELECT attempts FROM event_poster_cleanup WHERE reference = ?', [blockedRef]);
    check('T3.9 storage gagal tersimpan untuk retry', failedJobs[0]?.attempts === 1);
    await fs.rmdir(posterPath(blockedRef));
    await pool.query('UPDATE event_poster_cleanup SET ready_after = NOW() WHERE reference = ?', [blockedRef]);
    await drainPosterCleanup();
    const [remainingJobs] = await pool.query('SELECT reference FROM event_poster_cleanup WHERE reference = ?', [blockedRef]);
    check('T3.9 cleanup dapat diulang setelah storage pulih', remainingJobs.length === 0);
    check('T3.9 URL eksternal dan traversal bukan file terkelola', !isManagedPoster('https://example.com/poster.png') && !isManagedPoster('event-posters/../../x.png'));
    r = await request('PUT', `/events/${first.id_event}`, { poster_event: null });
    check('T3.3 JSON null melepas poster', r.status === 200 && r.data.poster_event === null && !await exists(newPoster));

    // Inject loss of COMMIT acknowledgement after MySQL really committed.
    const originalGetConnection = pool.getConnection.bind(pool);
    pool.getConnection = async () => {
      const db = await originalGetConnection();
      const commit = db.commit.bind(db);
      db.commit = async () => { await commit(); throw Object.assign(new Error('lost ack'), { code: 'ECONNRESET' }); };
      return db;
    };
    try { r = await request('PUT', `/events/${first.id_event}`, upload()); }
    finally { pool.getConnection = originalGetConnection; }
    const verified = (await request('GET', `/events/${first.id_event}`)).data;
    await drainPosterCleanup();
    check('T3.9 commit tak pasti mengharuskan refresh dan menjaga foto terkomit', r.status === 503 && r.code === 'COMMIT_UNCERTAIN' && await exists(verified.poster_event));

    pool.getConnection = async () => {
      const db = await originalGetConnection();
      const query = db.query.bind(db);
      db.query = async (...args) => {
        if (args[0].startsWith('UPDATE events SET')) throw Object.assign(new Error('deadlock'), { code: 'ER_LOCK_DEADLOCK' });
        return query(...args);
      };
      return db;
    };
    try { r = await request('PUT', `/events/${first.id_event}`, { lokasi: 'Gedung Konflik' }); }
    finally { pool.getConnection = originalGetConnection; }
    check('T3.8 deadlock menjadi 409 tanpa menimpa event', r.status === 409 && (await request('GET', `/events/${first.id_event}`)).data.lokasi === verified.lokasi);

    // Unknown outcome can also mean COMMIT never reached MySQL. Keep staged
    // recovery durable, then verify on a fresh connection before cleanup.
    pool.getConnection = async () => {
      const db = await originalGetConnection();
      db.commit = async () => { throw Object.assign(new Error('lost before commit'), { code: 'ECONNRESET' }); };
      return db;
    };
    try { r = await request('PUT', `/events/${first.id_event}`, upload()); }
    finally { pool.getConnection = originalGetConnection; }
    const [orphanJobs] = await pool.query('SELECT reference FROM event_poster_cleanup');
    check('T3.9 commit tak pasti sebelum commit mempertahankan referensi lama', r.status === 503 && (await request('GET', `/events/${first.id_event}`)).data.poster_event === verified.poster_event && orphanJobs.length > 0);
    await pool.query('UPDATE event_poster_cleanup SET ready_after = NOW()');
    await drainPosterCleanup();
    check('T3.9 pemulihan orphan tidak menghapus foto aktif', await exists(verified.poster_event) && (await fs.readdir(process.env.EVENT_POSTER_DIR)).length === 2);

    const guarded = await create();
    const p = await proposal(guarded);
    const submissions = await Promise.all([request('PATCH', `/proposals/${p.id_proposal}/submit`), request('PATCH', `/proposals/${p.id_proposal}/submit`)]);
    check('T3.8 dua submit sah bersamaan hanya satu berhasil', submissions.filter((v) => v.status === 200).length === 1 && submissions.some((v) => v.status === 400));
    check('T3.6 pending memblokir DELETE', (await request('DELETE', `/events/${guarded.id_event}`)).status === 403);
    const finals = await Promise.all([
      request('PATCH', `/proposals/${p.id_proposal}/simulate-status`, { status: 'accepted' }),
      request('PATCH', `/proposals/${p.id_proposal}/cancel`, { alasan_pembatalan: 'Kegiatan dibatalkan panitia.' }),
    ]);
    check('T3.8 cancel dan accepted tidak dapat saling menimpa', finals.filter((v) => v.status === 200).length === 1);
    const [statusRows] = await pool.query('SELECT status FROM proposals WHERE id_proposal = ?', [p.id_proposal]);
    if (statusRows[0].status === 'cancelled') await pool.query("UPDATE proposals SET status = 'accepted' WHERE id_proposal = ?", [p.id_proposal]);
    check('T3.6 accepted memblokir edit dan DELETE', (await request('PUT', `/events/${guarded.id_event}`, { lokasi: 'Gedung Berikut' })).status === 403 && (await request('DELETE', `/events/${guarded.id_event}`)).status === 403);
    const filesBeforeRejectedEdit = (await fs.readdir(process.env.EVENT_POSTER_DIR)).sort();
    const rejectedAcceptedUpload = await request('PUT', `/events/${guarded.id_event}`, upload(fixtures.createSyntheticPngBuffer(), 'rejected-accepted.png'));
    const rejectedBadCategoryUpload = await request('PUT', `/events/${first.id_event}`, upload(fixtures.createSyntheticPngBuffer(), 'rejected-bad-cat.png', { kategori: 'KategoriTidakValid' }));
    const filesAfterRejectedEdit = (await fs.readdir(process.env.EVENT_POSTER_DIR)).sort();
    check(
      'T-NEW-04 edit multipart ditolak (403/400) membersihkan file baru dan menjaga poster lama',
      rejectedAcceptedUpload.status === 403 &&
        rejectedBadCategoryUpload.status === 400 &&
        await exists(verified.poster_event) &&
        JSON.stringify(filesAfterRejectedEdit) === JSON.stringify(filesBeforeRejectedEdit)
    );

    const duplicateEvent = await create();
    const duplicateBody = { event_id: duplicateEvent.id_event, sponsor_id: 'DUPLICATE', isi_proposal: 'Permohonan sponsor kegiatan kampus bersama mahasiswa.' };
    const duplicates = await Promise.all([request('POST', '/proposals', duplicateBody), request('POST', '/proposals', duplicateBody)]);
    check('T3.8 parent lock mencegah dua draft sponsor sama', duplicates.some((v) => v.status === 201) && duplicates.some((v) => v.status === 409));

    // Deterministic ordering through two independent MySQL connections.
    const race = await create();
    const draft = await proposal(race);
    const gate = await pool.getConnection();
    await gate.beginTransaction();
    await gate.query('SELECT id_event FROM events WHERE id_event = ? FOR UPDATE', [race.id_event]);
    const submitWhileLocked = request('PATCH', `/proposals/${draft.id_proposal}/submit`);
    await gate.query("UPDATE proposals SET status = 'pending' WHERE id_proposal = ?", [draft.id_proposal]);
    await gate.commit(); gate.release();
    check('T3.8 submit membaca state sesudah parent-lock, bukan state lama', (await submitWhileLocked).status === 400);
    for (let i = 0; i < 4; i++) {
      const e = await create(); const d = await proposal(e);
      const outcomes = await Promise.all([request('DELETE', `/events/${e.id_event}`), request('PATCH', `/proposals/${d.id_proposal}/submit`)]);
      const [[count]] = await pool.query("SELECT COUNT(*) AS n FROM proposals WHERE id_event = ? AND status = 'pending'", [e.id_event]);
      check(`T3.7 DELETE vs submit race ${i + 1}: proposal aktif tidak hilang`, outcomes[1].status !== 200 || (outcomes[0].status === 403 && count.n === 1));
    }
    await pool.query('RENAME TABLE proposals TO proposals_phase3_unavailable');
    try {
      check('T3.6 sumber proposal hilang: edit dan hapus fail closed', (await request('DELETE', `/events/${twin.id_event}`)).status === 503 && (await request('PUT', `/events/${twin.id_event}`, { lokasi: 'Gedung Alternatif' })).status === 503);
    } finally { await pool.query('RENAME TABLE proposals_phase3_unavailable TO proposals'); }

    // T-NEW-05: DELETE event berposter terkelola membersihkan file fisik tanpa menyentuh URL eksternal
    const deletablePosterForm = upload(fixtures.createSyntheticPngBuffer(), 'delete-me.png', {
      judul: payload.judul,
      deskripsi: payload.deskripsi,
      kategori: payload.kategori,
      target_audiences: payload.target_audiences,
      tanggal_mulai: payload.tanggal_mulai,
      tanggal_selesai: payload.tanggal_selesai,
      lokasi: payload.lokasi,
      estimasi_peserta: payload.estimasi_peserta,
    });
    const createdManaged = await request('POST', '/events', deletablePosterForm);
    assert.equal(createdManaged.status, 201, JSON.stringify(createdManaged));
    const managedPosterRef = createdManaged.data.poster_event;
    assert.ok(await exists(managedPosterRef), 'Poster terkelola harus ada sebelum DELETE');
    const deletedManaged = await request('DELETE', `/events/${createdManaged.data.id_event}`);
    check(
      'T-NEW-05 DELETE event berposter lokal menghapus file fisik setelah commit',
      deletedManaged.status === 200 &&
        deletedManaged.data?.disposition === 'deleted' &&
        !(await exists(managedPosterRef))
    );

    const createdExternal = await request('POST', '/events', {
      ...payload,
      poster_event: 'https://example.com/external-poster.png',
    });
    assert.equal(createdExternal.status, 201, JSON.stringify(createdExternal));
    const deletedExternal = await request('DELETE', `/events/${createdExternal.data.id_event}`);
    const [externalCleanupRows] = await pool.query(
      'SELECT reference FROM event_poster_cleanup WHERE reference = ?',
      ['https://example.com/external-poster.png']
    );
    check(
      'T-NEW-05 DELETE event berposter URL eksternal sukses tanpa menjadwalkan cleanup file lokal',
      deletedExternal.status === 200 && externalCleanupRows.length === 0
    );

    // T-NEW-06: Matriks retensi Opsi A (9 kasus tabel keputusan P3.3)
    const uploadProposalPdf = (eventId, sponsorId) => {
      const form = new FormData();
      form.set('event_id', String(eventId));
      form.set('sponsor_id', sponsorId);
      form.set('status', 'draft');
      form.set('isi_proposal', 'Permohonan sponsor kegiatan mahasiswa untuk pengujian retensi.');
      form.set('proposal_file', new Blob([fixtures.createSyntheticPdfBuffer()], { type: 'application/pdf' }), 'draft-retensi.pdf');
      return form;
    };
    const pdfExists = async (ref) => fs.access(path.join(process.env.PROPOSAL_DOC_DIR, path.basename(ref))).then(() => true, () => false);

    // Kasus 3: Hanya Draft + poster lokal + PDF draft -> Hard delete & bersih semua file terkelola
    const draftOnlyEv = (await request('POST', '/events', upload(fixtures.createSyntheticPngBuffer(), 'draft-only.png', {
      judul: payload.judul, deskripsi: payload.deskripsi, kategori: payload.kategori,
      target_audiences: payload.target_audiences, tanggal_mulai: payload.tanggal_mulai,
      tanggal_selesai: payload.tanggal_selesai, lokasi: payload.lokasi, estimasi_peserta: payload.estimasi_peserta,
    }))).data;
    const draftOnlyProp = (await request('POST', '/proposals', uploadProposalPdf(draftOnlyEv.id_event, 'SP-DRAFT-ONLY'))).data;
    assert.ok(await exists(draftOnlyEv.poster_event) && await pdfExists(draftOnlyProp.file_dokumen));
    const delDraftOnly = await request('DELETE', `/events/${draftOnlyEv.id_event}`);
    const [[draftOnlyCount]] = await pool.query('SELECT COUNT(*) AS n FROM events WHERE id_event = ?', [draftOnlyEv.id_event]);
    check(
      'T-NEW-06 Kasus 3 (Hanya Draft): hard delete membersihkan baris, poster, dan PDF draft',
      delDraftOnly.status === 200 &&
        delDraftOnly.data?.disposition === 'deleted' &&
        draftOnlyCount.n === 0 &&
        !(await exists(draftOnlyEv.poster_event)) &&
        !(await pdfExists(draftOnlyProp.file_dokumen))
    );

    // Kasus 4: Hanya Rejected -> Soft archive, histori & catatan_sponsor utuh, mutasi baru ditolak
    const rejectedEv = await create();
    const rejectedProp = await proposal(rejectedEv, 'SP-REJ');
    assert.equal((await request('PATCH', `/proposals/${rejectedProp.id_proposal}/submit`)).status, 200);
    assert.equal((await request('PATCH', `/proposals/${rejectedProp.id_proposal}/simulate-status`, { status: 'rejected', catatan_sponsor: 'Kuota CSR penuh.' })).status, 200);
    const archRej = await request('DELETE', `/events/${rejectedEv.id_event}`);
    const activeAfterRej = (await request('GET', '/events')).data;
    const proposalsAfterRej = (await request('GET', '/proposals')).data;
    const keptRej = proposalsAfterRej.find((item) => item.id_proposal === rejectedProp.id_proposal);
    check(
      'T-NEW-06 Kasus 4 (Hanya Rejected): soft archive menjaga histori & menolak akses/mutasi event aktif',
      archRej.status === 200 &&
        archRej.data?.disposition === 'archived' &&
        !activeAfterRej.some((item) => item.id_event === rejectedEv.id_event) &&
        (await request('GET', `/events/${rejectedEv.id_event}`)).status === 404 &&
        (await request('PUT', `/events/${rejectedEv.id_event}`, { lokasi: 'Baru' })).status === 404 &&
        (await request('POST', '/kebutuhan', { id_event: rejectedEv.id_event, jenis_kebutuhan: 'Dana', deskripsi: 'Kebutuhan arsip', nilai_estimasi: 1000 })).status === 404 &&
        keptRej?.status === 'Rejected' &&
        keptRej?.catatan_sponsor === 'Kuota CSR penuh.'
    );

    // Kasus 5: Hanya Cancelled -> Soft archive, alasan_pembatalan & event_name tetap utuh
    const cancelledEv = await create();
    const cancelledProp = await proposal(cancelledEv, 'SP-CAN');
    assert.equal((await request('PATCH', `/proposals/${cancelledProp.id_proposal}/submit`)).status, 200);
    assert.equal((await request('PATCH', `/proposals/${cancelledProp.id_proposal}/cancel`, { alasan_pembatalan: 'Jadwal kegiatan digeser semester depan.' })).status, 200);
    const archCan = await request('DELETE', `/events/${cancelledEv.id_event}`);
    const proposalsAfterCan = (await request('GET', '/proposals')).data;
    const keptCan = proposalsAfterCan.find((item) => item.id_proposal === cancelledProp.id_proposal);
    check(
      'T-NEW-06 Kasus 5 (Hanya Cancelled): soft archive menjaga alasan_pembatalan dan event_name',
      archCan.status === 200 &&
        archCan.data?.disposition === 'archived' &&
        keptCan?.status === 'Cancelled' &&
        keptCan?.alasan_pembatalan === 'Jadwal kegiatan digeser semester depan.' &&
        keptCan?.event_name === cancelledEv.judul
    );

    // Kasus 6: Campuran Draft + Rejected + Cancelled tanpa Pending/Accepted -> Soft archive
    const mixedEv = await create();
    const mixDraft = await proposal(mixedEv, 'SP-MIX-1');
    const mixRej = await proposal(mixedEv, 'SP-MIX-2');
    const mixCan = await proposal(mixedEv, 'SP-MIX-3');
    assert.equal((await request('PATCH', `/proposals/${mixRej.id_proposal}/submit`)).status, 200);
    assert.equal((await request('PATCH', `/proposals/${mixRej.id_proposal}/simulate-status`, { status: 'rejected' })).status, 200);
    assert.equal((await request('PATCH', `/proposals/${mixCan.id_proposal}/submit`)).status, 200);
    assert.equal((await request('PATCH', `/proposals/${mixCan.id_proposal}/cancel`, { alasan_pembatalan: 'Sponsor tidak cocok untuk tema.' })).status, 200);
    const archMix = await request('DELETE', `/events/${mixedEv.id_event}`);
    const proposalsAfterMix = (await request('GET', '/proposals')).data;
    check(
      'T-NEW-06 Kasus 6 (Campuran Draft+Rejected+Cancelled): soft archive menjaga histori dan memblokir submit draft lama',
      archMix.status === 200 &&
        archMix.data?.disposition === 'archived' &&
        proposalsAfterMix.some((item) => item.id_proposal === mixRej.id_proposal && item.status === 'Rejected') &&
        proposalsAfterMix.some((item) => item.id_proposal === mixCan.id_proposal && item.status === 'Cancelled') &&
        (await request('PATCH', `/proposals/${mixDraft.id_proposal}/submit`)).status === 404
    );

    // Kasus 1 (campuran Pending + Cancelled): tetap ditolak 403
    const mixPendingEv = await create();
    const mpCan = await proposal(mixPendingEv, 'SP-MP-1');
    const mpPend = await proposal(mixPendingEv, 'SP-MP-2');
    assert.equal((await request('PATCH', `/proposals/${mpCan.id_proposal}/submit`)).status, 200);
    assert.equal((await request('PATCH', `/proposals/${mpCan.id_proposal}/cancel`, { alasan_pembatalan: 'Dibatalkan untuk uji campuran.' })).status, 200);
    assert.equal((await request('PATCH', `/proposals/${mpPend.id_proposal}/submit`)).status, 200);
    check(
      'T-NEW-06 Kasus 1 (Campuran Pending+Cancelled): tetap memblokir DELETE dengan 403',
      (await request('DELETE', `/events/${mixPendingEv.id_event}`)).status === 403
    );

    // Kasus 8: Tanpa proposal, event Aktif dan Selesai berposter lokal -> Hard delete & cleanup poster
    const aktifNoProp = (await request('POST', '/events', upload(fixtures.createSyntheticPngBuffer(), 'aktif-del.png', {
      judul: payload.judul, deskripsi: payload.deskripsi, kategori: payload.kategori,
      target_audiences: payload.target_audiences, tanggal_mulai: payload.tanggal_mulai,
      tanggal_selesai: payload.tanggal_selesai, lokasi: payload.lokasi, estimasi_peserta: payload.estimasi_peserta,
    }))).data;
    assert.equal((await request('PUT', `/events/${aktifNoProp.id_event}`, { status: 'aktif' })).status, 200);
    const delAktif = await request('DELETE', `/events/${aktifNoProp.id_event}`);

    const selesaiNoProp = (await request('POST', '/events', upload(fixtures.createSyntheticPngBuffer(), 'selesai-del.png', {
      judul: payload.judul, deskripsi: payload.deskripsi, kategori: payload.kategori,
      target_audiences: payload.target_audiences, tanggal_mulai: payload.tanggal_mulai,
      tanggal_selesai: payload.tanggal_selesai, lokasi: payload.lokasi, estimasi_peserta: payload.estimasi_peserta,
    }))).data;
    assert.equal((await request('PUT', `/events/${selesaiNoProp.id_event}`, { status: 'aktif' })).status, 200);
    assert.equal((await request('PUT', `/events/${selesaiNoProp.id_event}`, { status: 'selesai' })).status, 200);
    const delSelesai = await request('DELETE', `/events/${selesaiNoProp.id_event}`);
    check(
      'T-NEW-06 Kasus 8 (Tanpa proposal, Aktif/Selesai): hard delete dan bersihkan poster lokal',
      delAktif.status === 200 &&
        delAktif.data?.disposition === 'deleted' &&
        !(await exists(aktifNoProp.poster_event)) &&
        delSelesai.status === 200 &&
        delSelesai.data?.disposition === 'deleted' &&
        !(await exists(selesaiNoProp.poster_event))
    );

    console.log(`Phase ${phase4 ? 4 : 3}: ${checks} checks passed (termasuk T-NEW-06 kandidat Opsi A retensi P3.3).`);
  } finally {
    if (server) await new Promise((resolve) => server.close(resolve));
    await pool.end();
    await admin.query(`DROP DATABASE IF EXISTS \`${database}\``);
    await admin.end();
    assert.ok(path.resolve(media).startsWith(path.resolve(os.tmpdir()) + path.sep));
    assert.ok(path.basename(media).startsWith('spontan-phase3-'));
    await fs.rm(media, { recursive: true, force: true });
  }
}
if (require.main === module) main().catch((error) => { console.error(error); process.exitCode = 1; });
module.exports = main;
