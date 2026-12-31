/**
 * [fork] The person's choices as the settings show them, and their messages: a switch moves and a message goes at once, and
 * comes back when the service did not take it. As the app's `PushStore.swift` (test/push.test.ts).
 */

import { useEffect, useRef, useState } from 'react';
import { create } from 'zustand';
import { useConnectionStore } from '../stores/connectionStore';
import { PUSH_DEFAULTS, PushError, pushService } from './client';
import type { PushDevice, PushMessage, PushPrefs, PushService } from './client';

interface PushState {
  /** `absent`: this home has no such service, the settings do not show the page */
  phase: 'unknown' | 'absent' | 'failed' | 'ready';
  prefs: PushPrefs;
  /** the person's own devices */
  devices: PushDevice[];
  /** newest first */
  messages: PushMessage[];
  /** The newest change did not reach the service; stands until the next one does. */
  saveFailed: boolean;
}

const START: PushState = { phase: 'unknown', prefs: PUSH_DEFAULTS, devices: [], messages: [], saveFailed: false };

export const usePushStore = create<PushState>(() => START);

/** what the service has, as far as known */
let saved = PUSH_DEFAULTS;
let saving = 0;
let tail: Promise<void> = Promise.resolve();
/** counts homes and people: an answer for the last one is dropped */
let owner = 0;
/** Deleted or read here: an answer that was on its way does not bring them back. */
let gone = new Set<string>();
let seen = new Set<string>();

/** Another person, another home. */
export function resetPush(): void {
  owner += 1;
  saved = PUSH_DEFAULTS;
  saving = 0;
  tail = Promise.resolve();
  gone = new Set();
  seen = new Set();
  usePushStore.setState(START);
}

/** Asks the service. What is on screen stays until the answer is there, and when it does not come. */
export async function loadPush(service: PushService = pushService()): Promise<void> {
  const mine = owner;
  try {
    const answer = await service.mine();
    if (mine !== owner) return;
    usePushStore.setState({ devices: answer.devices });
    showMessages(answer.messages);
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

const showMessages = (list: PushMessage[]) =>
  usePushStore.setState({ messages: list.filter((m) => !gone.has(m.id)).map((m) => (seen.has(m.id) && !m.read ? { ...m, read: true } : m)) });

/** These messages have been on screen. Without an answer they count as unread again and are told the next time. */
export async function markPushRead(shown: ReadonlySet<string>, service: PushService = pushService()): Promise<void> {
  const ids = usePushStore.getState().messages.filter((m) => !m.read && shown.has(m.id)).map((m) => m.id);
  if (ids.length === 0) return;
  const mine = owner;
  for (const id of ids) seen.add(id);
  showMessages(usePushStore.getState().messages);
  try {
    await service.readMessages(ids);
  } catch {
    if (mine !== owner) return;
    for (const id of ids) seen.delete(id);
    usePushStore.setState((s) => ({ messages: s.messages.map((m) => (ids.includes(m.id) ? { ...m, read: false } : m)) }));
  }
}

/** false: the service did not take it, the message is back at its place. */
export async function deletePushMessage(id: string, service: PushService = pushService()): Promise<boolean> {
  const message = usePushStore.getState().messages.find((m) => m.id === id);
  if (!message) return true;
  const mine = owner;
  gone.add(id);
  showMessages(usePushStore.getState().messages);
  try {
    await service.deleteMessage(id);
  } catch {
    if (mine !== owner) return true;
    gone.delete(id);
    const now = usePushStore.getState().messages;
    if (!now.some((m) => m.id === id)) usePushStore.setState({ messages: [...now, message].sort((a, b) => b.at - a.at) });
    return false;
  }
  return true;
}

const whoIs = (s: ReturnType<typeof useConnectionStore.getState>) => (s.demo ? 'demo' : `${s.url} ${s.currentUser?.id ?? ''}`);
let lastWho = '';
const NONE: PushMessage[] = [];

/** The messages of whoever is signed in; another person never sees them, not even until the store is asked anew. */
export function usePushMessages(): PushMessage[] {
  const who = useConnectionStore(whoIs);
  const messages = usePushStore((s) => s.messages);
  return who === lastWho ? messages : NONE;
}

/** How many messages stand in the window before "Show all". */
const NEWEST = 3;

/**
 * The messages in a window that shows them: the newest, then all. Asks the service when it opens; what was in the list
 * counts as read when it closes.
 */
export function useMessagesWindow(open: boolean): { messages: PushMessage[]; visible: PushMessage[]; showAll: () => void } {
  const messages = usePushMessages();
  const [all, setAll] = useState(false);
  const shown = useRef(new Set<string>());
  const visible = all ? messages : messages.slice(0, NEWEST);
  useEffect(() => {
    if (open) for (const m of visible) shown.current.add(m.id);
  });
  useEffect(() => {
    if (!open) return;
    void loadPush();
    return () => {
      void markPushRead(shown.current);
      shown.current = new Set();
      setAll(false);
    };
  }, [open]);
  return { messages, visible, showAll: () => setAll(true) };
}

/** Counts the returns to the page (another tab, a locked phone): each one asks the service again (`usePushLoad`). */
export function useReturns(): number {
  const [n, setN] = useState(0);
  useEffect(() => {
    const back = () => {
      if (document.visibilityState === 'visible') setN((x) => x + 1);
    };
    document.addEventListener('visibilitychange', back);
    return () => document.removeEventListener('visibilitychange', back);
  }, []);
  return n;
}

/** Keeps the store with whoever is signed in; asks again whenever `again` changes. */
export function usePushLoad(again: unknown): void {
  const ready = useConnectionStore((s) => s.status === 'connected');
  const who = useConnectionStore(whoIs);
  useEffect(() => {
    if (who !== lastWho) resetPush();
    lastWho = who;
    if (ready) void loadPush();
  }, [ready, who, again]);
}
