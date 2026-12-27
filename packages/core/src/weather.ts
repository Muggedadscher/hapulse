/**
 * [fork] What the weather line and the weather window say and draw: the next change, the hours and days to show, a
 * day's bar, the sun's way, the wind's direction, the class of the UV index. The same rules as the native app's
 * `Weather.swift`. Reading Home Assistant's forecast is weatherForecast.ts.
 */

import type { HassEntity, WeatherForecast } from './types.js';

const HOUR_MS = 3_600_000;

/** What falls from the sky. */
export type WeatherWet = 'rain' | 'snow' | 'hail' | 'thunder';

const WET: Readonly<Record<string, WeatherWet>> = {
  rainy: 'rain',
  pouring: 'rain',
  snowy: 'snow',
  'snowy-rainy': 'snow',
  hail: 'hail',
  lightning: 'thunder',
  'lightning-rainy': 'thunder',
};

export function weatherWet(condition: string | undefined): WeatherWet | null {
  return (condition && WET[condition]) || null;
}

/** The next change: it starts to rain (snow, …), or it stops. `at` is the hour's entry. */
export type WeatherOutlook = { kind: WeatherWet | 'dry'; at: WeatherForecast };

/**
 * Null when nothing changes within `hours`, or without an hourly forecast. The running hour counts as now: what it says
 * is the state's business, so the next change is looked for from the next full hour on.
 */
export function weatherOutlook(state: string, hourly: readonly WeatherForecast[], now: number, hours = 24): WeatherOutlook | null {
  if (state === 'unavailable' || state === 'unknown') return null;
  const ahead = hourly.filter((e) => {
    const at = Date.parse(e.datetime);
    return at > now && at <= now + hours * HOUR_MS && !!e.condition;
  });
  if (weatherWet(state)) {
    const at = ahead.find((e) => !weatherWet(e.condition));
    return at ? { kind: 'dry', at } : null;
  }
  for (const at of ahead) {
    const kind = weatherWet(at.condition);
    if (kind) return { kind, at };
  }
  return null;
}

/** A day's bar within the span of all days (0…1), and where the current temperature sits on it. */
export interface WeatherBar {
  from: number;
  to: number;
  now: number | null;
}

/**
 * One bar per day, null for a day without a low. `current` marks the first day and widens the span: it can be colder
 * now than the day's forecast says.
 */
export function weatherBars(days: readonly WeatherForecast[], current: number | undefined): (WeatherBar | null)[] {
  const ranges = days.map((d) =>
    d.templow === undefined ? null : ([Math.min(d.templow, d.temperature), Math.max(d.templow, d.temperature)] as const));
  const marked = ranges[0] ? current : undefined;
  const all = ranges.flatMap((r) => r ?? []);
  if (marked !== undefined) all.push(marked);
  const lo = Math.min(...all);
  const span = Math.max(...all) - lo;
  const at = (v: number) => (span > 0 ? (v - lo) / span : 0.5);
  return ranges.map((r, i) => r && { from: at(r[0]), to: at(r[1]), now: i === 0 && marked !== undefined ? at(marked) : null });
}

/** Today's sunrise and sunset, in ms. */
export interface SunTimes {
  rise: number;
  set: number;
}

/**
 * From `sun.sun`, which only knows the next ones: one that already was today is tomorrow's a day earlier (off by at most
 * a few minutes).
 */
export function sunToday(sun: HassEntity | undefined, now: number): SunTimes | null {
  const today = (v: unknown): number => {
    const at = new Date(typeof v === 'string' ? v : NaN);
    // the day before by the calendar, so that a change of the clocks does not move it by an hour
    if (at.getTime() >= now && at.toDateString() !== new Date(now).toDateString()) at.setDate(at.getDate() - 1);
    return at.getTime();
  };
  const rise = today(sun?.attributes.next_rising);
  const set = today(sun?.attributes.next_setting);
  return rise < set ? { rise, set } : null;
}

export const WIND_FROM = ['n', 'ne', 'e', 'se', 's', 'sw', 'w', 'nw'] as const;
export type WindFrom = (typeof WIND_FROM)[number];

const POINTS = ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'];

/** `wind_bearing` in degrees; some sources send letters ("SW"). */
export function windBearing(v: unknown): number | null {
  if (typeof v === 'number') return Number.isFinite(v) ? v : null;
  const i = typeof v === 'string' ? POINTS.indexOf(v.toUpperCase()) : -1;
  return i < 0 ? null : i * 22.5;
}

/** The direction the wind comes from, one of eight. */
export function windFrom(bearing: number): WindFrom {
  return WIND_FROM[Math.floor((((bearing % 360) + 360) % 360) / 45 + 0.5) % 8]!;
}

export type UvClass = 'low' | 'moderate' | 'high' | 'veryHigh' | 'extreme';

/** The WHO's classes of the UV index. */
export function uvClass(index: number): UvClass {
  const v = Math.round(index);
  return v < 3 ? 'low' : v < 6 ? 'moderate' : v < 8 ? 'high' : v < 11 ? 'veryHigh' : 'extreme';
}
