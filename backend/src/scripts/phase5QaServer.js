// Dedicated manual Android QA runtime. Never resets the development database.
const path = require('node:path');
const fs = require('node:fs/promises');
const bcrypt = require('bcryptjs');
require('dotenv').config();

const database = 'spontan_phase5_android_test';
const root = path.resolve(__dirname, '../../../.phase4-build/phase5-qa');
process.env.DB_NAME = database;
process.env.PORT = '5059';
process.env.APP_ENV = 'test';
process.env.NODE_ENV = 'test';
process.env.JWT_SECRET = 'phase5-local-qa-synthetic-account-secret-only';
process.env.ENABLE_DEV_DIAGNOSTICS = 'false';
process.env.ENABLE_TEST_TOOLS = 'false';
process.env.ENABLE_DEV_SEED = 'false';
process.env.EVENT_POSTER_DIR = path.join(root, 'event-posters');
process.env.PROPOSAL_DOC_DIR = path.join(root, 'proposal-documents');

async function main() {
  await fs.mkdir(root, { recursive: true });
  const pool = require('../config/database');
  await require('./initDb')();
  for (const [index, label] of ['A', 'B'].entries()) {
    const email = `qa.phase5.${label.toLowerCase()}@test.invalid`;
    const [rows] = await pool.query('SELECT id_user FROM users WHERE email = ?', [email]);
    if (!rows.length) await pool.query(
      'INSERT INTO users (nama,email,password_hash,nim,program_studi) VALUES (?,?,?,?,?)',
      [`QA Phase Five ${label}`, email, await bcrypt.hash('Phase5Android!2026', 10), `951234560${index}`, 'Sistem Informasi']
    );
  }
  console.log('[Phase5QA] Synthetic-only database and media ready; production REST routes, simulator disabled.');
  require('../server').startServer({ host: '127.0.0.1' });
}
main().catch((error) => { console.error('[Phase5QA]', error.code || error.name); process.exitCode = 1; });
