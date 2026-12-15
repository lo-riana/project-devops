const { Pool } = require("pg");

let pool;
let schemaReady;

function logError(msg, err) {
  console.log(
    JSON.stringify({
      timestamp: new Date().toISOString(),
      level: "error",
      msg,
      error: err.message,
    })
  );
}

// The pool is created lazily so the app (and its tests) start without a database.
function getPool() {
  if (!process.env.DATABASE_URL) {
    throw new Error("DATABASE_URL is not set");
  }
  if (!pool) {
    pool = new Pool({
      connectionString: process.env.DATABASE_URL,
      max: 5,
      connectionTimeoutMillis: 2000,
    });
    pool.on("error", (err) => logError("idle database client error", err));
  }
  return pool;
}

function ensureSchema() {
  if (!schemaReady) {
    schemaReady = getPool()
      .query(
        `CREATE TABLE IF NOT EXISTS items (
           id SERIAL PRIMARY KEY,
           name TEXT NOT NULL,
           created_at TIMESTAMPTZ NOT NULL DEFAULT now()
         )`
      )
      .catch((err) => {
        schemaReady = undefined;
        throw err;
      });
  }
  return schemaReady;
}

// Readiness must exercise the same table and columns that /items uses. A bare
// "SELECT 1" stays green when a release ships a broken query, so a rolling
// update would replace healthy pods with broken ones.
async function ping() {
  await ensureSchema();
  await getPool().query("SELECT id, name, created_at FROM items LIMIT 1");
}

async function listItems() {
  await ensureSchema();
  const { rows } = await getPool().query(
    "SELECT id, name, created_at FROM items ORDER BY id DESC LIMIT 50"
  );
  return rows;
}

async function createItem(name) {
  await ensureSchema();
  const { rows } = await getPool().query(
    "INSERT INTO items (name) VALUES ($1) RETURNING id, name, created_at",
    [name]
  );
  return rows[0];
}

module.exports = { ping, listItems, createItem, logError };
