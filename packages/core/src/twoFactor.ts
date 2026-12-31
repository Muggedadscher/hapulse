/**
 * [fork] Two-factor sign-in of Home Assistant (its module `totp`): whether the signed-in user has it, the answers of its
 * setup and the links that save the code in a password app. DOM-free; the calls are in the dashboard's
 * `account/twoFactorApi.ts`, tested in scripts/smoke.mjs.
 *
 * What Home Assistant 2026.12 does, checked against a real one:
 * - `auth/current_user` lists every module with `enabled`, and the user's sign-in methods.
 * - `auth/setup_mfa` with the module answers a form with a new secret; with its `flow_id` and the code it either
 *   answers the same form with `errors.base = invalid_code` (the secret stays) or `create_entry` (switched on).
 *   A `flow_id` it no longer knows (Home Assistant was restarted) gets no answer at all, so the caller needs a time limit.
 * - `auth/depose_mfa` switches it off, without asking for a code.
 */

/** The module HAPulse sets up; `notify` (codes by message) stays a matter of Home Assistant's own page. */
export const TOTP_MODULE = 'totp';
export const TOTP_DIGITS = 6;

/** `unavailable`: nothing to set up here (no password sign-in, or the module is switched off in Home Assistant). */
export type TwoFactorState = 'on' | 'off' | 'unavailable';

/** The parts of `auth/current_user` this needs; older versions may leave them out. */
export interface RawTwoFactorUser {
  credentials?: { auth_provider_type: string }[] | undefined;
  mfa_modules?: { id: string; enabled: boolean }[] | undefined;
}

export function twoFactorState(user: RawTwoFactorUser): TwoFactorState {
  const modules = user.mfa_modules ?? [];
  if (modules.some((m) => m.enabled)) return 'on';
  const password = (user.credentials ?? []).some((c) => c.auth_provider_type === 'homeassistant');
  return password && modules.some((m) => m.id === TOTP_MODULE) ? 'off' : 'unavailable';
}

/** A setup under way: the code for it is `secret`'s, `qr` the picture Home Assistant draws of it (an SVG). */
export interface TwoFactorSetup {
  flowId: string;
  secret: string;
  qr: string;
}

export type TwoFactorAnswer =
  | { kind: 'form'; setup: TwoFactorSetup; wrongCode: boolean }
  | { kind: 'done' }
  | { kind: 'failed' };

/** Home Assistant's SVG is meant to stand inside a page: an `<img>` draws none without the namespace, and only the view box
 *  lets every browser scale it. */
function standaloneSvg(svg: string): string {
  const size = (side: string) => new RegExp(`\\b${side}="(\\d+)"`).exec(svg)?.[1];
  const w = size('width'), h = size('height');
  const box = w && h && !svg.includes('viewBox=') ? ` viewBox="0 0 ${w} ${h}"` : '';
  const space = svg.includes('xmlns=') ? '' : ' xmlns="http://www.w3.org/2000/svg"';
  return svg.replace('<svg', `<svg${space}${box}`);
}

/** Reads an answer of `auth/setup_mfa`. */
export function readTwoFactorAnswer(raw: unknown): TwoFactorAnswer {
  const r = (raw ?? {}) as {
    type?: unknown;
    flow_id?: unknown;
    errors?: Record<string, unknown> | null;
    description_placeholders?: Record<string, unknown> | null;
  };
  if (r.type === 'create_entry') return { kind: 'done' };
  const secret = r.description_placeholders?.['code'];
  if (r.type !== 'form' || typeof r.flow_id !== 'string' || typeof secret !== 'string' || !secret) return { kind: 'failed' };
  const qr = r.description_placeholders?.['qr_code'];
  return {
    kind: 'form',
    setup: { flowId: r.flow_id, secret, qr: typeof qr === 'string' ? standaloneSvg(qr) : '' },
    wrongCode: r.errors?.['base'] === 'invalid_code',
  };
}

/** The digits of what was typed or pasted ("482 913"), at most six. */
export const twoFactorDigits = (text: string): string => text.replace(/\D/g, '').slice(0, TOTP_DIGITS);

