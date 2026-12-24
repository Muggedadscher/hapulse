/** [fork] The pages behind "System" (`/system/…`). */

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
