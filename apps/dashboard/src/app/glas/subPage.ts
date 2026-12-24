/**
 * [fork] The way to a page behind another one ("System" → batteries, "Automationen" → the day's runs) and back: Glas' page
 * change, and the page left is found where it was.
 */

import type { NavigateFunction } from 'react-router';
import { glasNavigate } from './glasNavigate';

const FROM = 'subPageFrom';

export function openSubPage(navigate: NavigateFunction, to: string, from: string): void {
  const state = { [FROM]: from, y: window.scrollY };
  const go = (path: string) => navigate(path, { state });
  if (!glasNavigate(go, to, 'page')) void go(to);
}

/** Back: the step back when a page here led to this one, else (a link, a reload) the page above in its place. */
export function leaveSubPage(navigate: NavigateFunction, state: unknown, pathname: string): void {
  const led = state && typeof state === 'object' && FROM in state ? (state as { [FROM]: string; y?: number }) : null;
  const up = led?.[FROM] ?? pathname.slice(0, pathname.lastIndexOf('/'));
  const go = () => (led ? navigate(-1) : navigate(up, { replace: true }));
  if (!glasNavigate(go, up, 'page', { scrollY: led?.y ?? 0 })) void go();
}
