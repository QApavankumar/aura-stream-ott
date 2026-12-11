const fs = require('fs');
const path = require('path');
const { getPool } = require('./db');

async function runMigrations() {
  const sqlPath = path.resolve(
    __dirname,
    '../../migrations/001_auth_system.sql'
  );
  const sql = fs.readFileSync(sqlPath, 'utf8');
  const pool = getPool();
  await pool.query(sql);
  console.log('[migrate] Applied 001_auth_system.sql successfully.');
}

if (require.main === module) {
  runMigrations()
    .then(() => process.exit(0))
    .catch((err) => {
      console.error('[migrate] Failed:', err.message);
      process.exit(1);
    });
}

module.exports = { runMigrations };
