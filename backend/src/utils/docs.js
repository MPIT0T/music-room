import fastifySwagger from '@fastify/swagger';
import fastifySwaggerUi from '@fastify/swagger-ui';
import { jsonSchemaTransform } from 'fastify-type-provider-zod';
import { limits, MAX_SOCKET_MESSAGE_BYTES, MAX_SOCKETS_PER_USER } from '../security/limits.js';

const perWindow = ({ limit, windowSeconds }) => `${limit} per ${windowSeconds} s`;

// OpenAPI docs at /docs, generated from the zod schemas. The Socket.IO contract is not part of
// OpenAPI, so it is written here and shown at the top of the page. The socket limits are read
// from security/limits.js, so the page cannot drift from them.
const REALTIME_DOC = `
Errors are \`application/problem+json\` (RFC 9457): clients branch on \`code\`.

## Real time (Socket.IO)

Every write goes through this REST API; the socket only pushes what changed.

Events are sent once the write is saved and carry ids, not data: GET what they name again.

Only \`room.playback\` carries the state itself.


- **Connect** with the access token: \`io(url, { auth: { token, client } })\`. \`client\` is optional and
  only logged: \`MusicRoom/<version> (<platform>; <model>)\`. An invalid token is

  refused with the error \`unauthorized\`. An account holds ${MAX_SOCKETS_PER_USER} sockets at most and

  opens ${perWindow(limits.socketConnect)}: past that, the errors are \`too_many_connections\` and

  \`rate_limited\`. Do not retry at once. A message over ${MAX_SOCKET_MESSAGE_BYTES / 1024} KB closes the socket.

  A socket joins the channels of its user and of its device: an event sent to a user reaches

  all of their sockets.


- **subscribe** \`{ roomId }\` with an ack: \`{ ok: true, version }\`, or

  \`{ ok: false, code: 'NOT_FOUND' }\` for a room the user cannot see, or

  \`{ ok: false, code: 'RATE_LIMITED' }\` past ${perWindow(limits.socketSubscribe)}.

  **unsubscribe** \`{ roomId }\` leaves it.


- **room.changed** \`{ roomId, version, change }\`, to the room subscribers. \`change\`:

  \`queue\` (GET /v1/rooms/{id}/tracks again), \`members\` (GET .../members again),
  \`settings\` (GET /v1/rooms/{id} again),

  \`deleted\` (the room is gone, the subscription is closed).


- **rooms.changed** \`{ roomId }\`, when a room is created, deleted, or turned public or

  private: to every socket when the room is or was public, else to its owner's sockets.
  Also to a user's sockets when they are invited to or removed from a room.

  GET /v1/rooms again.


- **room.playback** \`{ roomId, playback, activeDeviceId }\`, to the room subscribers: same

  fields as GET /v1/rooms/{id}/playback (\`playback\` is null when nothing plays).

  While \`playing\`, the position now is \`positionMs + (now - at)\`.


- **room.playback.stop** \`{ roomId }\`, to the device that was playing the room, when the

  owner moves the sound to another device (PUT /v1/rooms/{id}/playback/device): stop playing.


- **friends.changed** \`{ userId, status }\`, to both users: \`userId\` is the other one,

  \`status\` is \`pending\`, \`accepted\` or \`none\`. GET /v1/friends and /v1/friends/requests again.


- **delegations.changed** \`{ deviceId, ownerId, userId, status }\`, to the device owner and

  to the friend (\`userId\`); \`status\` is \`granted\` or \`revoked\`. GET /v1/delegations

  (friend) or /v1/devices/{id}/delegations (owner) again.
`;

export async function registerSwagger(app) {
  await app.register(fastifySwagger, {
    openapi: {
      info: {
        title: 'Music Room API',
        version: '1.0',
        description: REALTIME_DOC,
      },
      components: {
        securitySchemes: {
          bearerAuth: { type: 'http', scheme: 'bearer', bearerFormat: 'JWT' },
        },
      },
    },
    transform: jsonSchemaTransform,
  });

  await app.register(fastifySwaggerUi, { routePrefix: '/docs' });
}
