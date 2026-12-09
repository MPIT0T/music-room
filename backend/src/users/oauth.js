// Google sign-in: finds, links or creates the account (contract, "Règles de liaison").
// 1. Google account already linked: login
// 2. Local account with the same email: linked, unless it has a password set by someone who
//    proved owning the email (the user must log in with it and link from the profile).
//    An unverified local account loses its password (pre-hijacking protection).
// 3. Otherwise a new account, without password
// Runs inside a transaction. Returns an outcome; userId is set when a session may be opened.
export async function signInWithGoogle(conn, { sub, email, emailVerified, name }) {
  const [[linked]] = await conn.query(
    "SELECT user_id FROM oauth_accounts WHERE provider = 'google' AND provider_user_id = ?",
    [sub],
  );
  if (linked) return { outcome: 'login', userId: linked.user_id };

  if (!emailVerified || !email) return { outcome: 'email_not_verified' };

  const [[local]] = await conn.query(
    `SELECT id, email_verified_at, password_hash IS NOT NULL AS has_password,
            (SELECT o.provider_user_id FROM oauth_accounts o
             WHERE o.user_id = users.id AND o.provider = 'google') AS google_sub
     FROM users WHERE email = ? FOR UPDATE`,
    [email],
  );
  if (local) {
    if (local.google_sub === sub) return { outcome: 'login', userId: local.id };
    if (local.google_sub) return { outcome: 'already_linked' };
    if (local.email_verified_at && local.has_password) {
      return { outcome: 'password_login_required' };
    }
    if (!local.email_verified_at) {
      await conn.query(
        'UPDATE users SET password_hash = NULL, email_verified_at = NOW(3) WHERE id = ?',
        [local.id],
      );
      await conn.query('DELETE FROM email_tokens WHERE user_id = ?', [local.id]);
    }
    await linkGoogle(conn, local.id, sub);
    return { outcome: 'linked', userId: local.id };
  }

  const [[created]] = await conn.query(
    'INSERT INTO users (email, email_verified_at, display_name) VALUES (?, NOW(3), ?) RETURNING id',
    [email, name],
  );
  await linkGoogle(conn, created.id, sub);
  return { outcome: 'created', userId: created.id };
}

async function linkGoogle(conn, userId, sub) {
  await conn.query(
    "INSERT INTO oauth_accounts (user_id, provider, provider_user_id) VALUES (?, 'google', ?)",
    [userId, sub],
  );
}
