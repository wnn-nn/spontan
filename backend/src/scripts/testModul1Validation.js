const http = require('node:http');
const express = require('express');

const {
  normalizeInput,
  eventId,
  EventError,
} = require('../controllers/eventController');
const authController = require('../controllers/authController');
const { eventPosterUpload } = require('../middleware/eventPosterUpload');
const { proposalDocumentUpload } = require('../middleware/proposalDocumentUpload');
const {
  createTestClock,
  formatLocalCalendarDate,
  createValidEventPayload,
  createSyntheticPngBuffer,
  createSyntheticJpegBuffer,
  createCorruptImageBuffer,
  createOversizedPosterBuffer,
  createSyntheticPdfBuffer,
  createCorruptPdfBuffer,
} = require('./modul1TestFixtures');

function parseArgs(argv) {
  let clockArg = process.env.TEST_CLOCK || '2026-12-09';
  let skipMultiClock = false;
  let simulateSingleFailure = false;

  for (const arg of argv) {
    if (arg.startsWith('--clock=')) {
      clockArg = arg.slice('--clock='.length).trim();
    } else if (arg === '--skip-multi-clock') {
      skipMultiClock = true;
    } else if (arg === '--simulate-single-failure') {
      simulateSingleFailure = true;
    }
  }
  return { clockArg, skipMultiClock, simulateSingleFailure };
}

function invokeCreateValidation(payload, clock) {
  try {
    const result = normalizeInput(payload, { creating: true, now: clock.nowDate });
    return { valid: true, status: 201, fields: result.fields, audiences: result.audiences };
  } catch (err) {
    if (err instanceof EventError) {
      return { valid: false, status: err.status, message: err.message };
    }
    throw err;
  }
}

function invokeUpdateValidation(payload, currentEvent, clock) {
  try {
    const result = normalizeInput(payload, {
      creating: false,
      current: currentEvent,
      now: clock.nowDate,
    });
    return { valid: true, status: 200, fields: result.fields, audiences: result.audiences };
  } catch (err) {
    if (err instanceof EventError) {
      return { valid: false, status: err.status, message: err.message };
    }
    throw err;
  }
}

async function invokeAuthHandler(handler, body) {
  let capturedStatus = 200;
  let capturedJson = null;
  const req = { body };
  const res = {
    status(code) {
      capturedStatus = code;
      return this;
    },
    json(payload) {
      capturedJson = payload;
      return this;
    },
  };
  await handler(req, res);
  return { status: capturedStatus, body: capturedJson };
}

