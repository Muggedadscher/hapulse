/**
 * [fork] Glas page changes (plan docs/glas/PLAN-ETAPPE-7.md K107): the page modules of Router.tsx by their first path
 * segment (a page with a route of its own below another by its whole path), so a transition can request the new page's chunk when the link is pressed instead of when React renders it.
 * The same modules as the `lazy()` calls in Router.tsx (the bundler hands both the same chunk; test/glasNavigate.test.ts
 * compares the two lists).
 */

import { loadAhead } from '../chunkReload';

const PAGES: Record<string, () => Promise<unknown>> = {
  '': () => import('../../pages/Home'),
  room: () => import('../../pages/Room'),
  music: () => import('../../pages/Music'),
  security: () => import('../../pages/Security'),
  'security/door': () => import('../../pages/Door'),
  nvr: () => import('../../pages/Nvr'),
  pool: () => import('../../pages/Pool'),
  assistant: () => import('../../pages/Assistant'),
  settings: () => import('../../pages/Settings'),
  devices: () => import('../../pages/Devices'),
  automations: () => import('../../pages/Automations'),
  energy: () => import('../../pages/Energy'),
  scenes: () => import('../../pages/Scenes'),
  system: () => import('../../pages/System'),
};

/** The first page and what it loads go first. */
const FIRST_PAGE_MS = 3000;

/** Starts loading the page module of `pathname`. Never rejects: a failed load is left to the route's own `lazy()`
 *  (app/chunkReload.ts handles it there). */
export function preloadRoute(pathname: string): Promise<void> {
  const load = PAGES[pathname.slice(1)] ?? PAGES[pathname.split('/')[1] ?? ''];
  if (!load) return Promise.resolve();
  return load().then(
    () => undefined,
    () => undefined,
  );
}

/** Once the first page stands, the other pages' modules one after another while the browser has nothing to do: the first
 *  tap on a page then shows it at once instead of leaving the old one there while its module loads. Returns the stop. */
export function preloadPages(): () => void {
  const left = Object.values(PAGES);
  const idle: (fn: () => void) => void = typeof requestIdleCallback === 'function' ? (fn) => requestIdleCallback(fn, { timeout: 5000 }) : (fn) => window.setTimeout(fn, 200);
  let stopped = false;
  const next = () => {
    const load = stopped ? undefined : left.shift();
    if (load) void loadAhead(load).then((done) => done && idle(next));
  };
  const timer = window.setTimeout(() => idle(next), FIRST_PAGE_MS);
  return () => {
    stopped = true;
    window.clearTimeout(timer);
  };
}
