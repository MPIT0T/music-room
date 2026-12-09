import { HttpProblem } from '../errors.js';

// Authorization: Bearer <token> (RFC 6750)
const BEARER = /^Bearer ([A-Za-z0-9._~+/-]+=*)$/i;

const unauthorized = () =>
  new HttpProblem(401, 'unauthorized', { headers: { 'www-authenticate': 'Bearer' } });

// preHandler for protected routes: checks the access token and sets request.userId / deviceId
export async function requireAuth(request, reply) {
  const match = BEARER.exec(request.headers.authorization ?? '');
  if (!match) throw unauthorized();

  try {
    const { userId, deviceId } = await request.server.tokens.verifyAccessToken(match[1]);
    request.userId = userId;
    request.deviceId = deviceId;
    request.log = request.log.child({ userId, deviceId });
    reply.log = request.log;
  } catch (err) {
    request.log.debug({ reason: err.message }, 'access token rejected');
    throw unauthorized();
  }
}
