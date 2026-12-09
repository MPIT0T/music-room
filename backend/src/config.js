// Environment variables, validated with zod at startup. Each read*Config returns one section.
import { z } from 'zod';

// Google OAuth client IDs (public values, one per platform)
const clientId = z
  .string()
  .regex(/^[\w-]+\.apps\.googleusercontent\.com$/, 'expected <id>.apps.googleusercontent.com');

const optionalClientId = z.preprocess((v) => (v === '' ? undefined : v), clientId.optional());

const googleEnv = z.object({
  GOOGLE_CLIENT_ID_WEB: optionalClientId,
  GOOGLE_CLIENT_ID_ANDROID: optionalClientId,
});

// audiences: the client IDs accepted in the `aud` claim of a Google ID token
export function readGoogleConfig(env = process.env) {
  const { GOOGLE_CLIENT_ID_WEB: web, GOOGLE_CLIENT_ID_ANDROID: android } = googleEnv.parse(env);
  return {
    webClientId: web,
    androidClientId: android,
    audiences: [web, android].filter(Boolean),
  };
}

const blank = (v) => (v === '' ? undefined : v);

// SMTP settings: Mailpit by default in dev, real values from .env in prod
const mailEnv = z.object({
  SMTP_HOST: z.preprocess(blank, z.string().default('mailpit')),
  SMTP_PORT: z.preprocess(blank, z.coerce.number().int().min(1).max(65535).default(1025)),
  SMTP_USER: z.preprocess(blank, z.string().optional()),
  SMTP_PASSWORD: z.preprocess(blank, z.string().optional()),
  MAIL_FROM: z.preprocess(blank, z.email().default('no-reply@musicroom.local')),
  APP_BASE_URL: z.preprocess(
    blank,
    z.url({ protocol: /^https?$/ }).default('http://localhost:3000'),
  ),
  NODE_ENV: z.string().optional(),
});

// Email links are built from APP_BASE_URL only, never from the request Host header
export function readMailConfig(env = process.env) {
  const e = mailEnv.parse(env);
  return {
    from: e.MAIL_FROM,
    appBaseUrl: e.APP_BASE_URL.replace(/\/+$/, ''),
    smtp: {
      host: e.SMTP_HOST,
      port: e.SMTP_PORT,
      secure: e.SMTP_PORT === 465,
      requireTLS: e.NODE_ENV === 'production' && e.SMTP_PORT !== 465,
      auth: e.SMTP_USER ? { user: e.SMTP_USER, pass: e.SMTP_PASSWORD } : undefined,
    },
  };
}

// CORS: exact browser origins allowed to call the API (Flutter web). Empty: CORS stays off.
const origin = z
  .string()
  .refine((value) => URL.canParse(value) && new URL(value).origin === value, {
    message: 'expected an origin: scheme://host[:port], no path or trailing slash',
  });
const corsEnv = z.object({
  CORS_ORIGINS: z.preprocess(
    (v) =>
      (blank(v) ?? '')
        .split(',')
        .map((s) => s.trim())
        .filter(Boolean),
    z.array(origin),
  ),
});

export function readCorsConfig(env = process.env) {
  return { origins: corsEnv.parse(env).CORS_ORIGINS };
}

// Jamendo client ID. Optional: without it the music routes answer 503 (CI, tests)
const musicEnv = z.object({
  JAMENDO_CLIENT_ID: z.preprocess(
    blank,
    z.string().regex(/^\w+$/, 'expected the client ID from devportal.jamendo.com').optional(),
  ),
});

export function readMusicConfig(env = process.env) {
  return { jamendoClientId: musicEnv.parse(env).JAMENDO_CLIENT_ID };
}
