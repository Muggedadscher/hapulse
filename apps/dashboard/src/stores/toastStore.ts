/**
 * [fork] Short-lived notices (failed service calls). Holds translation keys, the
 * Toaster renders them in the current language. At most 3 at a time; an identical
 * notice that is already visible is not stacked again (a slider can fail many
 * times per second). `say` tells what was done ("Spielt auf Küche"): with the cover it is about, for a shorter time, and
 * one takes the place of the one before.
 */

import { create } from 'zustand';
import type { TKey } from '../i18n/useT';

export interface Toast {
  id: number;
  key: TKey;
  vars?: Record<string, string | number>;
  /** something done, not a failure */
  done?: { cover: string | null };
}

interface ToastState {
  toasts: Toast[];
  push: (key: TKey, vars?: Record<string, string | number>) => void;
  say: (key: TKey, vars: Record<string, string | number>, cover: string | null) => void;
  dismiss: (id: number) => void;
}

const VISIBLE_MS = 6000;
const DONE_MS = 2500;
const MAX = 3;
let seq = 0;

export const useToastStore = create<ToastState>((set, get) => ({
  toasts: [],
  push: (key, vars) => {
    const same = JSON.stringify([key, vars ?? null]);
    if (get().toasts.some((t) => JSON.stringify([t.key, t.vars ?? null]) === same)) return;
    const id = ++seq;
    set((s) => ({ toasts: [...s.toasts, { id, key, ...(vars ? { vars } : {}) }].slice(-MAX) }));
    setTimeout(() => get().dismiss(id), VISIBLE_MS);
  },
  say: (key, vars, cover) => {
    const id = ++seq;
    set((s) => ({ toasts: [...s.toasts.filter((t) => !t.done), { id, key, vars, done: { cover } }].slice(-MAX) }));
    setTimeout(() => get().dismiss(id), DONE_MS);
  },
  dismiss: (id) => set((s) => ({ toasts: s.toasts.filter((t) => t.id !== id) })),
}));
