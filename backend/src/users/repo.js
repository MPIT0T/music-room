// User lookups for the auth routes. password_hash never leaves this layer (see toPublicUser).

export async function findUserByEmail(db, email) {
  const [[row]] = await db.query(
    `SELECT u.id, u.email, u.password_hash, u.email_verified_at, u.display_name, u.avatar_url, u.plan,
            GROUP_CONCAT(o.provider) AS oauth_providers
     FROM users u
     LEFT JOIN oauth_accounts o ON o.user_id = u.id
     WHERE u.email = ?
     GROUP BY u.id`,
    [email],
  );
  return row ?? null;
}

export async function findUserById(db, id) {
  const [[row]] = await db.query(
    `SELECT u.id, u.email, u.password_hash, u.email_verified_at, u.display_name, u.avatar_url, u.plan,
            GROUP_CONCAT(o.provider) AS oauth_providers
     FROM users u
     LEFT JOIN oauth_accounts o ON o.user_id = u.id
     WHERE u.id = ?
     GROUP BY u.id`,
    [id],
  );
  return row ?? null;
}

// The user object sent to the client
export function toPublicUser(row) {
  const oauth = row.oauth_providers ? row.oauth_providers.split(',') : [];
  return {
    id: row.id,
    email: row.email,
    emailVerified: row.email_verified_at != null,
    displayName: row.display_name,
    avatarUrl: row.avatar_url,
    plan: row.plan,
    providers: [...(row.password_hash ? ['password'] : []), ...oauth],
  };
}

// Reads the plan and locks the user row until the transaction ends, so plan checks cannot race
export async function lockPlan(conn, userId) {
  const [[row]] = await conn.query('SELECT plan FROM users WHERE id = ? FOR UPDATE', [userId]);
  return row?.plan ?? null;
}

export async function setPlan(conn, userId, plan) {
  await conn.query('UPDATE users SET plan = ? WHERE id = ?', [plan, userId]);
}
