/**
 * Fixture Terpadu Pengujian Modul 1 & Integrasi Lintas Modul (Phase 1 — Task P1.3)
 *
 * Menyediakan:
 * 1. Injectable Test Clock & helper tanggal kalender relatif (YYYY-MM-DD).
 * 2. Pasangan Akun Uji A (pemilik) & Akun Uji B (isolasi lintas akun).
 * 3. Base fixture Event valid untuk pola mutasi satu field (single-field mutation).
 * 4. Generator berkas sintetis PNG, JPEG, dan PDF (sinkron dengan middleware
 *    eventPosterUpload.js Modul 1 dan proposalDocumentUpload.js Modul 2 Dhyva).
 */
const { mkdir, writeFile } = require('node:fs/promises');
const path = require('node:path');

function formatLocalCalendarDate(date) {
  const year = date.getFullYear();
  const month = String(date.getMonth() + 1).padStart(2, '0');
  const day = String(date.getDate()).padStart(2, '0');
  return `${year}-${month}-${day}`;
}

/**
 * Membuat clock uji deterministik pada zona kalender lokal.
 * @param {string|Date} [reference='2026-12-09'] Tanggal YYYY-MM-DD atau objek Date.
 */
function createTestClock(reference = '2026-12-09') {
  let baseDate;
  if (reference instanceof Date) {
    baseDate = new Date(
      reference.getFullYear(),
      reference.getMonth(),
      reference.getDate(),
      9,
      0,
      0,
      0
    );
  } else if (typeof reference === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(reference)) {
    const [y, m, d] = reference.split('-').map(Number);
    baseDate = new Date(y, m - 1, d, 9, 0, 0, 0);
    if (formatLocalCalendarDate(baseDate) !== reference) {
      throw new Error(`Tanggal clock uji tidak valid: ${reference}`);
    }
  } else {
    throw new Error(`Format clock uji harus YYYY-MM-DD atau Date, diterima: ${reference}`);
  }

  return {
    today: formatLocalCalendarDate(baseDate),
    nowDate: new Date(baseDate.getTime()),
    offsetDays(days) {
      const shifted = new Date(baseDate.getTime());
      shifted.setDate(shifted.getDate() + days);
      return formatLocalCalendarDate(shifted);
    },
  };
}

/**
 * Pasangan Akun A (Pemilik utama) dan Akun B (Penguji isolasi akses antar pengguna).
 */
const TEST_ACCOUNTS = Object.freeze({
  accountA: Object.freeze({
    id_user: 1,
    nama: 'Anggun Uji A',
    email: 'anggun.uji.a@student.unand.ac.id',
    nim: '2411521012',
    program_studi: 'Sistem Informasi',
    password: 'SpontanUjiA2026!',
  }),
  accountB: Object.freeze({
    id_user: 2,
    nama: 'Wanda Uji B',
    email: 'wanda.uji.b@student.unand.ac.id',
    nim: null,
    program_studi: null,
    password: 'SpontanUjiB2026!',
  }),
});

/**
 * Fixture dasar Event Modul 1 yang 100% valid pada clock mana pun.
 * Seluruh skenario negatif wajib memutasi tepat satu field dari objek ini.
 */
function createValidEventPayload(clock, overrides = {}) {
  const activeClock = clock && typeof clock.offsetDays === 'function'
    ? clock
    : createTestClock(clock);

  const base = {
    judul: 'Seminar Nasional AI dan Karir 2026',
    deskripsi: 'Seminar edukasi teknologi terkini untuk mahasiswa dan masyarakat umum di Auditorium Universitas Andalas.',
    kategori: 'Seminar',
    target_audiences: ['Mahasiswa', 'Masyarakat Umum'],
    tanggal_mulai: activeClock.offsetDays(10),
    tanggal_selesai: activeClock.offsetDays(11),
    lokasi: 'Auditorium Universitas Andalas',
    estimasi_peserta: 250,
    poster_event: 'https://images.unsplash.com/photo-1540575467063-178a50c2df87.jpg',
  };

  return { ...base, ...overrides };
}

/**
 * PNG 1x1 piksel valid (header 16-byte PNG + IHDR + IDAT + trailer 12-byte IEND).
 * Lolos pemeriksaan magic-byte ketat di eventPosterUpload.js.
 */
function createSyntheticPngBuffer() {
  return Buffer.from(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRHYAAAAASUVORK5CYII=',
    'base64'
  );
}

/**
 * JPEG minimal valid (SOI ffd8ff + APP0 JFIF + payload + EOI ffd9).
 * Lolos pemeriksaan magic-byte di eventPosterUpload.js.
 */
