// Shared validation of user input (zod)
import { z } from 'zod';

// Control characters, text-direction overrides (they can hide or reverse part of a name),
// zero-width characters with no use in a name (U+200B space, U+2060-2064, U+FEFF), the soft
// hyphen, the deprecated format characters U+206A-206F, and the Hangul fillers (U+115F,
// U+1160, U+3164, U+FFA0): letters that draw nothing, used to fake a blank name.
// Tag characters (U+E0000-E007F) only inside a flag: after the black flag U+1F3F4, they
// spell the subdivision flags (Scotland, Wales, England).
// The joiners U+200C/U+200D stay: emoji sequences and some scripts need them.
const INVISIBLE =
  /[\p{Cc}\u00AD\u061C\u115F\u1160\u200B\u200E\u200F\u202A-\u202E\u2060-\u2064\u2066-\u206F\u3164\uFEFF\uFFA0]|(?<!\u{1F3F4}[\u{E0020}-\u{E007E}]*)[\u{E0000}-\u{E007F}]/u;
// What is left once format characters, separators, combining marks and the blank braille
// pattern U+2800 are removed: a name made only of those would show as blank
const NOT_VISIBLE = /[\p{Cf}\p{Z}\p{M}\u2800]/gu;

// Text typed by a user and shown to others: trimmed, NFC, no invisible characters.
// multiline lets newlines through (bio).
export function safeText({ min = 0, max, multiline = false }) {
  return (
    z
      .string()
      .normalize('NFC')
      .trim()
      .min(min)
      .max(max)
      .refine((value) => !INVISIBLE.test(multiline ? value.replaceAll('\n', '') : value), {
        message: 'must not contain control, text-direction or zero-width characters',
      })
      // empty is left to min(), so an empty name gets a single error
      .refine((value) => min === 0 || value === '' || value.replace(NOT_VISIBLE, '').length > 0, {
        message: 'must contain a visible character',
      })
  );
}

// A date sent by a client (room window, delegation end). Bounded: MariaDB DATETIME stores
// years 1000-9999 and the driver mangles some others (year 1 came back as 2001, year 30 as
// an invalid date that then broke every room list). No real event is outside 2000-2100.
const MIN_DATE = new Date('2000-01-01T00:00:00Z');
const MAX_DATE = new Date('2100-01-01T00:00:00Z');
export const inputDate = z
  .codec(z.iso.datetime({ offset: true }), z.date(), {
    decode: (text) => new Date(text),
    encode: (date) => date.toISOString(),
  })
  .refine((date) => date >= MIN_DATE && date < MAX_DATE, {
    message: 'must be between 2000-01-01 and 2100-01-01',
  });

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
