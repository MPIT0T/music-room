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
