import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import { safeText } from '../validation.js';

// Development only: a page to try the API by hand at /dev. It mints access tokens without
// a password, so buildApp never registers it in production.
export default async function playgroundRoutes(app) {
  const pageUrl = new URL('./playground.html', import.meta.url);
  await readFile(pageUrl);

  app.get('/dev', { schema: { hide: true } }, async (request, reply) =>
    reply
      .type('text/html; charset=utf-8')
      .header('cache-control', 'no-store')
      .send(await readFile(pageUrl, 'utf8')),
  );

  const devUserBody = z.object({ displayName: safeText({ min: 1, max: 50 }) });

  // Creates a user with no email or password and returns a token for it
  app.post('/dev/users', { schema: { hide: true, body: devUserBody } }, async (request, reply) => {
    const [[user]] = await app.db.query(
      'INSERT INTO users (display_name) VALUES (?) RETURNING id, display_name, plan',
      [request.body.displayName],
    );
    const accessToken = await app.tokens.signAccessToken({
      userId: user.id,
      deviceId: randomUUID(),
    });
    return reply.code(201).send({
      user: { id: user.id, displayName: user.display_name, plan: user.plan },
      accessToken,
    });
  });

  // New token for an existing dev user
  app.post(
    '/dev/users/:id/token',
    { schema: { hide: true, params: z.object({ id: z.uuid() }) } },
    async (request, reply) => {
      const [[user]] = await app.db.query('SELECT id FROM users WHERE id = ?', [request.params.id]);
      if (user == null) return reply.code(404).send({ code: 'not_found' });
      const accessToken = await app.tokens.signAccessToken({
        userId: user.id,
        deviceId: randomUUID(),
      });
      return { accessToken };
    },
  );
}
