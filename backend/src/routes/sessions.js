// Sessions: login (email/password or Google), refresh token rotation, logout.
// Each route's behavior is documented in its schema (summary, description), shown in /docs.
import { z } from 'zod';
import { withTransaction } from '../db/tx.js';
import { HttpProblem, problemSchema } from '../errors.js';
import { clearRefresh, openSession, rotateSession } from '../auth/sessions.js';
import { requireAuth } from '../auth/guards.js';
import { verifyGoogleIdToken } from '../auth/google.js';
import { signInWithGoogle } from '../users/oauth.js';
import { disconnectDevice } from '../auth/sockets.js';
import { findUserByEmail, findUserById, toPublicUser } from '../users/repo.js';
import { emailField, safeText } from '../validation.js';
import { tooManyRequests } from '../security/rate-limit.js';

const deviceBody = z.object({
  name: safeText({ min: 1, max: 100 }),
  platform: z.enum(['android', 'ios', 'web']),
  model: safeText({ max: 100 }).optional(),
  appVersion: safeText({ max: 20 }).optional(),
});

const loginBody = z.object({
  email: emailField,
  password: z.string().min(1).max(128),
  device: deviceBody,
  deviceId: z.uuid().nullish(),
});

// Response schemas also filter: a field not listed here can never be sent
const userSchema = z.object({
  id: z.string(),
  email: z.string().nullable(),
  emailVerified: z.boolean(),
  displayName: z.string(),
  avatarUrl: z.string().nullable(),
  plan: z.enum(['free', 'premium']),
  providers: z.array(z.string()),
});

const oauthBody = z.object({
  provider: z.string().max(20),
  idToken: z.string().min(1).max(4096),
  device: deviceBody,
  deviceId: z.uuid().nullish(),
});

const refreshBody = z.object({
  refreshToken: z.string().regex(/^[A-Za-z0-9_-]{43}$/),
});

export const sessionSchema = z.object({
  accessToken: z.string(),
  accessTokenExpiresIn: z.number().int(),
  refreshToken: z.string(),
  refreshTokenExpiresIn: z.number().int(),
  deviceId: z.string(),
  user: userSchema,
});

