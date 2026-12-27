/**
 * [fork] The person's choices as the settings show them: a switch moves at once and goes back when the service did not
 * take it. As the app's `PushStore.swift` (test/push.test.ts).
 */

import { useEffect } from 'react';
import { create } from 'zustand';
import { useConnectionStore } from '../stores/connectionStore';
import { PUSH_DEFAULTS, PushError, pushService } from './client';
import type { PushDevice, PushPrefs, PushService } from './client';

interface PushState {
  /** `absent`: this home has no such service, the settings do not show the page */
  phase: 'unknown' | 'absent' | 'failed' | 'ready';
  prefs: PushPrefs;
  /** the person's own devices */
  devices: PushDevice[];
  /** The newest change did not reach the service; stands until the next one does. */
  saveFailed: boolean;
}

const START: PushState = { phase: 'unknown', prefs: PUSH_DEFAULTS, devices: [], saveFailed: false };

export const usePushStore = create<PushState>(() => START);

/** what the service has, as far as known */
let saved = PUSH_DEFAULTS;
let saving = 0;
let tail: Promise<void> = Promise.resolve();
/** counts homes and people: an answer for the last one is dropped */
let owner = 0;

/** Another person, another home. */
export function resetPush(): void {
  owner += 1;
  saved = PUSH_DEFAULTS;
  saving = 0;
  tail = Promise.resolve();
  usePushStore.setState(START);
}

/** Asks the service. What is on screen stays until the answer is there, and when it does not come. */
export async function loadPush(service: PushService = pushService()): Promise<void> {
  const mine = owner;
  try {
    const answer = await service.mine();
    if (mine !== owner) return;
    usePushStore.setState({ devices: answer.devices });
    if (saving > 0) return; // the change on its way is newer
    saved = answer.prefs;
    usePushStore.setState({ phase: 'ready', prefs: saved });
  } catch (err) {
    if (mine !== owner) return;
    if (err instanceof PushError && err.problem === 'absent') usePushStore.setState({ phase: 'absent' });
    else if (usePushStore.getState().phase !== 'ready') usePushStore.setState({ phase: 'failed' });
  }
}

/** One change after the other, each with only what it changes. */
export function changePush(changes: Partial<PushPrefs>, service: PushService = pushService()): Promise<void> {
  if (usePushStore.getState().phase !== 'ready') return Promise.resolve();
  const mine = owner;
  usePushStore.setState((s) => ({ prefs: { ...s.prefs, ...changes } }));
  saving += 1;
  tail = tail.then(async () => {
    let failed = false;
    try {
      const now = await service.save(changes);
      if (mine === owner) saved = now;
    } catch {
      failed = true;
    }
    if (mine !== owner) return;
    saving -= 1;
    usePushStore.setState({ saveFailed: failed, ...(saving === 0 ? { prefs: saved } : {}) });
  });
  return tail;
}

let lastWho = '';

/** Keeps the store with whoever is signed in, while the settings are open; asks again whenever `again` changes. */
export function usePushLoad(again: unknown): void {
  const ready = useConnectionStore((s) => s.status === 'connected');
  const who = useConnectionStore((s) => (s.demo ? 'demo' : `${s.url} ${s.currentUser?.id ?? ''}`));
  useEffect(() => {
    if (who !== lastWho) resetPush();
    lastWho = who;
    if (ready) void loadPush();
  }, [ready, who, again]);
}
