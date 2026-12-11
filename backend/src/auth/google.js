import { createRemoteJWKSet, jwtVerify } from 'jose';
import { cleanText } from '../validation.js';
import { HttpProblem } from '../errors.js';

const GOOGLE_ISSUERS = ['https://accounts.google.com', 'accounts.google.com'];
const GOOGLE_JWKS_URL = new URL('https://www.googleapis.com/oauth2/v3/certs');
const DISPLAY_NAME_MAX = 50;

// Verifies Google ID tokens against Google's public keys. The audience must be one of our
// client IDs: a token issued to another app is refused. jwks can be passed in to use other keys.
export function createGoogleVerifier({ audiences, jwks = createRemoteJWKSet(GOOGLE_JWKS_URL) }) {
  return {
    configured: audiences.length > 0,

    async verify(idToken) {
      const { payload } = await jwtVerify(idToken, jwks, {
        issuer: GOOGLE_ISSUERS,
        audience: audiences,
        algorithms: ['RS256'],
        requiredClaims: ['sub', 'exp'],
      });
      const email = typeof payload.email === 'string' ? payload.email.trim().toLowerCase() : null;
      return {
        sub: String(payload.sub),
        email: email && email.length <= 255 ? email : null,
        emailVerified: payload.email_verified === true || payload.email_verified === 'true',
        name: cleanText(payload.name, DISPLAY_NAME_MAX) || 'Google user',
        aud: payload.aud,
        azp: payload.azp,
      };
    },
  };
}

// True when Google's keys could not be fetched: a 503, not the client's fault
export function isGoogleUnavailable(err) {
  return !err.code || err.code === 'ERR_JWKS_TIMEOUT' || err.code === 'ERR_JOSE_GENERIC';
}

// Shared by sign-in and account linking. Maps failures to 503 oauth_unavailable or
// 401 invalid_oauth_token; the token itself is never logged.
export async function verifyGoogleIdToken(app, request, idToken) {
  if (!app.googleVerifier.configured) throw new HttpProblem(503, 'oauth_unavailable');
  try {
    return await app.googleVerifier.verify(idToken);
  } catch (err) {
    if (isGoogleUnavailable(err)) {
      request.log.warn({ reason: err.code ?? err.name }, 'google keys unavailable');
      throw new HttpProblem(503, 'oauth_unavailable');
    }
    request.log.info({ reason: err.code, claim: err.claim }, 'google id token rejected');
    throw new HttpProblem(401, 'invalid_oauth_token');
  }
}
