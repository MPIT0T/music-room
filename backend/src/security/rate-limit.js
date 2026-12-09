// Fixed-window rate limiter in Redis: one counter per rule and key, expiring with the window.
import { createHash } from 'node:crypto';
import { HttpProblem } from '../errors.js';

// Keys are hashed: Redis never holds emails or IPs in clear
function keyOf(rule, value) {
  return `rl:${rule.name}:${createHash('sha256').update(String(value)).digest('hex')}`;
}

function results(replies) {
  const failed = replies.find(([err]) => err);
  if (failed) throw failed[0];
  return replies.map(([, value]) => value);
}

// consume counts a hit, reset forgets them, refund gives one back, peek reads without counting.
// Fails open: if Redis is down, requests are allowed rather than locking every user out.
export function createRateLimiter(redis, { log } = {}) {
  async function guarded(rule, attempt) {
    try {
      return await attempt();
    } catch (err) {
      log?.error(
        { rule: rule.name, message: err.message },
        'rate limiter unavailable, request allowed',
      );
      return { allowed: true };
    }
  }

  return {
    consume: (rule, value) =>
      guarded(rule, async () => {
        const key = keyOf(rule, value);
        const [count, , ttl] = results(
          await redis.multi().incr(key).expire(key, rule.windowSeconds, 'NX').ttl(key).exec(),
        );
        return count <= rule.limit
          ? { allowed: true }
          : { allowed: false, retryAfter: Math.max(ttl, 1) };
      }),

    reset: (rule, value) =>
      guarded(rule, async () => {
        await redis.del(keyOf(rule, value));
        return { allowed: true };
      }),

    refund: (rule, value) =>
      guarded(rule, async () => {
        const key = keyOf(rule, value);
        if ((await redis.decr(key)) <= 0) await redis.del(key);
        return { allowed: true };
      }),

    peek: (rule, value) =>
      guarded(rule, async () => {
        const key = keyOf(rule, value);
        const [count, ttl] = results(await redis.multi().get(key).ttl(key).exec());
        return Number(count ?? 0) < rule.limit
          ? { allowed: true }
          : { allowed: false, retryAfter: Math.max(ttl, 1) };
      }),
  };
}

export function tooManyRequests(retryAfter) {
  return new HttpProblem(429, 'rate_limited', { headers: { 'retry-after': String(retryAfter) } });
}

// Route hook: 429 once the key given by valueOf(request) is over the limit
export function rateLimit(rule, valueOf) {
  return async (request) => {
    const { allowed, retryAfter } = await request.server.rateLimiter.consume(
      rule,
      valueOf(request),
    );
    if (!allowed) throw tooManyRequests(retryAfter);
  };
}
