import { z } from 'zod';
import { safeText } from '../validation.js';

const broadcastPayload = z.object({
  roomId: z.string().max(64),
  text: safeText({ min: 1, max: 500 }),
});

// Development only: lets the playground send a message to every socket subscribed to a room
export function devBroadcastHandler(io, socket) {
  return (payload, ack) => {
    const reply = typeof ack === 'function' ? ack : () => {};
    const parsed = broadcastPayload.safeParse(payload);
    if (!parsed.success) return reply({ ok: false, code: 'INVALID' });

    const { roomId, text } = parsed.data;
    const channel = `room:${roomId}`;
    if (!socket.rooms.has(channel)) return reply({ ok: false, code: 'NOT_SUBSCRIBED' });

    io.to(channel).emit('dev:message', {
      roomId,
      from: socket.data.userId,
      text,
      sentAt: new Date().toISOString(),
    });
    reply({ ok: true });
  };
}
