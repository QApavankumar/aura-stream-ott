const { Pool } = require('pg');
const env = require('./env');

function createPool() {
  if (!env.databaseUrl) {
    return null;
  }
  return new Pool({
    connectionString: env.databaseUrl,
    ssl: env.databaseSsl ? { rejectUnauthorized: false } : false,
    max: 15,
    idleTimeoutMillis: 30000,
    connectionTimeoutMillis: 10000,
  });
}

let activePool = createPool();

function setPool(customPool) {
  activePool = customPool;
}

function getPool() {
  if (!activePool) {
    throw new Error(
      'PostgreSQL pool is not configured. Set DATABASE_URL in backend/.env.'
    );
  }
  return activePool;
}

async function query(text, params = []) {
  return getPool().query(text, params);
}

async function withTransaction(work) {
  const client = await getPool().connect();
  try {
    await client.query('BEGIN');
    const result = await work(client);
    await client.query('COMMIT');
    return result;
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
}

module.exports = {
  getPool,
  setPool,
  query,
  withTransaction,
};
