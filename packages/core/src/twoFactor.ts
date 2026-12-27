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