function runEventValidationSuiteForClock(clock, record, { verbose = true } = {}) {
  const base = createValidEventPayload(clock);
  const tag = `[Clock ${clock.today}]`;

  const resBase = invokeCreateValidation(base, clock);
  record(
    `${tag} Terima baseline event valid dengan poster URL opsional`,
    resBase.valid &&
      resBase.status === 201 &&
      resBase.fields.status === 'draft' &&
      resBase.fields.poster_event === base.poster_event &&
      Array.isArray(resBase.audiences) &&
      resBase.audiences.length === 2,
    JSON.stringify(resBase),
    verbose
  );

  const resNoPoster = invokeCreateValidation({ ...base, poster_event: null }, clock);
  record(
    `${tag} Terima event valid tanpa poster (poster_event = null)`,
    resNoPoster.valid && resNoPoster.fields.poster_event === null && resNoPoster.fields.status === 'draft',
    resNoPoster.message,
    verbose
  );

  const resToday = invokeCreateValidation(
    { ...base, tanggal_mulai: clock.today, tanggal_selesai: clock.today },
    clock
  );
  record(
    `${tag} Terima event dengan tanggal_mulai tepat hari ini (${clock.today})`,
    resToday.valid && resToday.fields.tanggal_mulai === clock.today,
    resToday.message,
    verbose
  );

  const resShortTitle = invokeCreateValidation({ ...base, judul: 'AI' }, clock);
  record(
    `${tag} Tolak judul < 5 karakter (400)`,
    !resShortTitle.valid &&
      resShortTitle.status === 400 &&
      resShortTitle.message.includes('5 hingga 100 karakter'),
    resShortTitle.message,
    verbose
  );

  const resLongTitle = invokeCreateValidation({ ...base, judul: 'A'.repeat(101) }, clock);
  record(
    `${tag} Tolak judul > 100 karakter (400)`,
    !resLongTitle.valid &&
      resLongTitle.status === 400 &&
      resLongTitle.message.includes('5 hingga 100 karakter'),
    resLongTitle.message,
    verbose
  );

  const resSymbolTitle = invokeCreateValidation({ ...base, judul: '.....' }, clock);
  record(
    `${tag} Tolak judul hanya simbol / titik "....." (400)`,
    !resSymbolTitle.valid &&
      resSymbolTitle.status === 400 &&
      resSymbolTitle.message.includes('minimal mengandung 3 huruf alfabet'),
    resSymbolTitle.message,
    verbose
  );

  const resGibberishAlnum = invokeCreateValidation({ ...base, judul: 'hgu7te823t9i' }, clock);
  record(
    `${tag} Tolak judul kombinasi huruf-angka acak "hgu7te823t9i" (400)`,
    !resGibberishAlnum.valid &&
      resGibberishAlnum.status === 400 &&
      resGibberishAlnum.message.includes('acak'),
    resGibberishAlnum.message,
    verbose
  );

  const resGibberishVowels = invokeCreateValidation({ ...base, judul: 'gueiuqoeqvb' }, clock);
  record(
    `${tag} Tolak judul deretan vokal acak "gueiuqoeqvb" (400)`,
    !resGibberishVowels.valid &&
      resGibberishVowels.status === 400 &&
      resGibberishVowels.message.includes('vokal acak'),
    resGibberishVowels.message,
    verbose
  );

  const resShortDesc = invokeCreateValidation({ ...base, deskripsi: 'Deskripsi pendek' }, clock);
  record(
    `${tag} Tolak deskripsi < 20 karakter (400)`,
    !resShortDesc.valid &&
      resShortDesc.status === 400 &&
      resShortDesc.message.includes('minimal harus 20 karakter'),
    resShortDesc.message,
    verbose
  );

  const resLongDesc = invokeCreateValidation({ ...base, deskripsi: 'A'.repeat(3001) }, clock);
  record(
    `${tag} Tolak deskripsi > 3000 karakter (400)`,
    !resLongDesc.valid &&
      resLongDesc.status === 400 &&
      resLongDesc.message.includes('maksimal 3000 karakter'),
    resLongDesc.message,
    verbose
  );

  const resPlaceholderDesc = invokeCreateValidation(
    {
      ...base,
      deskripsi: 'Jelaskan tujuan kegiatan, latar belakang, dan manfaat bagi peserta...',
    },
    clock
  );
  record(
    `${tag} Tolak deskripsi sama dengan teks placeholder bawaan (400)`,
    !resPlaceholderDesc.valid &&
      resPlaceholderDesc.status === 400 &&
      resPlaceholderDesc.message.includes('placeholder'),
    resPlaceholderDesc.message,
    verbose
  );

  const resRepeatCharDesc = invokeCreateValidation(
    { ...base, deskripsi: 'zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz' },
    clock
  );
  record(
    `${tag} Tolak deskripsi huruf berulang berlebihan (400)`,
    !resRepeatCharDesc.valid &&
      resRepeatCharDesc.status === 400 &&
      resRepeatCharDesc.message.includes('karakter berulang'),
    resRepeatCharDesc.message,
    verbose
  );

  const resSmashDesc = invokeCreateValidation(
    { ...base, deskripsi: 'asdfghjkl asdfghjkl asdfghjkl asdfghjkl asdfghjkl' },
    clock
  );
  record(
    `${tag} Tolak deskripsi keyboard row smash (400)`,
    !resSmashDesc.valid &&
      resSmashDesc.status === 400 &&
      resSmashDesc.message.includes('keyboard'),
    resSmashDesc.message,
    verbose
  );

  const resSpamWordsDesc = invokeCreateValidation(
    { ...base, deskripsi: 'seminar seminar seminar seminar seminar seminar seminar' },
    clock
  );
  record(
    `${tag} Tolak deskripsi pengulangan kata berturut-turut (400)`,
    !resSpamWordsDesc.valid &&
      resSpamWordsDesc.status === 400 &&
      resSpamWordsDesc.message.includes('pengulangan kata'),
    resSpamWordsDesc.message,
    verbose
  );

  const resInvalidCat = invokeCreateValidation({ ...base, kategori: 'Konser Musik' }, clock);
  record(
    `${tag} Tolak kategori tidak baku (400)`,
    !resInvalidCat.valid &&
      resInvalidCat.status === 400 &&
      resInvalidCat.message.includes('Kategori event tidak valid'),
    resInvalidCat.message,
    verbose
  );

  const resEmptyAud = invokeCreateValidation({ ...base, target_audiences: [] }, clock);
  record(
    `${tag} Tolak target_audiences kosong (400)`,
    !resEmptyAud.valid &&
      resEmptyAud.status === 400 &&
      resEmptyAud.message.includes('minimal satu target audiens'),
    resEmptyAud.message,
    verbose
  );

  const resPastStart = invokeCreateValidation(
    { ...base, tanggal_mulai: clock.offsetDays(-1) },
    clock
  );
  record(
    `${tag} Tolak tanggal_mulai kemarin (${clock.offsetDays(-1)}) saat create (400)`,
    !resPastStart.valid &&
      resPastStart.status === 400 &&
      resPastStart.message.includes('sebelum hari ini'),
    resPastStart.message,
    verbose
  );

  const resEndBeforeStart = invokeCreateValidation(
    {
      ...base,
      tanggal_mulai: clock.offsetDays(10),
      tanggal_selesai: clock.offsetDays(5),
    },
    clock
  );
  record(
    `${tag} Tolak tanggal_selesai < tanggal_mulai tanpa terhalang cek masa lalu (400)`,
    !resEndBeforeStart.valid &&
      resEndBeforeStart.status === 400 &&
      resEndBeforeStart.message.includes('lebih awal dari tanggal mulai'),
    resEndBeforeStart.message,
    verbose
  );

  const resFakeDate = invokeCreateValidation({ ...base, tanggal_mulai: '2026-02-30' }, clock);
  record(
    `${tag} Tolak tanggal kalender semu 2026-02-30 (400)`,
    !resFakeDate.valid &&
      resFakeDate.status === 400 &&
      resFakeDate.message.includes('YYYY-MM-DD'),
    resFakeDate.message,
    verbose
  );

  const resLowParticipants = invokeCreateValidation({ ...base, estimasi_peserta: 9 }, clock);
  record(
    `${tag} Tolak estimasi_peserta = 9 (< 10) tepat pada aturan peserta (400)`,
    !resLowParticipants.valid &&
      resLowParticipants.status === 400 &&
      resLowParticipants.message.includes('minimal 10'),
    resLowParticipants.message,
    verbose
  );

  const resMinParticipants = invokeCreateValidation({ ...base, estimasi_peserta: 10 }, clock);
  record(
    `${tag} Terima estimasi_peserta = 10 (batas minimum kontrak DEC-M1-05)`,
    resMinParticipants.valid && resMinParticipants.fields.estimasi_peserta === 10,
    resMinParticipants.message,
    verbose
  );

  const resBlankLoc = invokeCreateValidation({ ...base, lokasi: '   ' }, clock);
  record(
    `${tag} Tolak lokasi hanya spasi (400)`,
    !resBlankLoc.valid &&
      resBlankLoc.status === 400 &&
      resBlankLoc.message.includes('Lokasi wajib diisi'),
    resBlankLoc.message,
    verbose
  );

  const resBadPosterUrl = invokeCreateValidation(
    { ...base, poster_event: 'ftp://files.example.test/poster.png' },
    clock
  );
  record(
    `${tag} Tolak poster_event URL non-HTTP/HTTPS (400)`,
    !resBadPosterUrl.valid &&
      resBadPosterUrl.status === 400 &&
      resBadPosterUrl.message.includes('HTTP atau HTTPS'),
    resBadPosterUrl.message,
    verbose
  );

  const historicalCurrent = {
    status: 'aktif',
    tanggal_mulai: clock.offsetDays(-20),
    tanggal_selesai: clock.offsetDays(-19),
  };
  const resEditHistorical = invokeUpdateValidation(
    { judul: 'Evaluasi Seminar Nasional AI 2026', status: 'selesai' },
    historicalCurrent,
    clock
  );
  record(
    `${tag} Terima edit metadata & status pada event historis tanpa mengubah tanggal lampau`,
    resEditHistorical.valid &&
      resEditHistorical.fields.judul === 'Evaluasi Seminar Nasional AI 2026' &&
      resEditHistorical.fields.status === 'selesai' &&
      resEditHistorical.audiences === undefined,
    resEditHistorical.message,
    verbose
  );

  const resBadStatus = invokeUpdateValidation({ status: 'dibekukan' }, historicalCurrent, clock);
  record(
    `${tag} Tolak update status event di luar enum draft/aktif/selesai (400)`,
    !resBadStatus.valid &&
      resBadStatus.status === 400 &&
      resBadStatus.message.includes('Status event tidak valid'),
    resBadStatus.message,
    verbose
  );

  let badIdCaught = false;
  try {
    eventId('abc');
  } catch (err) {
    badIdCaught = err instanceof EventError && err.status === 400;
  }
  record(
    `${tag} Tolak parameter route :id non-numerik dengan EventError 400`,
    badIdCaught && eventId('42') === 42,
    'Validasi eventId gagal',
    verbose
  );
}

