// Opt-in test against a local API/MySQL instance (defaults to http://127.0.0.1:5000/api,
// or set SPONTAN_API_BASE_URL + DB_NAME=*_test for an isolated test server).
// Creates only disposable fixtures and removes those exact fixtures afterwards.
const test = require('node:test');
const assert = require('node:assert/strict');
const { randomInt, randomUUID } = require('node:crypto');
const { readFile, unlink } = require('node:fs/promises');
const path = require('node:path');

test('poster multipart persists, can be read again, and stays optional', {
  skip: process.env.SPONTAN_API_INTEGRATION !== '1',
  timeout: 30000,
}, async () => {
  const pool = require('../src/config/database');
  const { posterDirectory } = require('../src/middleware/eventPosterUpload');
  const base = (process.env.SPONTAN_API_BASE_URL || 'http://127.0.0.1:5000/api').replace(/\/+$/, '');
  const email = `poster-test-${randomUUID()}@example.invalid`;
  const password = randomUUID();
  const nim = `99${String(randomInt(10000000, 99999999))}`;
  let created = false;
  let reference;
  const request = async (url, options) => {
    const response = await fetch(url, { ...options, signal: AbortSignal.timeout(10000) });
    const body = await response.json();
    assert.equal(body.success, true, body.message);
    return body;
  };
  try {
    const account = await request(`${base}/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        nama: 'Uji Kamera Poster',
        email,
        password,
        confirm_password: password,
        nim,
        program_studi: 'Sistem Informasi',
      }),
    });
    created = true;
    const headers = { Authorization: `Bearer ${account.token}` };
    const date = new Date(Date.now() + 7 * 86400000).toISOString().slice(0, 10);
    const fields = {
      judul: 'Uji Kamera Poster',
      deskripsi: 'Pengujian unggah foto kamera dan galeri pada kegiatan mahasiswa kampus.',
      kategori: 'Seminar',
      target_audiences: ['Mahasiswa'],
      tanggal_mulai: date,
      tanggal_selesai: date,
      lokasi: 'Ruang Uji',
      estimasi_peserta: 10,
    };
    // A repo-owned valid PNG; no user photo or credentials are read.
    const bytes = await readFile(path.join(__dirname, '../../mobile/assets/images/logo.png'));
    const form = new FormData();
    for (const [key, value] of Object.entries(fields)) {
      form.set(key, Array.isArray(value) ? JSON.stringify(value) : String(value));
    }
    form.set('poster_file', new Blob([bytes], { type: 'image/png' }), 'poster.png');
    const saved = await request(`${base}/events`, { method: 'POST', headers, body: form });
    reference = saved.data.poster_event;
    assert.match(reference, /^event-posters\/[a-f0-9-]{36}\.png$/);
    const reopened = await request(`${base}/events/${saved.data.id_event}`, { headers });
    assert.equal(reopened.data.poster_event, reference);
    const image = await fetch(`${base}/${reference}`);
    assert.equal(image.status, 200);
    assert.equal(image.headers.get('x-content-type-options'), 'nosniff');
    assert.deepEqual(Buffer.from(await image.arrayBuffer()), bytes);
    const [rows] = await pool.query(
      'SELECT poster_event FROM events WHERE id_event = ? AND id_pembuat = ?',
      [saved.data.id_event, account.user.id_user],
    );
    assert.equal(rows[0].poster_event, reference);
    const withoutPhoto = await request(`${base}/events`, {
      method: 'POST',
      headers: { ...headers, 'Content-Type': 'application/json' },
      body: JSON.stringify(fields),
    });
    assert.equal(withoutPhoto.data.poster_event, null);
  } finally {
    try {
      if (created) {
        await pool.query(
          'DELETE e FROM events e JOIN users u ON u.id_user = e.id_pembuat WHERE u.email = ?',
          [email],
        );
        await pool.query('DELETE FROM users WHERE email = ?', [email]);
      }
      if (reference && /^event-posters\/[a-f0-9-]{36}\.png$/.test(reference)) {
        await unlink(path.join(posterDirectory, path.basename(reference))).catch((error) => {
          if (error.code !== 'ENOENT') throw error;
        });
      }
    } finally {
      await pool.end();
    }
  }
});
