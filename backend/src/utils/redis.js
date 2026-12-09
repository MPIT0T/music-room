import Redis from 'ioredis';

// Redis clients: one for commands, pub/sub for the Socket.IO adapter. Each connects on first use.
export const redis = new Redis(process.env.REDIS_URL, {
  maxRetriesPerRequest: 5,
  lazyConnect: true,
});
export const pub = redis.duplicate();
export const sub = redis.duplicate();

for (const [name, client] of Object.entries({ redis, pub, sub })) {
  client.on('error', (err) => console.error(`[redis:${name}]`, err.message));
}

export default redis;
