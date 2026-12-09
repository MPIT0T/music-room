import { setTimeout as sleep } from 'node:timers/promises';

// MariaDB errors after which the whole transaction can safely be replayed
const RETRYABLE = new Set([
  1213, // ER_LOCK_DEADLOCK: the server already rolled the transaction back
  1020, // ER_CHECKREAD: row changed since our snapshot (innodb_snapshot_isolation)
]);

// Runs fn(conn) in a transaction and returns its result, retried on deadlock.
// fn may therefore run several times: it must only use conn, and side effects outside the
// database (socket events, Redis, HTTP) belong after withTransaction returns.
export async function withTransaction(pool, fn, { attempts = 3, backoffMs = 20 } = {}) {
  for (let attempt = 1; ; attempt++) {
    try {
      return await runOnce(pool, fn);
    } catch (err) {
      if (attempt >= attempts || !RETRYABLE.has(err.errno)) throw err;
      await sleep(backoffMs * attempt * (0.5 + Math.random()));
    }
  }
}

async function runOnce(pool, fn) {
  const conn = await pool.getConnection();
  let broken = false;
  try {
    await conn.beginTransaction();
    const res = await fn(conn);
    await conn.commit();
    return res;
  } catch (err) {
    try {
      await conn.rollback();
    } catch {
      broken = true;
    }
    throw err;
  } finally {
    if (broken) conn.destroy();
    else conn.release();
  }
}
