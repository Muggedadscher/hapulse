/**
 * [fork] An open page picks up a new HAPulse version by itself.
 *
 * A page that stays open (wall tablet, a browser tab) runs the version it was opened with for ever. Every few minutes it
 * asks for index.html; names that another entry script, a new version is online and the page reloads as soon as nobody is
 * using it: at the same address, after some minutes without a touch and with nothing open. What is left open (a window,
 * edit mode, a camera picture) holds it back for an hour at most.
 */

import { useAssistantStore } from '../stores/assistantStore';
import { useUIStore } from '../stores/uiStore';

const KEY = 'hapulse:fresh-version';
export const CHECK_MS = 10 * 60_000;
/** How often a page with a new version waiting looks whether it is free. */
const TRY_MS = 30_000;
export const IDLE_MS = 5 * 60_000;
export const LEFT_OPEN_MS = 60 * 60_000;

/** The entry script an index.html names ("/assets/index-Ab12.js"), or null. */
export function entryOf(html: string): string | null {
  for (const [tag] of html.matchAll(/<script\b[^>]*>/gi)) {
    if (!/\btype="module"/i.test(tag)) continue;
    const src = /\bsrc="([^"]+)"/i.exec(tag);
    if (src) return src[1] ?? null;
  }
  return null;
}

export interface PageUse {
  /** Time since the last touch, key or wheel, or since the page was last brought back into view. */
  idleMs: number;
  /** A window, the inspector, edit mode, a field being written in or a running video. */
  open: boolean;
  /** Something a reload would cut off for good. */
  running: boolean;
}

export function mayReload(u: PageUse): boolean {
  return !u.running && u.idleMs >= (u.open ? LEFT_OPEN_MS : IDLE_MS);
}

/** What the watch needs from the page. */
export interface Page {
  /** The entry script this page runs. */
  own: string;
  load(): Promise<string | null>;
  open(): boolean;
  running(): boolean;
  /** Survives the reload: a page that keeps getting an old index.html must not reload again and again. */
  kept: Pick<Storage, 'getItem' | 'setItem'>;
  reload(): void;
}

/** The watch itself; `used` tells it that somebody is there. */
export function watchVersion(page: Page): { used(): void; check(): Promise<void>; stop(): void } {
  let last = Date.now();
  let next: string | null = null;
  const check = async () => {
    const html = await page.load().catch(() => null); // offline: the next round asks again
    const entry = html && entryOf(html);
    if (entry) next = entry === page.own ? null : entry;
  };
  const tryReload = () => {
    if (!next || page.kept.getItem(KEY) === next) return;
    if (!mayReload({ idleMs: Date.now() - last, open: page.open(), running: page.running() })) return;
    page.kept.setItem(KEY, next);
    page.reload();
  };
  const checks = setInterval(() => void check(), CHECK_MS);
  const tries = setInterval(tryReload, TRY_MS);
  return {
    used: () => {
      last = Date.now();
    },
    check,
    stop: () => {
      clearInterval(checks);
      clearInterval(tries);
    },
  };
}

function somethingOpen(): boolean {
  const root = document.documentElement;
  if (root.hasAttribute('data-g-sheets') || root.hasAttribute('data-g-inspector') || useUIStore.getState().editMode) return true;
  // the menus of the frame stay in the page while they are closed
  const boxes = document.querySelectorAll('[role="dialog"], [role="alertdialog"], [role="menu"]');
  if ([...boxes].some((e) => e.getClientRects().length > 0)) return true;
  if (document.activeElement?.matches('input, textarea, select, [contenteditable="true"]')) return true;
  return [...document.querySelectorAll('video')].some((v) => !v.paused && !v.ended);
}

export function installFreshVersion(): void {
  const own = document.querySelector('script[type="module"][src]')?.getAttribute('src');
  let kept: Storage;
  try {
    kept = window.sessionStorage;
  } catch {
    return;
  }
  if (!own) return;
  const watch = watchVersion({
    own,
    kept,
    load: async () => {
      const res = await fetch('/index.html', { cache: 'no-store' });
      return res.ok ? res.text() : null;
    },
    open: somethingOpen,
    running: () => useAssistantStore.getState().running || !!document.pictureInPictureElement,
    reload: () => window.location.reload(),
  });
  for (const e of ['pointerdown', 'keydown', 'wheel', 'touchmove']) {
    window.addEventListener(e, watch.used, { capture: true, passive: true });
  }
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState !== 'visible') return;
    watch.used(); // somebody just came back: not under their fingers
    void watch.check();
  });
}
