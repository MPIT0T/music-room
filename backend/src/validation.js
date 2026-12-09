// Shared validation of user input (zod)
import { z } from 'zod';

// Control characters and text-direction overrides (they can hide or reverse part of a name)
const INVISIBLE = /[\p{Cc}\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]/u;

// Text typed by a user and shown to others: trimmed, NFC, no invisible characters.
// multiline lets newlines through (bio).
export function safeText({ min = 0, max, multiline = false }) {
  return z
    .string()
    .normalize('NFC')
    .trim()
    .min(min)
    .max(max)
    .refine((value) => !INVISIBLE.test(multiline ? value.replaceAll('\n', '') : value), {
      message: 'must not contain control or text-direction characters',
    });
}

// Length only, no composition rule (NIST SP 800-63B)
export const passwordField = z.string().min(8).max(128);

// Lowercased and trimmed, so lookups and rate-limit keys never depend on case or spaces
export const emailField = z.string().trim().toLowerCase().max(255).pipe(z.email());

// Text from a third party (Google profile name): cleaned and cut instead of refused
export function cleanText(value, max) {
  const clean = String(value ?? '')
    .normalize('NFC')
    .replace(new RegExp(INVISIBLE.source, 'gu'), '')
    .trim();
  return [...clean].slice(0, max).join('').trim();
}

const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" };
const ENTITY = /&(?:(amp|lt|gt|quot|apos)|#(\d+)|#[xX]([\dA-Fa-f]+));/g;

// Text a third party sends HTML-escaped (Jamendo: "Rock &amp; Roll").
// A single pass, so "&amp;lt;" gives "&lt;", never "<". Unknown entities and code points
// that are invalid (0, surrogates, past U+10FFFF) or invisible stay as written:
// decoding must not let in the characters cleanText removes.
export function decodeHtmlEntities(value) {
  return String(value ?? '').replace(ENTITY, (entity, name, dec, hex) => {
    if (name) return ENTITIES[name];
    const code = dec ? Number(dec) : Number.parseInt(hex, 16);
    if (!(code > 0 && code <= 0x10ffff) || (code >= 0xd800 && code <= 0xdfff)) return entity;
    const char = String.fromCodePoint(code);
    return INVISIBLE.test(char) ? entity : char;
  });
}
