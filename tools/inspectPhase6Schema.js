// Read-only schema evidence from the existing LOCAL synthetic QA database.
const path = require('node:path');
const fs = require('node:fs/promises');
const mysql = require('../backend/node_modules/mysql2/promise');
require('../backend/node_modules/dotenv').config({ path: path.resolve(__dirname, '../backend/.env') });
const { databaseOptions } = require('../backend/src/config/databaseOptions');

async function main() {
  const host = process.env.DB_HOST || 'localhost';
  if (!['localhost', '127.0.0.1', '::1'].includes(host)) throw new Error('This evidence collector accepts local Laragon only; cloud gate is separate');
  const database = 'spontan_phase5_android_test';
  const db = await mysql.createConnection({
    ...databaseOptions(), database,
  });
  try {
    const [[server]] = await db.query('SELECT VERSION() AS version, @@sql_mode AS sql_mode, @@character_set_database AS charset, @@collation_database AS collation');
    const [tables] = await db.query('SELECT TABLE_NAME, ENGINE, TABLE_COLLATION FROM information_schema.TABLES WHERE TABLE_SCHEMA = ? ORDER BY TABLE_NAME', [database]);
    const [columns] = await db.query('SELECT TABLE_NAME, COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE, COLUMN_DEFAULT, EXTRA FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = ? ORDER BY TABLE_NAME, ORDINAL_POSITION', [database]);
    const [indexes] = await db.query('SELECT TABLE_NAME, INDEX_NAME, NON_UNIQUE, SEQ_IN_INDEX, COLUMN_NAME FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = ? ORDER BY TABLE_NAME, INDEX_NAME, SEQ_IN_INDEX', [database]);
    const [foreign_keys] = await db.query('SELECT CONSTRAINT_NAME, TABLE_NAME, REFERENCED_TABLE_NAME, UPDATE_RULE, DELETE_RULE FROM information_schema.REFERENTIAL_CONSTRAINTS WHERE CONSTRAINT_SCHEMA = ? ORDER BY TABLE_NAME, CONSTRAINT_NAME', [database]);
    const report = { source: 'local synthetic QA schema; not TiDB acceptance', captured_at: new Date().toISOString(), database, server, tables, columns, indexes, foreign_keys, rows_or_credentials_exported: false };
    const destination = path.resolve(__dirname, '../docs/phase6/LOCAL_SCHEMA_REVIEW.json');
    await fs.mkdir(path.dirname(destination), { recursive: true });
    await fs.writeFile(destination, JSON.stringify(report, null, 2) + '\n');
    console.log(JSON.stringify({ database, tables: tables.length, foreign_keys: foreign_keys.length, row_data_exported: false }));
  } finally { await db.end(); }
}
main().catch((error) => { console.error('[SchemaReview]', error.code || error.name); process.exitCode = 1; });
