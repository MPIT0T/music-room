import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { buildApp } from '../src/app.js';
import { limits } from '../src/security/limits.js';

// Integration tests: real MariaDB and Redis (make test). Low limits, rule names unique to this run
const RUN = randomUUID().slice(0, 8);
const LIMIT = 3;
const RULES = ['roomCreate', 'trackAdd', 'vote', 'playbackControl'];

let app;
const users = {};
const tracks = [];

// Records nothing: the events are tested in room-tracks.test.js
const fakeIo = {
  emit: () => {},
  to: () => ({ emit: () => {} }),
  in: () => ({ socketsLeave: () => {}, fetchSockets: async () => [{ id: 'socket' }] }),
};

async function createUser(name) {
  const [[row]] = await app.db.query(
    "INSERT INTO users (display_name, plan) VALUES (?, 'premium') RETURNING id",
    [`rate-${RUN}-${name}`],
  );
  const deviceId = randomUUID();
  await app.db.query(
    "INSERT INTO devices (id, user_id, name, platform) VALUES (?, ?, 'test', 'web')",
    [deviceId, row.id],
  );
  const token = await app.tokens.signAccessToken({ userId: row.id, deviceId });
  return { id: row.id, token };
}

async function createTrack(n) {
  const [[row]] = await app.db.query(
    `INSERT INTO tracks (provider, provider_track_id, title, artist, duration_ms)
     VALUES ('jamendo', ?, ?, 'Test Artist', 180000) RETURNING id`,
    [`rate-${RUN}-${n}`, `Track ${n}`],
  );
  return row.id;
}

before(async () => {
  const low = Object.fromEntries(
    RULES.map((key) => [key, { ...limits[key], name: `${limits[key].name}-${RUN}`, limit: LIMIT }]),
  );
  app = await buildApp({ logger: false, limits: { ...limits, ...low } });
  app.decorate('io', fakeIo);
  for (const name of ['creator', 'owner', 'owner2', 'proposer', 'voter', 'other']) {
    users[name] = await createUser(name);
  }
  for (let i = 0; i <= LIMIT + 1; i++) tracks.push(await createTrack(i));
});

after(async () => {
  const ids = Object.values(users).map((user) => user.id);
  const [rooms] = await app.db.query('SELECT id FROM rooms WHERE owner_id IN (?)', [ids]);
  if (rooms.length) {
    await app.redis.del(
      rooms.flatMap((room) => [`playback:${room.id}`, `playback-device:${room.id}`]),
    );
  }
  await app.db.query('DELETE FROM rooms WHERE owner_id IN (?)', [ids]);
  await app.db.query('DELETE FROM tracks WHERE provider_track_id LIKE ?', [`rate-${RUN}-%`]);
  await app.db.query('DELETE FROM users WHERE id IN (?)', [ids]);
  const keys = (
    await Promise.all(RULES.map((key) => app.redis.keys(`rl:${limits[key].name}-${RUN}:*`)))
  ).flat();
  if (keys.length > 0) await app.redis.del(keys);
  await app.close();
});

const auth = (user) => ({ authorization: `Bearer ${user.token}` });
const createRoom = (user) =>
  app.inject({
    method: 'POST',
    url: '/v1/rooms',
    headers: auth(user),
    payload: { name: `rate-${RUN}` },
  });
const propose = (user, roomId, trackId) =>
  app.inject({
    method: 'POST',
    url: `/v1/rooms/${roomId}/tracks`,
    headers: auth(user),
    payload: { trackId },
  });
const vote = (user, roomId, itemId, method = 'PUT') =>
  app.inject({
    method,
    url: `/v1/rooms/${roomId}/tracks/${itemId}/vote`,
    headers: auth(user),
  });
const skip = (user, roomId) =>
  app.inject({ method: 'POST', url: `/v1/rooms/${roomId}/skip`, headers: auth(user) });

// Rooms the limited users act in. Two owners, so neither reaches roomCreate (LIMIT rooms)
async function newRoom(owner) {
  const res = await createRoom(owner);
  assert.equal(res.statusCode, 201, res.body);
  return res.json();
}

function assertRateLimited(res) {
  assert.equal(res.statusCode, 429, res.body);
  assert.match(res.headers['content-type'], /^application\/problem\+json/);
  assert.equal(res.json().code, 'rate_limited');
  const retryAfter = Number(res.headers['retry-after']);
  assert.ok(retryAfter >= 1, `retry-after: ${res.headers['retry-after']}`);
}

test('room creation is rate limited per user: 429 with Retry-After', async () => {
  for (let i = 0; i < LIMIT; i++) assert.equal((await createRoom(users.creator)).statusCode, 201);

  assertRateLimited(await createRoom(users.creator));
  // Nothing was created by the refused request
  const [[{ n }]] = await app.db.query('SELECT COUNT(*) AS n FROM rooms WHERE owner_id = ?', [
    users.creator.id,
  ]);
  assert.equal(Number(n), LIMIT);
  // Another user keeps his own counter
  assert.equal((await createRoom(users.other)).statusCode, 201);
});

test('proposing a track is rate limited per user, across rooms', async () => {
  const first = await newRoom(users.owner);
  const second = await newRoom(users.owner);

  for (let i = 0; i < LIMIT; i++) {
    const room = i % 2 === 0 ? first : second;
    assert.equal((await propose(users.proposer, room.id, tracks[i])).statusCode, 201);
  }

  assertRateLimited(await propose(users.proposer, second.id, tracks[LIMIT]));
  assert.equal((await propose(users.other, second.id, tracks[LIMIT])).statusCode, 201);
});

test('vote and unvote share one limit per user', async () => {
  const room = await newRoom(users.owner2);
  const item = (await propose(users.owner2, room.id, tracks[0])).json();

  // Toggling: vote, unvote, vote reach the limit together
  assert.equal((await vote(users.voter, room.id, item.id)).statusCode, 204);
  assert.equal((await vote(users.voter, room.id, item.id, 'DELETE')).statusCode, 204);
  assert.equal((await vote(users.voter, room.id, item.id)).statusCode, 204);

  assertRateLimited(await vote(users.voter, room.id, item.id, 'DELETE'));
  assertRateLimited(await vote(users.voter, room.id, item.id));
  assert.equal((await vote(users.other, room.id, item.id)).statusCode, 204);
});

test('skip is rate limited per user (playbackControl)', async () => {
  const room = await newRoom(users.owner2);

  for (let i = 0; i < LIMIT; i++) assert.equal((await skip(users.owner2, room.id)).statusCode, 200);

  assertRateLimited(await skip(users.owner2, room.id));
});
