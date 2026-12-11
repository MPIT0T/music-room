// Friendships: one row per pair, stored ordered (user_a < user_b) so a pair has a single row.
// status is 'pending' until the other user sends a request back, then 'accepted'.

export async function areFriends(db, userId, otherId, { lock = false } = {}) {
  if (userId === otherId) {
    return false;
  }
  const sql = lock
    ? `SELECT 1 FROM friendships
     WHERE user_a = LEAST(CAST(? AS UUID), CAST(? AS UUID))
       AND user_b = GREATEST(CAST(? AS UUID), CAST(? AS UUID))
       AND status = 'accepted' 
     FOR UPDATE`
    : `SELECT 1 FROM friendships
     WHERE user_a = LEAST(CAST(? AS UUID), CAST(? AS UUID))
       AND user_b = GREATEST(CAST(? AS UUID), CAST(? AS UUID))
       AND status = 'accepted'`;
  const [rows] = await db.query(sql, [userId, otherId, userId, otherId]);
  return rows.length > 0;
}

// Sends a request, or accepts the one the other user already sent. Returns the new status.
export async function requestOrAccept(conn, userId, otherId) {
  await conn.query(
    `
    INSERT INTO friendships (user_a, user_b, requested_by)
      VALUES (LEAST(CAST(? AS UUID), CAST(? AS UUID)), GREATEST(CAST(? AS UUID), CAST(? AS UUID)), ?)
      ON DUPLICATE KEY UPDATE status = IF(requested_by <> VALUES(requested_by), 'accepted', status)`,
    [userId, otherId, userId, otherId, userId],
  );
  const [[row]] = await conn.query(
    `
    SELECT status from friendships
    WHERE user_a = LEAST(CAST(? AS UUID), CAST(? AS UUID))
      AND user_b = GREATEST(CAST(? AS UUID), CAST(? AS UUID))`,
    [userId, otherId, userId, otherId],
  );
  return row.status;
}

// Unfriend, refuse or cancel a request. Also removes the control delegations between the two.
// Returns null when there was nothing to remove, else the delegations removed, so the caller
// can tell both users.
export async function removeFriendship(conn, userId, otherId) {
  const [result] = await conn.query(
    `
    DELETE FROM friendships
    WHERE user_a = LEAST(CAST(? AS UUID), CAST(? AS UUID))
      AND user_b = GREATEST(CAST(? AS UUID), CAST(? AS UUID))`,
    [userId, otherId, userId, otherId],
  );
  if (result.affectedRows === 0) {
    return null;
  }
  // A multi-table DELETE has no RETURNING: read the rows first, locked until the commit
  const [delegations] = await conn.query(
    `
    SELECT cd.device_id, d.user_id AS owner_id, cd.delegate_user_id
    FROM control_delegations cd
      JOIN devices d ON d.id = cd.device_id
    WHERE (d.user_id = ? AND cd.delegate_user_id = ?)
      OR (d.user_id = ? AND cd.delegate_user_id = ?)
    FOR UPDATE`,
    [userId, otherId, otherId, userId],
  );
  await conn.query(
    `
    DELETE cd from control_delegations cd
      JOIN devices d ON d.id = cd.device_id
    WHERE (d.user_id = ? AND cd.delegate_user_id = ?)
      OR (d.user_id = ? AND cd.delegate_user_id = ?)`,
    [userId, otherId, otherId, userId],
  );
  return delegations.map((row) => ({
    deviceId: row.device_id,
    ownerId: row.owner_id,
    delegateId: row.delegate_user_id,
  }));
}

function toUserSummary(row) {
  return { userId: row.id, displayName: row.display_name, avatarUrl: row.avatar_url };
}

export async function listFriends(db, userId) {
  const [rows] = await db.query(
    `
    SELECT u.id, u.display_name, u.avatar_url
      FROM friendships f
      JOIN users u ON u.id = IF(f.user_a = ?, f.user_b, f.user_a)
    WHERE f.status = 'accepted' AND (f.user_a = ? OR f.user_b = ?)
    ORDER BY u.display_name, u.id`,
    [userId, userId, userId],
  );
  return rows.map(toUserSummary);
}

// Pending requests, split into incoming (sent to me) and outgoing (sent by me)
export async function listRequests(db, userId) {
  const [rows] = await db.query(
    `
    SELECT u.id, u.display_name, u.avatar_url, f.requested_by, f.created_at
      FROM friendships f
      JOIN users u ON u.id = IF(f.user_a = ?, f.user_b, f.user_a)
    WHERE f.status = 'pending' AND (f.user_a = ? OR f.user_b = ?)
    ORDER BY f.created_at DESC`,
    [userId, userId, userId],
  );
  const toRequest = (row) => ({ ...toUserSummary(row), createdAt: row.created_at });
  return {
    incoming: rows.filter((row) => row.requested_by !== userId).map(toRequest),
    outgoing: rows.filter((row) => row.requested_by === userId).map(toRequest),
  };
}

// Search by display name prefix, with the friendship status of each result
export async function searchUsers(db, userId, text, limit) {
  const pattern = text.replace(/[\\%_]/g, '\\$&') + '%';
  const [rows] = await db.query(
    `
    SELECT u.id, u.display_name, u.avatar_url, f.status, f.requested_by
      FROM users u
      LEFT JOIN friendships f
        ON f.user_a = LEAST(u.id, CAST(? AS UUID))
        AND f.user_b = GREATEST(u.id, CAST(? AS UUID))
    WHERE u.display_name LIKE ?
      AND u.id <> ?
      AND u.email_verified_at IS NOT NULL
    ORDER BY u.display_name, u.id
    LIMIT ?`,
    [userId, userId, pattern, userId, limit],
  );
  return rows.map((row) => ({ ...toUserSummary(row), friendship: friendshipOf(row, userId) }));
}

function friendshipOf(row, userId) {
  if (row.status == null) return 'none';
  if (row.status === 'accepted') return 'accepted';
  return row.requested_by === userId ? 'outgoing' : 'incoming';
}
