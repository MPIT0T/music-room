// Sign-up and email verification. Answers never reveal whether an email has an account:
// same status and same timing for known and unknown emails.
import { z } from 'zod';
import { withTransaction } from '../db/tx.js';
import { dbErrorProblem } from '../db/errors.js';
import { HttpProblem, problemSchema } from '../errors.js';
import { consumeEmailToken, issueEmailToken } from '../auth/email-tokens.js';
import { emailField, safeText } from '../validation.js';
import { rateLimit } from '../security/rate-limit.js';
import { sendInBackground } from '../mail/background.js';

const accepted = z
  .null()
  .describe('Always 202 with an empty body, whether the email exists or not');

const signupBody = z.object({
  email: emailField,
  password: z.string().min(8).max(128),
  displayName: safeText({ min: 1, max: 50 }),
});

// Format of the tokens made by issueEmailToken
const verifyBody = z.object({ token: z.string().regex(/^[A-Za-z0-9_-]{43}$/) });

const resendBody = z.object({ email: emailField });

export default async function usersRoutes(app) {
  const signupSchema = {
    tags: ['auth'],
    summary: 'Sign up with email and password',
    description:
      'Sends a verification link, or an "already registered" notice when the email exists. ' +
      'Same answer in both cases, so the route cannot be used to test which emails have an account.',
    body: signupBody,
    response: { 202: accepted, 429: problemSchema },
  };
  const signupLimit = rateLimit(app.limits.signup, (request) => request.ip);

  app.post(
    '/v1/users',
    { schema: signupSchema, preHandler: signupLimit },
    async (request, reply) => {
      const { email, password, displayName } = request.body;
      const passwordHash = await app.passwords.hash(password);

      let token;
      try {
        token = await withTransaction(app.db, async (conn) => {
          const [[user]] = await conn.query(
            'INSERT INTO users (email, password_hash, display_name) VALUES (?, ?, ?) RETURNING id',
            [email, passwordHash, displayName],
          );
          return issueEmailToken(conn, user.id, 'verify_email');
        });
      } catch (err) {
        if (dbErrorProblem(err)?.code !== 'email_taken') throw err;
      }

      // The email has an account. Not verified yet (confirmation lost, or a double tap):
      // a new link, as resend would send, rather than "you already have an account" with no
      // way in. Only the owner of the address reads either email, so nothing leaks.
      // It shares resend's counter (1 a minute per email): signing up again and again must
      // not flood the inbox nor keep killing the link the owner is about to click.
      let sending;
      if (token) {
        sending = app.mailer.sendVerifyEmail(email, { displayName, token });
      } else {
        const [[unverified]] = await app.db.query(
          'SELECT id, display_name FROM users WHERE email = ? AND email_verified_at IS NULL',
          [email],
        );
        if (unverified == null) {
          sending = app.mailer.sendAlreadyRegistered(email);
        } else if ((await app.rateLimiter.consume(app.limits.resendVerification, email)).allowed) {
          const fresh = await withTransaction(app.db, (conn) =>
            issueEmailToken(conn, unverified.id, 'verify_email'),
          );
          sending = app.mailer.sendVerifyEmail(email, {
            displayName: unverified.display_name,
            token: fresh,
          });
        }
      }
      if (sending) sendInBackground(request, sending, 'signup');

      return reply.code(202).send();
    },
  );

  const verifySchema = {
    tags: ['auth'],
    summary: 'Confirm an email address with the token from the email link',
    description: 'Single use. Unknown, expired or already used token: 400 invalid_token.',
    body: verifyBody,
    response: { 204: z.null().describe('Email verified') },
  };

  app.post('/v1/users/verify-email', { schema: verifySchema }, async (request, reply) => {
    const verified = await withTransaction(app.db, async (conn) => {
      const userId = await consumeEmailToken(conn, request.body.token, 'verify_email');
      if (!userId) return false;
      await conn.query(
        'UPDATE users SET email_verified_at = COALESCE(email_verified_at, NOW(3)) WHERE id = ?',
        [userId],
      );
      return true;
    });
    if (!verified) throw new HttpProblem(400, 'invalid_token');
    return reply.code(204).send();
  });
  const resendSchema = {
    tags: ['auth'],
    summary: 'Send a new verification link',
    description:
      'Always 202. At most one request per minute per email, counted whether the account ' +
      'exists or not, so neither the 202 nor the 429 tells which emails have an account.',
    body: resendBody,
    response: { 202: accepted, 429: problemSchema },
  };
  const resendLimit = rateLimit(app.limits.resendVerification, (request) => request.body.email);

  app.post(
    '/v1/users/verify-email/resend',
    { schema: resendSchema, preHandler: resendLimit },
    async (request, reply) => {
      const { email } = request.body;
      const [[user]] = await app.db.query(
        'SELECT id, display_name FROM users WHERE email = ? AND email_verified_at IS NULL',
        [email],
      );
      if (user) {
        const token = await withTransaction(app.db, (conn) =>
          issueEmailToken(conn, user.id, 'verify_email'),
        );
        sendInBackground(
          request,
          app.mailer.sendVerifyEmail(email, { displayName: user.display_name, token }),
          'resend',
        );
      }
      return reply.code(202).send();
    },
  );
}
