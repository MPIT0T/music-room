// Realtime events (Socket.IO). Sockets join room:<id> when they subscribe to a room, and
// user:<id> / device:<id> at connection. io is absent in scripts: every call is then a no-op.
const channel = (roomId) => `room:${roomId}`;

// Tells subscribers the room changed; clients reload what `change` names
export function emitRoomChanged(io, room, change) {
  io?.to(channel(room.id)).emit('room.changed', {
    roomId: room.id,
    version: room.version,
    change,
  });
}

// Tells clients a room list changed: a room created, deleted, or turned public or private.
// Every socket when the room is or was public, else only the owner's.
export function emitRoomsChanged(io, room, previous = room) {
  const data = { roomId: room.id };
  if (room.visibility === 'public' || previous.visibility === 'public') {
    io?.emit('rooms.changed', data);
  } else {
    io?.to(`user:${room.ownerId}`).emit('rooms.changed', data);
  }
}

// Tells one user their room list changed: invited to a room, or removed from it. They are
// not subscribed to the room yet (or any more), so room.changed would not reach them.
export function emitRoomsChangedTo(io, userId, roomId) {
  io?.to(`user:${userId}`).emit('rooms.changed', { roomId });
}

// New playback state (null when nothing plays)
export function emitPlayback(io, roomId, playback, activeDeviceId = null) {
  io?.to(channel(roomId)).emit('room.playback', { roomId, playback, activeDeviceId });
}

// Tells a device to stop playing a room (it is no longer the player)
export function emitPlaybackStop(io, roomId, deviceId) {
  io?.to(`device:${deviceId}`).emit('room.playback.stop', { roomId });
}

// Unsubscribes sockets that may no longer see the room
export function closeRoomChannel(io, roomId) {
  io?.in(channel(roomId)).socketsLeave(channel(roomId));
}

export function removeUserFromChannel(io, roomId, userId) {
  io?.in(`user:${userId}`).socketsLeave(channel(roomId));
}

export function keepOnlyUsersInChannel(io, roomId, userIds) {
  io?.in(channel(roomId))
    .except(userIds.map((userId) => `user:${userId}`))
    .socketsLeave(channel(roomId));
}