function createSyntheticJpegBuffer() {
  return Buffer.from(
    'ffd8ffe000104a46494600010100000100010000ffdb004300080606070605080707070909080a0c140d0c0b0b0c1912130f141d1a1f1e1d1a1c1c20242e2720222c231c1c2837292c30313434341f27393d38323c2e333432ffd9',
    'hex'
  );
}

/**
 * Berkas gambar rusak / palsu (berekstensi .png namun byte bukan PNG/JPEG).
 */
function createCorruptImageBuffer() {
  return Buffer.from('BUKAN_FILE_GAMBAR_VALID_SPONTAN_TEST', 'utf8');
}

/**
 * Berkas melebihi batas 5 MB poster event (5 MB + 64 byte).
 */
function createOversizedPosterBuffer() {
  const png = createSyntheticPngBuffer();
  const extra = Buffer.alloc(5 * 1024 * 1024 + 64, 0x00);
  return Buffer.concat([png.subarray(0, 16), extra, png.subarray(-12)]);
}

/**
 * PDF minimal 1 halaman valid (%PDF-1.4 ... %%EOF).
 * Sinkron dengan proposalDocumentUpload.js Modul 2 (Dhyva) & pratinjau dokumen.
 */
function createSyntheticPdfBuffer(label = 'Proposal Uji SPONTAN Phase 1') {
  const safeLabel = String(label).replace(/[()\\\r\n]/g, '').replace(/[^\x20-\x7e]/g, '?');
  const stream = `BT /F1 14 Tf 50 780 Td (${safeLabel}) Tj ET\n`;
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
    `<< /Length ${Buffer.byteLength(stream, 'ascii')} >>\nstream\n${stream}endstream`,
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  let content = '%PDF-1.4\n';
  const offsets = [0];
  for (const [index, object] of objects.entries()) {
    offsets.push(Buffer.byteLength(content, 'ascii'));
    content += `${index + 1} 0 obj\n${object}\nendobj\n`;
  }
  const xref = Buffer.byteLength(content, 'ascii');
  content += 'xref\n0 6\n0000000000 65535 f \n';
  content += offsets.slice(1).map((offset) => `${String(offset).padStart(10, '0')} 00000 n \n`).join('');
  content += `trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  return Buffer.from(content, 'ascii');
}

/**
 * Berkas non-PDF untuk pengujian penolakan unggah dokumen proposal.
 */
function createCorruptPdfBuffer() {
  return Buffer.from('PLAIN_TEXT_NOT_A_PDF_DOCUMENT', 'utf8');
}

/**
 * Menulis berkas media sintetis ke direktori media uji terisolasi.
 */
async function materializeSyntheticMedia(baseMediaDir) {
  const posterDir = path.join(baseMediaDir, 'event-posters');
  const proposalDir = path.join(baseMediaDir, 'proposal-documents');
  await mkdir(posterDir, { recursive: true });
  await mkdir(proposalDir, { recursive: true });

  const posterPngName = 'seed-poster-a3.png';
  const posterJpgName = 'seed-poster-b1.jpg';
  const proposalPendingPdf = 'seed-proposal-a2-pending.pdf';
  const proposalAcceptedPdf = 'seed-proposal-a3-accepted.pdf';

  await writeFile(path.join(posterDir, posterPngName), createSyntheticPngBuffer());
  await writeFile(path.join(posterDir, posterJpgName), createSyntheticJpegBuffer());
  await writeFile(
    path.join(proposalDir, proposalPendingPdf),
    createSyntheticPdfBuffer('Proposal Pending Event A2 - SP001')
  );
  await writeFile(
    path.join(proposalDir, proposalAcceptedPdf),
    createSyntheticPdfBuffer('Proposal Accepted Event A3 - SP002')
  );

  return {
    posterDir,
    proposalDir,
    references: {
      posterPng: `event-posters/${posterPngName}`,
      posterJpg: `event-posters/${posterJpgName}`,
      proposalPendingPdf: `proposal-documents/${proposalPendingPdf}`,
      proposalAcceptedPdf: `proposal-documents/${proposalAcceptedPdf}`,
    },
  };
}

module.exports = {
  formatLocalCalendarDate,
  createTestClock,
  TEST_ACCOUNTS,
  createValidEventPayload,
  createSyntheticPngBuffer,
  createSyntheticJpegBuffer,
  createCorruptImageBuffer,
  createOversizedPosterBuffer,
  createSyntheticPdfBuffer,
  createCorruptPdfBuffer,
  materializeSyntheticMedia,
};
