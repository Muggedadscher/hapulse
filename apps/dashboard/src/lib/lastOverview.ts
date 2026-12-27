/**
 * [fork] What the overview showed the last time, on this device only: whom it greets and the main room's name, so both
 * stand there at once while the home is still on its way (as in the native app). Forgotten with the sign-out.
 */

const KEY = 'hapulse:start';

export interface LastOverview {
  name?: string | undefined;
  room?: string | undefined;
}

export function lastOverview(): LastOverview {
  try {
    const stored = JSON.parse(localStorage.getItem(KEY) ?? '{}') as Record<string, unknown> | null;
    const text = (value: unknown) => (typeof value === 'string' && value !== '' ? value : undefined);
    return { name: text(stored?.['name']), room: text(stored?.['room']) };
  } catch {
    return {};
  }
}

export function keepOverview(shown: LastOverview): void {
  try {
    const next = JSON.stringify(shown);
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
