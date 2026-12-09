// Realtime layer (Socket.IO). Clients only listen: every write goes through the REST API, which
// then emits events. A socket authenticates with its access token, joins user:<id> and
// device:<id>, and subscribes to the rooms it can see. The Redis adapter spans API instances.
import { Server } from 'socket.io';
import { createAdapter } from '@socket.io/redis-adapter';
import { pub, sub, redis } from './redis.js';
import { clientHeader, parseUserAgent } from '../logger.js';
import { MAX_SOCKETS_PER_USER, MAX_SOCKET_MESSAGE_BYTES } from '../security/limits.js';
import { loadVisibleRoom } from '../rooms/guards.js';
import { devBroadcastHandler } from '../dev/socket.js';
import { isDeviceOnline } from '../devices/presence.js';
import { emitPlayback } from '../rooms/events.js';
import { pauseRoomsOfDevice } from '../rooms/playback.js';

const clientContext = (socket) => parseUserAgent(socket.handshake.headers?.['user-agent']);

// Handshake: verifies the access token. Rejections are logged with a cap per IP.
export function authenticateSocket(tokens, log, { rateLimiter, limits } = {}) {
  return async (socket, next) => {
    try {
      const { userId, deviceId } = await tokens.verifyAccessToken(socket.handshake.auth?.token);
      socket.data.userId = userId;
      socket.data.deviceId = deviceId;
      next();
    } catch (err) {
      const logged = await rateLimiter?.consume(limits.socketRejectedLog, socket.handshake.address);
      if (logged?.allowed !== false) {
        log?.warn(
          { ...clientContext(socket), result: 'rejected', reason: err.message },
          'socket handshake rejected',
        );
      }
      next(new Error('unauthorized'));
    }
  };
}

// Caps connections per user: a rate limit, and MAX_SOCKETS_PER_USER open at once
export function limitConnections(io, { rateLimiter, limits, log }) {
  return async (socket, next) => {
    const { userId, deviceId } = socket.data;
    const refuse = (result) => {
      log?.warn(
        { userId, deviceId, ...clientContext(socket), result },
        'socket connection refused',
      );
      next(new Error(result));
    };

    const rate = await rateLimiter?.consume(limits.socketConnect, userId);
    if (rate?.allowed === false) return refuse('rate_limited');

    const open = io.sockets.adapter.rooms.get(`user:${userId}`)?.size ?? 0;
    if (open >= MAX_SOCKETS_PER_USER) return refuse('too_many_connections');
    socket.join(`user:${userId}`);
    next();
  };
}

export function socketSetup(
  httpServer,
  { tokens, db, log, rateLimiter, limits, devTools = false },
) {
  const io = new Server(httpServer, {
    cors: { origin: false },
    maxHttpBufferSize: MAX_SOCKET_MESSAGE_BYTES,
  });
  io.adapter(createAdapter(pub, sub));

  io.use(authenticateSocket(tokens, log, { rateLimiter, limits }));
  io.use(limitConnections(io, { rateLimiter, limits, log }));

  io.on('connection', (socket) => {
    handleConnection(socket, { db, log, rateLimiter, limits });
    if (devTools) socket.on('dev:broadcast', devBroadcastHandler(io, socket));
    socket.on('disconnect', deviceOfflineHandler(io, redis, socket, log));
  });

  io.on('close', () => {});

  return io;
}

// Per-socket setup: joins user:<id> and device:<id>, listens to subscribe / unsubscribe
export function handleConnection(socket, { db, log, rateLimiter, limits }) {
  const { userId, deviceId } = socket.data;
  const socketLog = log?.child({
    socketId: socket.id,
    userId,
    deviceId,
    ...clientContext(socket),
  });
  const connectedAt = Date.now();

  socket.join([`user:${userId}`, `device:${deviceId}`]);
  socketLog?.info({ result: 'ok' }, 'socket connected');

  const allowSubscribe = async () =>
    (await rateLimiter?.consume(limits.socketSubscribe, userId))?.allowed !== false;

  socket.on('subscribe', subscribeHandler(socket, db, socketLog, allowSubscribe));
  socket.on('unsubscribe', unsubscribeHandler(socket, socketLog));
  socket.on('disconnect', (reason) => {
    socketLog?.info({ reason, durationMs: Date.now() - connectedAt }, 'socket disconnected');
  });
}

export function handleSocketClosing(app, io) {
  app.addHook('preClose', async () => {
    io.local.disconnectSockets(true);
  });
  app.addHook('onClose', async () => {
    await io.close();
    await Promise.allSettled([pub.quit(), sub.quit()]);
  });
}

// subscribe { roomId }: joins room:<id> if the user can see the room. Acks { ok, version | code }.
export function subscribeHandler(socket, db, log, allowed = async () => true) {
  return async (payload, ack) => {
    const reply = typeof ack === 'function' ? ack : () => {};
    const roomId = clientHeader(payload?.roomId);
    try {
      if (!(await allowed())) {
        log?.warn({ roomId, result: 'rate_limited' }, 'socket subscribe');
        return reply({ ok: false, code: 'RATE_LIMITED' });
      }
      const visible = await loadVisibleRoom(db, payload?.roomId, socket.data.userId);
      if (visible == null) {
        log?.warn({ roomId, result: 'not_found' }, 'socket subscribe');
        return reply({ ok: false, code: 'NOT_FOUND' });
      }
      socket.join(`room:${visible.room.id}`);
      log?.info({ roomId: visible.room.id, result: 'ok' }, 'socket subscribe');
      reply({ ok: true, version: visible.room.version });
    } catch (err) {
      log?.error({ err, roomId, result: 'error' }, 'socket subscribe');
      reply({ ok: false, code: 'INTERNAL' });
    }
  };
}

// When a device loses its last socket, pauses the rooms it was playing
export function deviceOfflineHandler(io, redis, socket, log) {
  return async () => {
    const { deviceId } = socket.data;
    try {
      if (redis == null || (await isDeviceOnline(io, deviceId))) return;
      for (const { roomId, playback } of await pauseRoomsOfDevice(redis, deviceId)) {
        emitPlayback(io, roomId, playback, deviceId);
        log?.info({ roomId, deviceId }, 'playing device offline, playback paused');
      }
    } catch (err) {
      log?.error({ err, deviceId }, 'pause on disconnect failed');
    }
  };
}

export function unsubscribeHandler(socket, log) {
  return (payload) => {
    const roomId = clientHeader(payload?.roomId);
    if (typeof payload?.roomId !== 'string') {
      log?.warn({ roomId, result: 'invalid' }, 'socket unsubscribe');
      return;
    }
    const channel = `room:${payload.roomId}`;
    const result = socket.rooms.has(channel) ? 'ok' : 'not_subscribed';
    socket.leave(channel);
    log?.info({ roomId, result }, 'socket unsubscribe');
  };
}
