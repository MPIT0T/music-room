// Playback state of a room, stored in Redis only: it changes every few seconds and losing it
// costs a pause, not data. The sound comes out of one device (the "active device").
const key = (roomId) => `playback:${roomId}`;
const TTL_SECONDS = 24 * 60 * 60;

// State of the playing item; a state saved for a previous item is reported as paused at 0
export async function readPlayback(redis, roomId, playing) {
  if (playing == null) return null;
  const raw = await redis.get(key(roomId));
  const saved = raw ? JSON.parse(raw) : null;
  if (saved?.roomTrackId === playing.id) return { ...saved, at: new Date(saved.at) };
  return {
    roomTrackId: playing.id,
    trackId: playing.trackId,
    playing: false,
    positionMs: 0,
    at: new Date(),
  };
}

// `at` is the server time of the write: clients add (now - at) to positionMs while playing
export async function writePlayback(redis, roomId, playing, { playing: isPlaying, positionMs }) {
  const state = {
    roomTrackId: playing.id,
    trackId: playing.trackId,
    playing: isPlaying,
    positionMs,
    at: new Date(),
  };
  await redis.set(key(roomId), JSON.stringify(state), 'EX', TTL_SECONDS);
  return state;
}

export async function clearPlayback(redis, roomId) {
  await redis.del(key(roomId));
}

// Active device of a room, and the reverse index (rooms played by a device) used to pause
// them when the device goes offline
const deviceKey = (roomId) => `playback-device:${roomId}`;
const roomsKey = (deviceId) => `device-rooms:${deviceId}`;

export async function readActiveDevice(redis, roomId) {
  return redis.get(deviceKey(roomId));
}

export async function writeActiveDevice(redis, roomId, deviceId) {
  await redis
    .multi()
    .set(deviceKey(roomId), deviceId, 'EX', TTL_SECONDS)
    .sadd(roomsKey(deviceId), roomId)
    .expire(roomsKey(deviceId), TTL_SECONDS)
    .exec();
}

// Makes the device the player if the room has none (SET NX: the first one wins).
// Returns the active device after the call.
export async function claimActiveDevice(redis, roomId, deviceId) {
  const [[, claimed]] = await redis
    .multi()
    .set(deviceKey(roomId), deviceId, 'EX', TTL_SECONDS, 'NX')
    .exec();
  if (claimed === 'OK') {
    await redis
      .multi()
      .sadd(roomsKey(deviceId), roomId)
      .expire(roomsKey(deviceId), TTL_SECONDS)
      .exec();
    return deviceId;
  }
  return readActiveDevice(redis, roomId);
}

export async function clearActiveDevice(redis, roomId) {
  await redis.del(deviceKey(roomId));
}

// Stops the clock of a playing room. Returns the new state, null if it was not playing.
async function pause(redis, roomId, now) {
  const raw = await redis.get(key(roomId));
  const saved = raw ? JSON.parse(raw) : null;
  if (saved == null || !saved.playing) return null;

  const positionMs = saved.positionMs + Math.max(0, now.getTime() - Date.parse(saved.at));
  const state = { ...saved, playing: false, positionMs, at: now };
  await redis.set(key(roomId), JSON.stringify(state), 'EX', TTL_SECONDS);
  return state;
}

// The playing device leaves the room: paused where it was, and no device plays it any more,
// so a delegate cannot restart it. False if this device was not the playing one.
// shortcut: not atomic with a transfer happening at the same instant, use a Lua script if seen
export async function releaseActiveDevice(redis, roomId, deviceId, now = new Date()) {
  if ((await readActiveDevice(redis, roomId)) !== deviceId) return false;
  await pause(redis, roomId, now);
  await clearActiveDevice(redis, roomId);
  return true;
}

// Called when a device loses its last socket: pauses every room it plays.
// Returns [{ roomId, playback }] for the rooms that changed.
export async function pauseRoomsOfDevice(redis, deviceId, now = new Date()) {
  const roomIds = await redis.smembers(roomsKey(deviceId));
  const paused = [];
  for (const roomId of roomIds) {
    if ((await readActiveDevice(redis, roomId)) !== deviceId) {
      await redis.srem(roomsKey(deviceId), roomId);
      continue;
    }
    const playback = await pause(redis, roomId, now);
    if (playback) paused.push({ roomId, playback });
  }
  return paused;
}
