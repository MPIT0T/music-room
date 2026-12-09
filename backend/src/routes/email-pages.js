// Pages opened from the email links (/verify-email, /reset-password), served by the API itself.
// Strict headers: only our own script runs, and the token in the URL never leaks in a Referer.
import { readFile } from 'node:fs/promises';

const PAGES = new URL('../pages/', import.meta.url);

const HEADERS = {
  'content-security-policy':
    "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; " +
    "form-action 'none'; base-uri 'none'; frame-ancestors 'none'",
  'referrer-policy': 'no-referrer',
  'x-frame-options': 'DENY',
  'x-content-type-options': 'nosniff',
  'cache-control': 'no-store',
};

const FILES = {
  '/verify-email': ['verify-email.html', 'text/html; charset=utf-8'],
  '/reset-password': ['reset-password.html', 'text/html; charset=utf-8'],
  '/pages/email-pages.js': ['email-pages.js', 'text/javascript; charset=utf-8'],
  '/pages/email-pages.css': ['email-pages.css', 'text/css; charset=utf-8'],
};

export default async function emailPagesRoutes(app) {
  for (const [path, [file, type]] of Object.entries(FILES)) {
    const content = await readFile(new URL(file, PAGES), 'utf8');
    app.get(path, { schema: { hide: true } }, async (_request, reply) =>
      reply.headers(HEADERS).type(type).send(content),
    );
  }
}
