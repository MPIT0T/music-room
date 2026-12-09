import { HttpProblem } from '../errors.js';
import { tooManyRequests } from '../security/rate-limit.js';

// Asks for the current password before a sensitive change (new password, new login method):
// a stolen access token alone must not be enough. Rate limited before argon2 runs.
// Errors: 409 no_password, 429 too many tries, 401 invalid_credentials.
export async function confirmCurrentPassword(app, userId, currentPassword) {
  const [[user]] = await app.db.query('SELECT password_hash FROM users WHERE id = ?', [userId]);
  if (!user?.password_hash) throw new HttpProblem(409, 'no_password');

  const rule = app.limits.changePassword;
  const { allowed, retryAfter } = await app.rateLimiter.consume(rule, userId);
  if (!allowed) {
    await app.rateLimiter.refund(rule, userId);
    throw tooManyRequests(retryAfter);
  }
  if (!(await app.passwords.verify(user.password_hash, currentPassword))) {
    throw new HttpProblem(401, 'invalid_credentials');
  }
  await app.rateLimiter.reset(rule, userId);
}