/** SHA-1 of bytes (FIPS 180-4), here because this file knows no browser and `crypto.subtle` is missing on plain http. */
function sha1(bytes: number[]): number[] {
  const rotate = (x: number, n: number) => (x << n) | (x >>> (32 - n));
  const data = [...bytes, 0x80];
  while (data.length % 64 !== 56) data.push(0);
  const bits = bytes.length * 8;
  data.push(0, 0, 0, 0, (bits >>> 24) & 255, (bits >>> 16) & 255, (bits >>> 8) & 255, bits & 255);
  const h = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0];
  for (let at = 0; at < data.length; at += 64) {
    const w: number[] = [];
    for (let i = 0; i < 80; i++) {
      w.push(i < 16
        ? ((data[at + i * 4]! << 24) | (data[at + i * 4 + 1]! << 16) | (data[at + i * 4 + 2]! << 8) | data[at + i * 4 + 3]!)
        : rotate(w[i - 3]! ^ w[i - 8]! ^ w[i - 14]! ^ w[i - 16]!, 1));
    }
    let [a, b, c, d, e] = h as [number, number, number, number, number];
    for (let i = 0; i < 80; i++) {
      const [f, k] = i < 20 ? [(b & c) | (~b & d), 0x5a827999] : i < 40 ? [b ^ c ^ d, 0x6ed9eba1]
        : i < 60 ? [(b & c) | (b & d) | (c & d), 0x8f1bbcdc] : [b ^ c ^ d, 0xca62c1d6];
      const next = (rotate(a, 5) + f + e + k + w[i]!) | 0;
      [a, b, c, d, e] = [next, a, rotate(b, 30), c, d];
    }
    [a, b, c, d, e].forEach((x, i) => { h[i] = (h[i]! + x) | 0; });
  }
  return h.flatMap((x) => [(x >>> 24) & 255, (x >>> 16) & 255, (x >>> 8) & 255, x & 255]);
}

const BASE32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

/** The code of `secret` (base 32) in the 30 seconds number `step` (RFC 6238); '' for a secret that is none. */
export function totpCode(secret: string, step: number): string {
  let key: number[] = [], bits = 0, held = 0;
  for (const c of secret.toUpperCase().replace(/[\s=]/g, '')) {
    const v = BASE32.indexOf(c);
    if (v < 0) return '';
    held = ((held << 5) | v) & 0xfff;
    bits += 5;
    if (bits >= 8) key.push((held >> (bits -= 8)) & 255);
  }
  if (!key.length || step < 0) return '';
  if (key.length > 64) key = sha1(key);
  const pad = (x: number) => Array.from({ length: 64 }, (_, i) => (key[i] ?? 0) ^ x);
  const counter = Array.from({ length: 8 }, (_, i) => Math.floor(step / 256 ** (7 - i)) % 256);
  const mac = sha1([...pad(0x5c), ...sha1([...pad(0x36), ...counter])]);
  const at = mac[19]! & 15;
  const n = ((mac[at]! & 127) * 2 ** 24 + mac[at + 1]! * 2 ** 16 + mac[at + 2]! * 256 + mac[at + 3]!) % 10 ** TOTP_DIGITS;
  return String(n).padStart(TOTP_DIGITS, '0');
}

/**
 * What to try after Home Assistant refused `typed`: its setup takes only the code of this very moment, and whoever copies
 * it in "Passwords" and walks back needs longer than the rest of its 30 seconds. A code of the last two minutes proves as
 * well that it is saved, so the current one is sent for it (and its neighbours, for a clock that is a little off). Empty
 * for a code that was never one of this secret's.
 */
export function twoFactorLateCodes(typed: string, secret: string, now: Date): string[] {
  const step = Math.floor(now.getTime() / 30_000);
  const recent = [-4, -3, -2, -1, 0, 1].some((d) => totpCode(secret, step + d) === typed);
  return typed && recent ? [0, -1, 1].map((d) => totpCode(secret, step + d)).filter((c) => c !== typed) : [];
}

/** The host a password app keeps the sign-in under ("ha.example.org"), '' for an address that is none. */
export function signInHost(hassUrl: string): string {
  try {
    return new URL(hassUrl).hostname;
  } catch {
    return '';
  }
}

/**
 * The link that hands the secret to Apple's "Passwords" (`apple-otpauth:`). Its issuer is the host, because
 * Passwords looks for the saved sign-in by it; Home Assistant's own link says "Home Assistant", which matches none.
 */
export function applePasswordsLink(secret: string, account: string, host: string): string {
  const label = encodeURIComponent(host ? `${host}:${account}` : account);
  const issuer = host ? `&issuer=${encodeURIComponent(host)}` : '';
  return `apple-otpauth://totp/${label}?secret=${secret}${issuer}&digits=${TOTP_DIGITS}&period=30`;
}

/** The calendar day of the viewer, "2026-12-27". */
export function localDay(now: Date): string {
  const two = (n: number) => String(n).padStart(2, '0');
  return `${now.getFullYear()}-${two(now.getMonth() + 1)}-${two(now.getDate())}`;
}

/** Whether to ask now: at most once a day per device and user (Jannick, 2026-12-27). */
export function twoFactorAskDue(state: TwoFactorState | undefined, askedOn: string | undefined, now: Date): boolean {
  return state === 'off' && askedOn !== localDay(now);
}
