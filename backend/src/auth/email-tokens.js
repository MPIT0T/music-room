// Single-use links sent by email (verify email, reset password). Only their hash is stored.
import { createHash, randomBytes } from 'node:crypto';

const TTL_SECONDS = { verify_email: 24 * 60 * 60, reset_password: 60 * 60 };

const sha256 = (value) => createHash('sha256').update(value).digest('hex');

// Creates a new link token, revoking the previous one of the same type
export async function issueEmailToken(conn, userId, type) {
  const token = randomBytes(32).toString('base64url');
  await conn.query('DELETE FROM email_tokens WHERE user_id = ? AND type = ?', [userId, type]);
  await conn.query(
    'INSERT INTO email_tokens (token_hash, user_id, type, expires_at) VALUES (?, ?, ?, NOW(3) + INTERVAL ? SECOND)',
    [sha256(token), userId, type, TTL_SECONDS[type]],
  );
  return token;
}

// Uses up a token (DELETE ... RETURNING, so two racing requests cannot both use it).
// Returns the user id, or null for an unknown, expired or already used token.
export async function consumeEmailToken(conn, token, type) {
  const [rows] = await conn.query(
    'DELETE FROM email_tokens WHERE token_hash = ? AND type = ? RETURNING user_id, expires_at > NOW(3) AS valid',
    [sha256(token), type],
  );
  return rows[0]?.valid ? rows[0].user_id : null;
}

// Drops the pending links of a type (a password changed in the app: a reset link sent
// before must not set another one afterwards)
export async function revokeEmailTokens(conn, userId, type) {
  await conn.query('DELETE FROM email_tokens WHERE user_id = ? AND type = ?', [userId, type]);
}
