// Sessions: one row per device, holding a hashed refresh token. The access token (JWT) is
// short-lived; the refresh token is rotated on each use and a replayed old one revokes the device.
// Every rotated token stays in refresh_history until the next login of the device, so a
// token stolen several rotations ago is still recognized when it comes back.
import { createHash, randomBytes } from 'node:crypto';
import { ACCESS_TOKEN_TTL_SECONDS } from './tokens.js';

export const REFRESH_TOKEN_TTL_SECONDS = 30 * 24 * 60 * 60;
// Two refreshes sent within this delay are a client race, not a theft
export const REFRESH_GRACE_SECONDS = 10;

const sha256 = (value) => createHash('sha256').update(value).digest('hex');

function newRefreshToken() {
  const token = randomBytes(32).toString('base64url');
  return { token, hash: sha256(token) };
}

async function sessionFor(tokens, { userId, deviceId, refreshToken }) {
  return {
    accessToken: await tokens.signAccessToken({ userId, deviceId }),
    accessTokenExpiresIn: ACCESS_TOKEN_TTL_SECONDS,
    refreshToken,
    refreshTokenExpiresIn: REFRESH_TOKEN_TTL_SECONDS,
    deviceId,
  };
}

// Opens a session: reuses the device row when deviceId is one of the user's devices
// (another user's id is silently ignored), otherwise creates one. Runs inside a transaction.
export async function openSession(conn, tokens, { userId, device, deviceId }) {
  const refresh = newRefreshToken();
  const fields = [device.name, device.platform, device.model ?? null, device.appVersion ?? null];

  let id = null;
  if (deviceId) {
    const [result] = await conn.query(
      `UPDATE devices
       SET name = ?, platform = ?, model = ?, app_version = ?,
           refresh_hash = ?, previous_refresh_hash = NULL, rotated_at = NULL,
           refresh_expires_at = NOW(3) + INTERVAL ? SECOND, last_seen_at = NOW(3)
       WHERE id = ? AND user_id = ?`,
      [...fields, refresh.hash, REFRESH_TOKEN_TTL_SECONDS, deviceId, userId],
    );
    if (result.affectedRows === 1) {
      id = deviceId;
      // A new login starts a new token family: the old tokens are now just unknown
      await conn.query('DELETE FROM refresh_history WHERE device_id = ?', [id]);
    }
  }
  if (!id) {
    const [[row]] = await conn.query(
      `INSERT INTO devices
         (id, user_id, name, platform, model, app_version, refresh_hash, refresh_expires_at, last_seen_at)
       VALUES (uuid_v7(), ?, ?, ?, ?, ?, ?, NOW(3) + INTERVAL ? SECOND, NOW(3))
       RETURNING id`,
      [userId, ...fields, refresh.hash, REFRESH_TOKEN_TTL_SECONDS],
    );
    id = row.id;
  }

  return sessionFor(tokens, { userId, deviceId: id, refreshToken: refresh.token });
}

// Rotates a refresh token (row locked FOR UPDATE, so concurrent refreshes are serialized).
// Returns an outcome instead of throwing, so the "reused" revocation gets committed:
// - rotated: new session; the old token is kept as previous_refresh_hash
// - conflict: the previous token, replayed within the grace window
// - reused: the previous token replayed later, or an older one (refresh_history): theft
//   suspected, the device is signed out
// - invalid: unknown, expired or revoked
export async function rotateSession(conn, tokens, refreshToken) {
  const hash = sha256(refreshToken);
  const [[row]] = await conn.query(
    `SELECT id, user_id,
            refresh_hash = ? AS is_current,
            refresh_expires_at > NOW(3) AS is_live,
            rotated_at > NOW(3) - INTERVAL ? SECOND AS in_grace
     FROM devices
     WHERE refresh_hash = ? OR previous_refresh_hash = ?
     LIMIT 1
     FOR UPDATE`,
    [hash, REFRESH_GRACE_SECONDS, hash, hash],
  );
  if (!row) return replayOfOlderToken(conn, hash);
  const ids = { userId: row.user_id, deviceId: row.id };

  if (!row.is_current) {
    if (row.in_grace) return { outcome: 'conflict', ...ids };
    await clearRefresh(conn, ids);
    return { outcome: 'reused', ...ids };
  }
  if (!row.is_live) return { outcome: 'invalid' };

  const refresh = newRefreshToken();
  await conn.query(
    `UPDATE devices
     SET previous_refresh_hash = refresh_hash, refresh_hash = ?, rotated_at = NOW(3),
         refresh_expires_at = NOW(3) + INTERVAL ? SECOND, last_seen_at = NOW(3)
     WHERE id = ?`,
    [refresh.hash, REFRESH_TOKEN_TTL_SECONDS, row.id],
  );
  // The token just used becomes previous_refresh_hash and joins the history (pruned past
  // the refresh lifetime: such a token could not be used anyway)
  await conn.query('INSERT INTO refresh_history (hash, device_id) VALUES (?, ?)', [hash, row.id]);
  await conn.query(
    'DELETE FROM refresh_history WHERE device_id = ? AND retired_at < NOW(3) - INTERVAL ? SECOND',
    [row.id, REFRESH_TOKEN_TTL_SECONDS],
  );
  return {
    outcome: 'rotated',
    ...ids,
    session: await sessionFor(tokens, { ...ids, refreshToken: refresh.token }),
  };
}

// A token rotated away two or more refreshes ago: whoever holds the current one may be a
// thief, so the device is signed out (nothing to do if it already is)
async function replayOfOlderToken(conn, hash) {
  const [[row]] = await conn.query(
    `SELECT d.id, d.user_id, d.refresh_hash IS NOT NULL AS signed_in
     FROM refresh_history h JOIN devices d ON d.id = h.device_id
     WHERE h.hash = ?
     FOR UPDATE`,
    [hash],
  );
  if (!row?.signed_in) return { outcome: 'invalid' };
  const ids = { userId: row.user_id, deviceId: row.id };
  await clearRefresh(conn, ids);
  return { outcome: 'reused', ...ids };
}

// Signs a device out (logout, theft detection). The device row itself is kept.
export async function clearRefresh(db, { userId, deviceId }) {
  await db.query(
    `UPDATE devices
     SET refresh_hash = NULL, previous_refresh_hash = NULL, refresh_expires_at = NULL, rotated_at = NULL
     WHERE id = ? AND user_id = ?`,
    [deviceId, userId],
  );
}

// Signs out every device of a user, optionally but one (password change).
// Returns the revoked device ids, so their sockets can be closed after the commit.
export async function revokeUserSessions(conn, userId, { exceptDeviceId = null } = {}) {
  const [rows] = await conn.query(
    'SELECT id FROM devices WHERE user_id = ? AND (? IS NULL OR id <> ?) FOR UPDATE',
    [userId, exceptDeviceId, exceptDeviceId],
  );
  const ids = rows.map((row) => row.id);
  if (ids.length > 0) {
    await conn.query(
      `UPDATE devices
       SET refresh_hash = NULL, previous_refresh_hash = NULL, refresh_expires_at = NULL, rotated_at = NULL
       WHERE id IN (?)`,
      [ids],
    );
  }
  return ids;
}
