// Closes the realtime sockets of a signed-out device or user, on every API instance
// (through the Redis adapter). app.io is absent in tests and scripts.
export function disconnectDevice(app, deviceId) {
  app.io?.in(`device:${deviceId}`).disconnectSockets(true);
}

export function disconnectUser(app, userId) {
  app.io?.in(`user:${userId}`).disconnectSockets(true);
}
