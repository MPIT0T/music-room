// Closes the realtime sockets of a signed-out device or user, on every API instance
// (through the Redis adapter). Without app.io (scripts), it does nothing.
export function disconnectDevice(app, deviceId) {
  app.io?.in(`device:${deviceId}`).disconnectSockets(true);
}

export function disconnectUser(app, userId) {
  app.io?.in(`user:${userId}`).disconnectSockets(true);
}
