/**
 * [fork] What the overview showed the last time, on this device only: whom it greets, which stands there at once while the
 * home is still on its way, how many cameras there are and whether they saw something, for their place until Sentinel answers, the energy card's
 * comparison with yesterday, for the lines it needs, the currency of its costs, whether the pool page had its chart
 * and the front door's page a picture (as in the native app). Forgotten with the sign-out.
 */

const KEY = 'hapulse:start';

export interface LastOverview {
  name?: string | undefined;
  cameras?: number | undefined;
  /** false: no camera saw anything lately */
  events?: false | undefined;
  /** in whole percent; null: there was nothing to compare with */
  change?: number | null | undefined;
  /** the pump ran on one of the last days */
  poolChart?: boolean | undefined;
  currency?: string | undefined;
  /** the front door's page had a picture */
  doorCamera?: boolean | undefined;
}

export function lastOverview(): LastOverview {
  try {
    const stored = JSON.parse(localStorage.getItem(KEY) ?? '{}') as Record<string, unknown> | null;
    const text = (value: unknown) => (typeof value === 'string' && value !== '' ? value : undefined);
    const cameras = stored?.['cameras'];
    const change = stored?.['change'];
    return {
      name: text(stored?.['name']),
      cameras: typeof cameras === 'number' && cameras > 0 ? cameras : undefined,
      events: stored?.['events'] === false ? false : undefined,
      change: typeof change === 'number' || change === null ? change : undefined,
      poolChart: stored?.['poolChart'] === true || undefined,
      currency: text(stored?.['currency']),
      doorCamera: stored?.['doorCamera'] === true || undefined,
    };
  } catch {
    return {};
  }
}

/** Keeps what is given, the rest stays. */
export function keepOverview(shown: LastOverview): void {
  try {
    const next = JSON.stringify({ ...lastOverview(), ...shown });
    if (localStorage.getItem(KEY) !== next) localStorage.setItem(KEY, next);
  } catch {
    // no storage: the next start is grey a little longer
  }
}

export function forgetOverview(): void {
  try {
    localStorage.removeItem(KEY);
  } catch {
    // ignore
  }
}