export default async function sessionsRoutes(app) {
  const loginSchema = {
    tags: ['auth'],
    summary: 'Log in with email and password',
    description:
      'Unknown email, wrong password and Google-only account give the same 401, in the same time. ' +
      'email_not_verified only comes after a correct password. Failures are limited per IP + email, ' +
      'per IP and per email whatever the IP, checked before the password.',
    body: loginBody,
    response: { 200: sessionSchema, 401: problemSchema, 403: problemSchema, 429: problemSchema },
  };

  // Attempts are counted before argon2 runs, so parallel guesses cannot exceed the limit.
  // A successful login gives its attempts back: only failures count in the end.
  app.post('/v1/sessions', { schema: loginSchema }, async (request) => {
    const { email, password, device, deviceId } = request.body;
    const { login, loginIp, loginEmail } = app.limits;
    const pair = `${request.ip}|${email}`;

    const counts = await Promise.all([
      app.rateLimiter.consume(login, pair),
      app.rateLimiter.consume(loginIp, request.ip),
      app.rateLimiter.consume(loginEmail, email),
    ]);
    const blocked = counts.filter((count) => !count.allowed);
    if (blocked.length > 0) {
      await Promise.all([
        app.rateLimiter.refund(login, pair),
        app.rateLimiter.refund(loginIp, request.ip),
        app.rateLimiter.refund(loginEmail, email),
      ]);
      throw tooManyRequests(Math.max(...blocked.map((count) => count.retryAfter)));
    }

    const user = await findUserByEmail(app.db, email);
    if (!(await app.passwords.verify(user?.password_hash ?? null, password))) {
      throw new HttpProblem(401, 'invalid_credentials');
    }
    await Promise.all([
      app.rateLimiter.reset(login, pair),
      app.rateLimiter.refund(loginIp, request.ip),
      app.rateLimiter.reset(loginEmail, email),
    ]);
    if (!user.email_verified_at) throw new HttpProblem(403, 'email_not_verified');

    const session = await withTransaction(app.db, (conn) =>
      openSession(conn, app.tokens, { userId: user.id, device, deviceId }),
    );
    return { ...session, user: toPublicUser(user) };
  });

  const oauthSchema = {
    tags: ['auth'],
    summary: 'Sign in with a Google ID token',
    description:
      'The ID token comes from google_sign_in (serverClientId = web client). 200 for an existing ' +
      'account, 201 when the account is created. A local account with the same verified email is ' +
      'linked; if its email was never verified, its password is removed (pre-hijacking).',
    body: oauthBody,
    response: {
      200: sessionSchema,
      201: sessionSchema,
      400: problemSchema,
      401: problemSchema,
      403: problemSchema,
      409: problemSchema,
      503: problemSchema,
    },
  };

  app.post('/v1/sessions/oauth', { schema: oauthSchema }, async (request, reply) => {
    const { provider, idToken, device, deviceId } = request.body;
    if (provider !== 'google') throw new HttpProblem(400, 'unsupported_provider');
    const claims = await verifyGoogleIdToken(app, request, idToken);

    const result = await signInOnce(claims, { device, deviceId });
    if (result.outcome === 'email_not_verified') {
      throw new HttpProblem(403, 'oauth_email_not_verified');
    }
    if (result.outcome === 'already_linked') throw new HttpProblem(409, 'already_linked');
    if (result.outcome === 'password_login_required') {
      throw new HttpProblem(409, 'password_login_required');
    }

    request.log.info(
      { aud: claims.aud, azp: claims.azp, outcome: result.outcome, userId: result.userId },
      'google sign-in',
    );
    reply.code(result.outcome === 'created' ? 201 : 200);
    return { ...result.session, user: toPublicUser(result.user) };
  });

  // Retried once if two first sign-ins with the same Google account race on a unique key
  async function signInOnce(claims, { device, deviceId }) {
    for (let attempt = 1; ; attempt++) {
      try {
        return await withTransaction(app.db, async (conn) => {
          const account = await signInWithGoogle(conn, claims);
          if (!account.userId) return account;
          const session = await openSession(conn, app.tokens, {
            userId: account.userId,
            device,
            deviceId,
          });
          return { ...account, session, user: await findUserById(conn, account.userId) };
        });
      } catch (err) {
        if (attempt >= 2 || err.errno !== 1062) throw err;
      }
    }
  }

  const refreshSchema = {
    tags: ['auth'],
    summary: 'Exchange a refresh token for a new session',
    description:
      'The refresh token is rotated: the old one stops working. Replaying the previous token ' +
      'within 10 s gives 409 refresh_conflict (two concurrent refreshes); later, it is treated ' +
      'as a theft: 401 refresh_token_reused and the session of that device is revoked.',
    body: refreshBody,
    response: { 200: sessionSchema, 401: problemSchema, 409: problemSchema },
  };

  app.post('/v1/sessions/refresh', { schema: refreshSchema }, async (request) => {
    const result = await withTransaction(app.db, async (conn) => {
      const rotation = await rotateSession(conn, app.tokens, request.body.refreshToken);
      if (rotation.outcome === 'rotated') rotation.user = await findUserById(conn, rotation.userId);
      return rotation;
    });

    if (result.outcome === 'invalid') throw new HttpProblem(401, 'invalid_refresh_token');
    if (result.outcome === 'conflict') throw new HttpProblem(409, 'refresh_conflict');
    if (result.outcome === 'reused') {
      disconnectDevice(app, result.deviceId);
      request.log.warn(
        { userId: result.userId, deviceId: result.deviceId },
        'refresh token reused, device session revoked',
      );
      throw new HttpProblem(401, 'refresh_token_reused');
    }

    return { ...result.session, user: toPublicUser(result.user) };
  });

  const logoutSchema = {
    tags: ['auth'],
    summary: 'Log out this device',
    description:
      'Revokes the refresh token of the device in the access token and closes its sockets. ' +
      'The device stays listed. The access token itself stays valid until it expires (15 min). ' +
      'Idempotent.',
    security: [{ bearerAuth: [] }],
    response: { 204: z.null(), 401: problemSchema },
  };

  app.delete(
    '/v1/sessions/current',
    { schema: logoutSchema, onRequest: requireAuth },
    async (request, reply) => {
      await clearRefresh(app.db, { userId: request.userId, deviceId: request.deviceId });
      disconnectDevice(app, request.deviceId);
      return reply.code(204).send();
    },
  );
}
