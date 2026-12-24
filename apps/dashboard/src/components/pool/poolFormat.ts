/**
 * [fork] Display formatting for the Pool page (pure, tested in test/poolFormat.test.ts).
 */

import type { TFunction } from '../../i18n/useT';

/**
 * Remaining time for the manual-run ring. Under an hour "29:59" + "min"; from an hour on
 * "23:59" + "h" — seconds tick uselessly on long runs, and "23:59:46" does not fit the ring.
 */
export function formatRingCountdown(totalSec: number): { value: string; unit: 'h' | 'min' } {
  const s = Math.max(0, Math.round(totalSec));
  if (s >= 3600) {
    const h = Math.floor(s / 3600);
    const m = Math.floor((s % 3600) / 60);
    return { value: `${h}:${String(m).padStart(2, '0')}`, unit: 'h' };
  }
  const m = Math.floor(s / 60);
  return { value: `${m}:${String(s % 60).padStart(2, '0')}`, unit: 'min' };
}

export type UntilLabel =
  | { kind: 'today'; time: string }
  | { kind: 'tomorrow'; time: string }
  | { kind: 'day'; time: string; day: string };

/** Local midnights from `now` to `at`: 0 today, 1 tomorrow (rounded: a day of a clock change has 23 or 25 hours). */
function daysAhead(at: Date, now: Date): number {
  const dayStart = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  return Math.round((dayStart(at) - dayStart(now)) / 86_400_000);
}

/** "until 15:11" — says "tomorrow" / the weekday when the end is not today (a 24 h run read at 15:11). */
export function formatUntil(end: Date, now: Date, locale: string): UntilLabel {
  const time = new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' }).format(end);
  const days = daysAhead(end, now);
  if (days <= 0) return { kind: 'today', time };
  if (days === 1) return { kind: 'tomorrow', time };
  return { kind: 'day', time, day: new Intl.DateTimeFormat(locale, { weekday: 'short' }).format(end) };
}

/** "Läuft bis 15:11", "Läuft bis morgen, 15:11", "Läuft bis Mi, 15:11". */
export function runsUntil(t: TFunction, locale: string, end: Date, now: Date): string {
  const u = formatUntil(end, now, locale);
  if (u.kind === 'today') return t('pool.manual.runsUntil', { time: u.time });
  if (u.kind === 'tomorrow') return t('pool.manual.runsUntilTomorrow', { time: u.time });
  return t('pool.manual.runsUntilDay', { day: u.day, time: u.time });
}

/** "heute, 12:00", "morgen, 12:00", "Mi., 12:00". */
export function formatMoment(at: Date, now: Date, locale: string): string {
  const time = new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' }).format(at);
  const days = daysAhead(at, now);
  const day = days === 0 || days === 1
    ? new Intl.RelativeTimeFormat(locale, { numeric: 'auto' }).format(days, 'day')
    : new Intl.DateTimeFormat(locale, { weekday: 'short' }).format(at);
  return `${day}, ${time}`;
}
