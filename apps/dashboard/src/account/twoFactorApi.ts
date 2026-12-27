/**
 * [fork] The calls of the two-factor sign-in (core twoFactor.ts): start its setup, answer it with a code, switch it off,
 * ask again whether it is on. The demo answers itself: any six digits but 000000 are right.
 */

import { readTwoFactorAnswer, TOTP_MODULE } from '@hapulse/core';
import type { HAConnection, RawTwoFactorUser, TwoFactorAnswer, TwoFactorState } from '@hapulse/core';
import { getLiveConnection, useConnectionStore } from '../stores/connectionStore';

/** Home Assistant does not answer at all for a setup it no longer knows (it was restarted). */
const ANSWER_MS = 10_000;

/** A made-up secret and the picture of it. */
async function demoForm(errors?: Record<string, string>): Promise<unknown> {
  const { default: qr } = await import('./demo-qr.svg?raw');
  return { type: 'form', flow_id: 'demo', errors, description_placeholders: { code: 'JBSWY3DPEHPK3PXP', qr_code: qr } };
}

const isDemo = () => useConnectionStore.getState().demo;

export function setTwoFactorState(twoFactor: TwoFactorState): void {
  useConnectionStore.setState((s) => (s.currentUser ? { currentUser: { ...s.currentUser, twoFactor } } : s));
}

async function ask<T>(call: (conn: HAConnection) => Promise<T>): Promise<T> {
  const conn = getLiveConnection();
  if (!conn) throw new Error('not connected');
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new Error('no answer')), ANSWER_MS);
  });
  try {
    return await Promise.race([call(conn), late]);
  } finally {
    clearTimeout(timer);
  }
}

/** Asks Home Assistant whether it is on and takes the answer over. Throws when it does not answer. */
export async function refreshTwoFactor(): Promise<TwoFactorState> {
  const known = useConnectionStore.getState().currentUser?.twoFactor;
  if (isDemo()) return known ?? 'unavailable';
  const state = (await ask((c) => c.fetchCurrentUser())).twoFactor ?? 'unavailable';
  if (state !== known) setTwoFactorState(state);
  return state;
}

/** Starts a setup; Home Assistant makes a new secret for each. */
export async function startTwoFactor(): Promise<TwoFactorAnswer> {
  if (isDemo()) return readTwoFactorAnswer(await demoForm());
  return readTwoFactorAnswer(await ask((c) => c.sendMessage({ type: 'auth/setup_mfa', mfa_module_id: TOTP_MODULE })));
}

/** Switches it on when `code` is the setup's current one. */
export async function confirmTwoFactor(flowId: string, code: string): Promise<TwoFactorAnswer> {
  if (isDemo()) return readTwoFactorAnswer(code === '000000' ? await demoForm({ base: 'invalid_code' }) : { type: 'create_entry' });
  return readTwoFactorAnswer(await ask((c) => c.sendMessage({ type: 'auth/setup_mfa', flow_id: flowId, user_input: { code } })));
}

/** Switches off every module that is on (a code by message, too: "off" must mean the password alone is enough). */
export async function turnOffTwoFactor(): Promise<void> {
  if (isDemo()) return setTwoFactorState('off');
  const user = await ask((c) => c.sendMessage<RawTwoFactorUser>({ type: 'auth/current_user' }));
  for (const m of (user.mfa_modules ?? []).filter((x) => x.enabled)) {
    await ask((c) => c.sendMessage({ type: 'auth/depose_mfa', mfa_module_id: m.id }));
  }
  await refreshTwoFactor();
}
