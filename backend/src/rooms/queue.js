// Vote queue of a room (room_tracks): each item is 'queued', 'playing' or 'played'.
// Order: most votes first, ties go to the item that reached that count first (the date of
// its latest vote), then to the oldest proposal. One vote per user per item.
// listQueue and skip must sort alike: the first item shown is the next one played.
import { withTransaction } from '../db/tx.js';
import { publicTrack } from '../tracks/repo.js';

function toItem(row) {
  return {
    id: row.id,
    status: row.status,
    track: publicTrack({
      id: row.track_id,
      title: row.title,
      artist: row.artist,
      durationMs: row.duration_ms,
      coverUrl: row.cover_url,
    }),
    addedBy: row.added_by,
    votes: Number(row.votes),
    myVote: Boolean(row.my_vote),
    createdAt: row.created_at,
  };
}

// The playing item and the queue, in vote order (played items are history)
export async function listQueue(db, roomId, userId) {
  const [rows] = await db.query(
    `SELECT rt.id, rt.status, rt.added_by, rt.created_at,
            t.id AS track_id, t.title, t.artist, t.duration_ms, t.cover_url,
            (SELECT COUNT(*) FROM votes v WHERE v.room_track_id = rt.id) AS votes,
            EXISTS (SELECT 1 FROM votes v WHERE v.room_track_id = rt.id AND v.user_id = ?) AS my_vote
       FROM room_tracks rt
       JOIN tracks t ON t.id = rt.track_id
      WHERE rt.room_id = ? AND rt.status <> 'played'
      ORDER BY votes DESC,
               (SELECT MAX(v.created_at) FROM votes v WHERE v.room_track_id = rt.id) ASC,
               rt.created_at ASC, rt.id ASC`,
    [userId, roomId],
  );
  const playing = rows.find((row) => row.status === 'playing');
  return {
    playing: playing ? toItem(playing) : null,
    queue: rows.filter((row) => row.status === 'queued').map(toItem),
  };
}

// One item of the room (an item of another room is not found)
export async function findItem(db, roomId, itemId, userId) {
  const [[row]] = await db.query(
    `SELECT rt.id, rt.status, rt.added_by, rt.created_at,
            t.id AS track_id, t.title, t.artist, t.duration_ms, t.cover_url,
            (SELECT COUNT(*) FROM votes v WHERE v.room_track_id = rt.id) AS votes,
            EXISTS (SELECT 1 FROM votes v WHERE v.room_track_id = rt.id AND v.user_id = ?) AS my_vote
       FROM room_tracks rt
       JOIN tracks t ON t.id = rt.track_id
      WHERE rt.id = ? AND rt.room_id = ?`,
    [userId, itemId, roomId],
  );
  return row ? toItem(row) : null;
}

// The playing item, or null
export async function findPlaying(db, roomId) {
  const [[row]] = await db.query(
    "SELECT id, track_id FROM room_tracks WHERE room_id = ? AND status = 'playing'",
    [roomId],
  );
  return row ? { id: row.id, trackId: row.track_id } : null;
}

// Proposes a track. If it is already queued or playing (unique key), returns that item instead,
// with created: false.
export async function addTrack(db, roomId, trackId, userId) {
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const [[row]] = await db.query(
        'INSERT INTO room_tracks (room_id, track_id, added_by) VALUES (?, ?, ?) RETURNING id',
        [roomId, trackId, userId],
      );
      return { item: await findItem(db, roomId, row.id, userId), created: true };
    } catch (err) {
      if (err.code !== 'ER_DUP_ENTRY') throw err;
    }
    const [[existing]] = await db.query(
      'SELECT id FROM room_tracks WHERE room_id = ? AND active_track_id = ?',
      [roomId, trackId],
    );
    if (existing) return { item: await findItem(db, roomId, existing.id, userId), created: false };
  }
  throw new Error('room_tracks: duplicate key without an active row');
}

// Voting twice is a no-op (primary key). Returns whether something changed.
export async function vote(db, itemId, userId) {
  try {
    await db.query('INSERT INTO votes (room_track_id, user_id) VALUES (?, ?)', [itemId, userId]);
    return true;
  } catch (err) {
    if (err.code === 'ER_DUP_ENTRY') return false;
    throw err;
  }
}

export async function unvote(db, itemId, userId) {
  const [result] = await db.query('DELETE FROM votes WHERE room_track_id = ? AND user_id = ?', [
    itemId,
    userId,
  ]);
  return result.affectedRows > 0;
}

export const STALE = Symbol('stale');
// Ends the playing item and starts the most voted one. The room row is locked so concurrent
// skips run one after the other. Returns the new playing item, null if the queue was empty,
// undefined if the room is gone, STALE if expectedItemId is given and no longer plays.
export async function skip(db, roomId, { expectedItemId } = {}) {
  return withTransaction(db, async (conn) => {
    const [[room]] = await conn.query('SELECT id FROM rooms WHERE id = ? FOR UPDATE', [roomId]);
    if (!room) return undefined;

    if (expectedItemId != null) {
      const [[playing]] = await conn.query(
        `SELECT id FROM room_tracks WHERE room_id = ? AND status = 'playing'`,
        [roomId],
      );
      // MariaDB returns UUIDs in lowercase, a client may send capitals
      if (playing?.id !== expectedItemId.toLowerCase()) return STALE;
    }

    await conn.query(
      "UPDATE room_tracks SET status = 'played' WHERE room_id = ? AND status = 'playing'",
      [roomId],
    );
    const [[next]] = await conn.query(
      `SELECT rt.id, rt.track_id
         FROM room_tracks rt
        WHERE rt.room_id = ? AND rt.status = 'queued'
        ORDER BY (SELECT COUNT(*) FROM votes v WHERE v.room_track_id = rt.id) DESC,
                 (SELECT MAX(v.created_at) FROM votes v WHERE v.room_track_id = rt.id) ASC,
                 rt.created_at ASC, rt.id ASC
        LIMIT 1`,
      [roomId],
    );
    if (!next) return null;
    await conn.query("UPDATE room_tracks SET status = 'playing' WHERE id = ?", [next.id]);
    return { id: next.id, trackId: next.track_id };
  });
}