async function runRouteMiddlewareAndAuthValidation(clock, record) {
  const badName = await invokeAuthHandler(authController.register, {
    nama: '   ',
    email: 'valid@student.unand.ac.id',
    password: 'password123',
  });
  record(
    '[Auth Handler] Tolak register dengan nama kosong (400)',
    badName.status === 400 && badName.body?.success === false,
    JSON.stringify(badName)
  );

  const badEmail = await invokeAuthHandler(authController.register, {
    nama: 'Anggun Uji',
    email: 'format-email-salah',
    password: 'password123',
  });
  record(
    '[Auth Handler] Tolak register dengan format email tidak valid (400)',
    badEmail.status === 400 && badEmail.body?.message?.includes('email'),
    JSON.stringify(badEmail)
  );

  const shortPass = await invokeAuthHandler(authController.register, {
    nama: 'Anggun Uji',
    email: 'valid@student.unand.ac.id',
    password: '12345',
  });
  record(
    '[Auth Handler] Tolak register dengan password < 6 karakter (400)',
    shortPass.status === 400 && shortPass.body?.message?.includes('minimal 6 karakter'),
    JSON.stringify(shortPass)
  );

  const emptyLogin = await invokeAuthHandler(authController.login, {
    email: '',
    password: '',
  });
  record(
    '[Auth Handler] Tolak login dengan kredensial kosong (400)',
    emptyLogin.status === 400 && emptyLogin.body?.success === false,
    JSON.stringify(emptyLogin)
  );

  const app = express();
  app.post('/test/poster', eventPosterUpload, (req, res) => {
    try {
      const normalized = normalizeInput(req.body || {}, { creating: true, now: clock.nowDate });
      return res.status(201).json({
        success: true,
        extension: req.file ? req.file.extension : null,
        audiences: normalized.audiences,
      });
    } catch (err) {
      if (err instanceof EventError) {
        return res.status(err.status).json({ success: false, message: err.message });
      }
      return res.status(500).json({ success: false, message: err.message });
    }
  });
  app.post('/test/proposal-pdf', proposalDocumentUpload, (req, res) => {
    return res.status(200).json({
      success: true,
      hasFile: Boolean(req.file),
      size: req.file ? req.file.size : 0,
    });
  });

  const server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;

  try {
    const validFields = createValidEventPayload(clock, { poster_event: '' });
    const buildPosterForm = (buffer, filename, extraFields = {}) => {
      const form = new FormData();
      const merged = { ...validFields, ...extraFields };
      for (const [k, v] of Object.entries(merged)) {
        if (k === 'poster_event' && !v) continue;
        form.append(k, Array.isArray(v) ? JSON.stringify(v) : String(v));
      }
      if (buffer) {
        form.append('poster_file', new Blob([buffer]), filename);
      }
      return form;
    };

    const pngRes = await fetch(`${baseUrl}/test/poster`, {
      method: 'POST',
      body: buildPosterForm(createSyntheticPngBuffer(), 'poster.png'),
    });
    const pngBody = await pngRes.json();
    record(
      '[Poster Middleware] Terima unggahan PNG sintetis valid + JSON target_audiences (201)',
      pngRes.status === 201 && pngBody.extension === '.png' && pngBody.audiences?.length === 2,
      JSON.stringify(pngBody)
    );

    const jpgRes = await fetch(`${baseUrl}/test/poster`, {
      method: 'POST',
      body: buildPosterForm(createSyntheticJpegBuffer(), 'poster.jpg'),
    });
    const jpgBody = await jpgRes.json();
    record(
      '[Poster Middleware] Terima unggahan JPEG sintetis valid (201)',
      jpgRes.status === 201 && jpgBody.extension === '.jpg',
      JSON.stringify(jpgBody)
    );

    const corruptRes = await fetch(`${baseUrl}/test/poster`, {
      method: 'POST',
      body: buildPosterForm(createCorruptImageBuffer(), 'palsu.png'),
    });
    const corruptBody = await corruptRes.json();
    record(
      '[Poster Middleware] Tolak berkas .png dengan magic-bytes tidak valid (400)',
      corruptRes.status === 400 && corruptBody.message?.includes('JPG, JPEG, atau PNG'),
      JSON.stringify(corruptBody)
    );

    const bigRes = await fetch(`${baseUrl}/test/poster`, {
      method: 'POST',
      body: buildPosterForm(createOversizedPosterBuffer(), 'terlalu-besar.png'),
    });
    const bigBody = await bigRes.json();
    record(
      '[Poster Middleware] Tolak poster > 5 MB dengan status 413',
      bigRes.status === 413 && bigBody.message?.includes('maksimal 5 MB'),
      JSON.stringify(bigBody)
    );

    const dualRes = await fetch(`${baseUrl}/test/poster`, {
      method: 'POST',
      body: buildPosterForm(createSyntheticPngBuffer(), 'poster.png', {
        poster_event: 'https://example.test/poster.png',
      }),
    });
    const dualBody = await dualRes.json();
    record(
      '[Poster Middleware] Tolak pengiriman poster_file dan URL poster_event bersamaan (400)',
      dualRes.status === 400 && dualBody.message?.includes('foto atau URL'),
      JSON.stringify(dualBody)
    );

    const pdfForm = new FormData();
    pdfForm.append('proposal_file', new Blob([createSyntheticPdfBuffer()]), 'proposal.pdf');
    const pdfRes = await fetch(`${baseUrl}/test/proposal-pdf`, { method: 'POST', body: pdfForm });
    const pdfBody = await pdfRes.json();
    record(
      '[Proposal PDF Sync] Terima berkas PDF sintetis valid (%PDF-1.4) pada middleware Modul 2 (200)',
      pdfRes.status === 200 && pdfBody.hasFile === true && pdfBody.size > 100,
      JSON.stringify(pdfBody)
    );

    const badPdfForm = new FormData();
    badPdfForm.append('proposal_file', new Blob([createCorruptPdfBuffer()]), 'bukan-pdf.pdf');
    const badPdfRes = await fetch(`${baseUrl}/test/proposal-pdf`, {
      method: 'POST',
      body: badPdfForm,
    });
    const badPdfBody = await badPdfRes.json();
    record(
      '[Proposal PDF Sync] Tolak berkas palsu berekstensi .pdf tanpa header %PDF- (400)',
      badPdfRes.status === 400 && badPdfBody.message?.includes('.pdf'),
      JSON.stringify(badPdfBody)
    );
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

async function main() {
  const { clockArg, skipMultiClock, simulateSingleFailure } = parseArgs(process.argv.slice(2));
  const primaryClock = createTestClock(clockArg);

  console.log('=========================================================================');
  console.log(' PENGUJIAN KONTRAK VALIDASI HANDLER & MIDDLEWARE MODUL 1 (PHASE 1 / P1.3)');
  console.log(' Mode Bukti : HANDLER/MIDDLEWARE MURNI (Tanpa Koneksi Database MySQL)');
  console.log(` Clock Utama: ${primaryClock.today}`);
  console.log('=========================================================================\n');

  let passedTests = 0;
  let failedTests = 0;
  let totalTests = 0;

  function record(name, condition, details = '', verbose = true) {
    totalTests++;
    if (condition) {
      passedTests++;
      if (verbose) console.log(`[PASS] ${name}`);
    } else {
      failedTests++;
      console.error(`[FAIL] ${name} -> ${details}`);
    }
  }

  runEventValidationSuiteForClock(primaryClock, record, { verbose: true });

  await runRouteMiddlewareAndAuthValidation(primaryClock, record);

  if (!skipMultiClock) {
    const systemToday = formatLocalCalendarDate(new Date());
    const extraDates = ['2026-09-01', '2026-12-31', '2027-02-28', '2028-02-29', systemToday];
    console.log(`\n--- Verifikasi Stabilitas Lintas Hari (${extraDates.join(', ')}) ---`);
    const beforeMulti = failedTests;
    for (const dateStr of extraDates) {
      runEventValidationSuiteForClock(createTestClock(dateStr), record, { verbose: false });
    }
    const multiFailures = failedTests - beforeMulti;
    console.log(
      multiFailures === 0
        ? `[PASS] Seluruh fixture lolos konsisten pada ${extraDates.length} tanggal kalender berbeda.`
        : `[FAIL] Ditemukan ${multiFailures} kegagalan pada pengujian lintas tanggal.`
    );
  }

  if (simulateSingleFailure) {
    record(
      '[Simulated Failure Check] Kasus gagal tunggal yang disengaja untuk uji exit code 1',
      false,
      'Simulasi kegagalan tunggal aktif (--simulate-single-failure)'
    );
  }

  console.log('\n-------------------------------------------------------------------------');
  console.log(
    `Ringkasan Hasil: ${passedTests}/${totalTests} Lulus, ${failedTests} Gagal ` +
      `(Mode: Handler/Middleware Tanpa DB)`
  );
  console.log('-------------------------------------------------------------------------');

  if (failedTests === 0 && passedTests === totalTests) {
    process.exit(0);
  } else {
    process.exit(1);
  }
}

if (require.main === module) {
  main().catch((err) => {
    console.error('Fatal error saat menjalankan testModul1Validation:', err);
    process.exit(1);
  });
}

module.exports = {
  invokeCreateValidation,
  invokeUpdateValidation,
  runEventValidationSuiteForClock,
};
