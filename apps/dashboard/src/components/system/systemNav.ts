/**
 * [fork] The pages behind "System" (`/system/…`) and the way there and back, like the settings' and the front door's:
 * Glas' page change, and the page left is found where it was.
 */

import type { NavigateFunction } from 'react-router';
import { glasNavigate } from '../../app/glas/glasNavigate';

export const SYSTEM_PATH = '/system';
export const SYSTEM_ACTIVITY = '/system/activity';
export const SYSTEM_BATTERIES = '/system/batteries';
export const SYSTEM_UNAVAILABLE = '/system/unavailable';

/** What does not answer of one integration; null: Home Assistant does not say which. */
export function integrationPath(platform: string | null): string {
  return `${SYSTEM_UNAVAILABLE}/${platform === null ? '-' : encodeURIComponent(platform)}`;
}

export type SystemRoute =
  | { page: 'cards' | 'activity' | 'batteries' | 'unavailable' }
  | { page: 'integration'; platform: string | null };

export function systemRoute(pathname: string): SystemRoute {
  const [, , page, platform] = pathname.split('/');
  if (page === 'activity' || page === 'batteries') return { page };
  if (page !== 'unavailable') return { page: 'cards' };
  return platform ? { page: 'integration', platform: platform === '-' ? null : decodeURIComponent(platform) } : { page };
}

const FROM = 'systemFrom';

export function openSystemPage(navigate: NavigateFunction, to: string, from: string): void {
  const state = { [FROM]: from, y: window.scrollY };
  const go = (path: string) => navigate(path, { state });
  if (!glasNavigate(go, to, 'page')) void go(to);
}

/** Back: the step back when a page here led to this one, else (a link, a reload) the page above in its place. */
export function leaveSystemPage(navigate: NavigateFunction, state: unknown, pathname: string): void {
  const led = state && typeof state === 'object' && FROM in state ? (state as { [FROM]: string; y?: number }) : null;
  const up = led?.[FROM] ?? pathname.slice(0, pathname.lastIndexOf('/'));
  const go = () => (led ? navigate(-1) : navigate(up, { replace: true }));
  if (!glasNavigate(go, up, 'page', { scrollY: led?.y ?? 0 })) void go();
}
