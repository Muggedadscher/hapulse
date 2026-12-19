/**
 * [fork] Keep the screen on while HAPulse is shown (Screen Wake Lock API), for wall tablets (Settings → "Dieses Gerät" →
 * "Wand-Display", app/WallDisplay.tsx). The browser releases the lock when the page is hidden; it is taken again when the page
 * comes back. Without the API (older browsers) nothing happens. A page can only keep a screen on, never wake one up.
 */

import { useEffect } from 'react';

type Sentinel = { release: () => Promise<void>; addEventListener?: (t: 'release', f: () => void) => void };
type WakeLockApi = { request: (type: 'screen') => Promise<Sentinel> };

export function useWakeLock(on: boolean): void {
  useEffect(() => {
    const api = (navigator as unknown as { wakeLock?: WakeLockApi }).wakeLock;
    if (!on || !api) return undefined;
    let lock: Sentinel | null = null;
    let alive = true;
    const take = () => {
      if (!alive || lock || document.visibilityState !== 'visible') return;
      api
        .request('screen')
        .then((l) => {
          if (!alive) {
            void l.release().catch(() => {});
            return;
          }
          lock = l;
          l.addEventListener?.('release', () => {
            lock = null;
          });
        })
        .catch(() => {});
    };
    const onVis = () => {
      if (document.visibilityState === 'visible') take();
    };
    take();
    document.addEventListener('visibilitychange', onVis);
    // Safari grants the lock only after a tap in some versions: try again on the next one
    window.addEventListener('pointerdown', take, true);
    return () => {
      alive = false;
      document.removeEventListener('visibilitychange', onVis);
      window.removeEventListener('pointerdown', take, true);
      if (lock) void lock.release().catch(() => {});
      lock = null;
    };
  }, [on]);
}
