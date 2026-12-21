/**
 * [fork] Wake a wall tablet when it rings. A page can keep a screen on but never wake one (app/useWakeLock.ts); in the
 * Fully Kiosk Browser its JavaScript interface can: it ends Fully's screensaver, which would cover the ring window, and
 * turns a dark screen on. The interface (`window.fully`) exists only there and only with "Enable JavaScript Interface"
 * on; everywhere else nothing happens. Fully starts its screensaver again by itself after its own idle time.
 */

type FullyApi = { stopScreensaver?: () => void; turnScreenOn?: () => void };

export function wakeKiosk(): void {
  const fully = (window as unknown as { fully?: FullyApi }).fully;
  if (!fully) return;
  // called as methods: Android's bridge refuses a detached function. One failing call must not stop the other, or the ring
  try {
    fully.turnScreenOn?.();
  } catch {
    /* older Fully version */
  }
  try {
    fully.stopScreensaver?.();
  } catch {
    /* older Fully version */
  }
}
