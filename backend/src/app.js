import Fastify from 'fastify';
import fastifyCors from '@fastify/cors';
import z from 'zod';
import { registerProblemHandlers } from './errors.js';
import { pool as defaultPool } from './db/pool.js';
import { redis as defaultRedis } from './utils/redis.js';
import { loggerOptions, loggingOptions, registerRequestLogging } from './logger.js';
import { readCorsConfig, readGoogleConfig, readMailConfig, readMusicConfig } from './config.js';
import { JamendoClient } from './music/jamendo.js';
import { createTokenService } from './auth/tokens.js';
import { createGoogleVerifier } from './auth/google.js';
import { registerSwagger } from './utils/docs.js';
import { createMailer } from './mail/mailer.js';
import { passwords as defaultPasswords } from './auth/passwords.js';
import usersRoutes from './routes/users.js';
import roomsRoutes from './routes/rooms.js';
import roomMembersRoutes from './routes/room-members.js';
import roomTracksRoutes from './routes/room-tracks.js';
import tracksRoutes from './routes/tracks.js';
import playgroundRoutes from './dev/playground.js';
import sessionsRoutes from './routes/sessions.js';
import friendsRoutes from './routes/friends.js';
import passwordsRoutes from './routes/passwords.js';
import emailPagesRoutes from './routes/email-pages.js';
import meRoutes from './routes/me.js';
import genresRoutes from './routes/genres.js';
import meOauthRoutes from './routes/me-oauth.js';
import devicesRoutes from './routes/devices.js';
import { createRateLimiter } from './security/rate-limit.js';
import { limits as defaultLimits } from './security/limits.js';
import { serializerCompiler, validatorCompiler } from 'fastify-type-provider-zod';

const healthSchema = {
  tags: ['system'],
  summary: 'Database and Redis status',
  description: 'Polled by Docker and CI healthchecks. No authentication.',
  response: {
    200: z.object({
      status: z.literal('ok'),
      db: z.literal('ok'),
      redis: z.literal('ok'),
    }),
    503: z.object({
      status: z.literal('error'),
      db: z.enum(['ok', 'down']),
      redis: z.enum(['ok', 'down']),
    }),
  },
};

// Builds the Fastify app: shared clients (db, redis, tokens, mailer...) are exposed as app.<name>
// and can be passed in to replace the defaults. The Socket.IO layer is attached later in server.js.
export async function buildApp({
  pool = defaultPool,
  redis = defaultRedis,
  logger = loggerOptions(),
  cors = readCorsConfig(),
  google = readGoogleConfig(),
  googleVerifier = createGoogleVerifier({ audiences: google.audiences }),
  tokens = createTokenService(),
  mailConfig = readMailConfig(),
  mailer,
  passwords = defaultPasswords,
  devTools = process.env.NODE_ENV === 'development',
  limits = defaultLimits,
  rateLimiter,
  music,
} = {}) {
  const app = Fastify({ ...loggingOptions, logger }).withTypeProvider();
  registerRequestLogging(app);
  registerProblemHandlers(app);

  app.decorate('db', pool);
  app.decorate('redis', redis);
  app.decorate('google', google);
  app.decorate('googleVerifier', googleVerifier);
  app.decorate('tokens', tokens);
  app.decorate('mailer', mailer ?? createMailer(mailConfig, { log: app.log }));
  app.decorate('passwords', passwords);
  app.decorate('devTools', devTools);
  app.decorate('limits', limits);
  app.decorate('rateLimiter', rateLimiter ?? createRateLimiter(redis, { log: app.log }));
  app.decorate(
    'music',
    music ?? new JamendoClient({ clientId: readMusicConfig().jamendoClientId, log: app.log }),
  );
  app.addHook('onClose', async () => {
    await Promise.allSettled([pool.end(), redis.quit()]);
  });

  await app.register(fastifyCors, {
    origin: cors.origins.length > 0 ? cors.origins : false,
    methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'],
    allowedHeaders: ['Authorization', 'Content-Type', 'X-Location', 'X-Client'],
    maxAge: 600,
  });

  app.setValidatorCompiler(validatorCompiler);
  app.setSerializerCompiler(serializerCompiler);

  await registerSwagger(app);

  app.get('/health', { logLevel: 'warn', schema: healthSchema }, async (req, reply) => {
    const [db, cache] = await Promise.allSettled([pool.query('SELECT 1'), redis.ping()]);
    const body = {
      status: db.status === 'fulfilled' && cache.status === 'fulfilled' ? 'ok' : 'error',
      db: db.status === 'fulfilled' ? 'ok' : 'down',
      redis: cache.status === 'fulfilled' ? 'ok' : 'down',
    };
    if (body.status === 'ok') return body;

    req.log.error({ db: db.reason?.message, redis: cache.reason?.message }, 'health check failed');
    return reply.code(503).send(body);
  });

  await app.register(usersRoutes);
  await app.register(roomsRoutes);
  await app.register(roomMembersRoutes);
  await app.register(roomTracksRoutes);
  await app.register(tracksRoutes);
  if (devTools) await app.register(playgroundRoutes);
  await app.register(sessionsRoutes);
  await app.register(friendsRoutes);
  await app.register(passwordsRoutes);
  await app.register(emailPagesRoutes);
  await app.register(meRoutes);
  await app.register(genresRoutes);
  await app.register(meOauthRoutes);
  await app.register(devicesRoutes);

  return app;
}
