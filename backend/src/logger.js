// Logging (pino): secrets are redacted, URLs never logged (only the route), and every line of a
// request carries the client context (platform, model, app version) and a request id.
import { randomUUID } from 'node:crypto';
import { LogController } from 'fastify';

const MAX_HEADER_LENGTH = 64;
const SECRET_KEYS = [
  'authorization',
  'cookie',
  'password',
  'token',
  'accessToken',
  'access_token',
  'refresh',
  'refreshToken',
  'refresh_token',
  'idToken',
  'id_token',
];

// Secret keys are redacted at the root and up to 3 levels deep
const redactPaths = [
  'body',
  '*.body',
  'res.headers["set-cookie"]',
  ...SECRET_KEYS.flatMap((key) => [key, `*.${key}`, `*.*.${key}`, `*.*.*.${key}`]),
];

// Client headers are untrusted: first value only, printable ASCII, bounded length
export function clientHeader(value) {
  const first = Array.isArray(value) ? value[0] : value;
  const clean = typeof first === 'string' ? first.replace(/[^\x20-\x7E]/g, '').trim() : '';
  return clean === '' ? 'unknown' : clean.slice(0, MAX_HEADER_LENGTH);
}

// Sent by our apps: "MusicRoom/<version> (<platform>; <model>)"
const USER_AGENT = /^MusicRoom\/([^\s()]+) \((android|ios|web); ([^)]+)\)/;
const MAX_USER_AGENT_LENGTH = 256;

// Anything that does not match the format (browser, curl...) gives "unknown"
export function parseUserAgent(value) {
  const first = Array.isArray(value) ? value[0] : value;
  const header = typeof first === 'string' ? first.slice(0, MAX_USER_AGENT_LENGTH) : '';
  const [, appVersion, platform, model] = USER_AGENT.exec(header) ?? [];
  return {
    platform: clientHeader(platform),
    model: clientHeader(model),
    appVersion: clientHeader(appVersion),
  };
}

// Where our apps put that string: X-Client on the web (a page cannot set its User-Agent), the
// socket handshake (no custom header on a browser WebSocket), User-Agent on mobile
export function clientContext(headers, auth) {
  const contexts = [headers?.['x-client'], auth?.client, headers?.['user-agent']].map(
    parseUserAgent,
  );
  return contexts.find(({ platform }) => platform !== 'unknown') ?? contexts[0];
}

// pino options, passed to Fastify as `logger`
export function loggerOptions({ level = process.env.LOG_LEVEL ?? 'info', stream } = {}) {
  return {
    level,
    stream,
    redact: { paths: redactPaths, censor: '[REDACTED]' },
    serializers: {
      req: (req) => ({ method: req.method, route: routeOf(req) }),
      res: (reply) => ({ statusCode: reply.statusCode }),
    },
  };
}

function routeOf(request) {
  return request.routeOptions?.url ?? 'not_found';
}

// Replaces Fastify's request lines with one "request completed" line, without the raw URL
class AppLogController extends LogController {
  incomingRequest() {}

  routeNotFound() {}

  requestCompleted(error, request, reply) {
    if (this.isLogDisabled(request)) return;
    const { statusCode } = reply;
    const level = error || statusCode >= 500 ? 'error' : statusCode >= 400 ? 'warn' : 'info';
    reply.log[level](
      {
        method: request.method,
        route: routeOf(request),
        statusCode,
        durationMs: Math.round(reply.elapsedTime),
        err: error ?? undefined,
      },
      'request completed',
    );
  }
}

// Fastify options: server-generated request ids, client context on every log line
export const loggingOptions = {
  requestIdHeader: false,
  genReqId: () => randomUUID(),
  logController: new AppLogController(),
  childLoggerFactory(logger, bindings, opts, rawReq) {
    return logger.child({ ...bindings, ...clientContext(rawReq.headers) }, opts);
  },
};

// Returns the request id in x-request-id, so a bug report can point to the matching logs
export function registerRequestLogging(app) {
  app.addHook('onSend', async (request, reply) => {
    reply.header('x-request-id', request.id);
  });
}
