/**
 * [fork] The weather's words and numbers in the UI language: the line under the overview's greeting and the weather
 * window (the native app's `WeatherText.swift`).
 */

import {
  formatNumber, uvClass, weatherOutlook, weatherWet, windBearing, windFrom,
  type HassEntity, type Locale, type SunTimes, type WeatherForecast,
} from '@hapulse/core';
import type { TFunction } from '../../../i18n/useT';
import type { Forecast } from '../../../ha/useWeatherForecast';

const NBSP = '\u00a0';

const text = (v: unknown, fallback: string) => (typeof v === 'string' && v ? v : fallback);
const num = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) ? v : undefined);
/** −0.4 is "0", not "-0". */
const whole = (v: number, locale: Locale) => formatNumber(Math.round(v) || 0, locale);

/** "8°" */
export const degrees = (v: number, locale: Locale) => `${whole(v, locale)}°`;

/** "8 °C"; null when the source reports none. */
export function temperature(e: HassEntity, locale: Locale): string | null {
  const v = num(e.attributes.temperature);
  return v === undefined ? null : `${whole(v, locale)}${NBSP}${text(e.attributes.temperature_unit, '°C')}`;
}

/** "21 Uhr", "9 PM" */
export const hour = (at: number, locale: Locale) => new Intl.DateTimeFormat(locale, { hour: 'numeric' }).format(at);

/** Over a column of the hours: "21"; with a twelve-hour clock "9 PM". */
export function shortHour(at: number, locale: Locale): string {
  const format = new Intl.DateTimeFormat(locale, { hour: 'numeric' });
  if (/^h1[12]$/.test(format.resolvedOptions().hourCycle ?? '')) return format.format(at);
  return format.formatToParts(at).find((p) => p.type === 'hour')?.value ?? format.format(at);
}

/** "08:15" */
export const clock = (at: number, locale: Locale) => new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' }).format(at);

/** "Heute", "Fr" */
export function dayName(at: number, now: number, t: TFunction, locale: Locale): string {
  return new Date(at).toDateString() === new Date(now).toDateString()
    ? t('home.chipmodals.weather.today')
    : new Intl.DateTimeFormat(locale, { weekday: 'short' }).format(at);
}

/** "0,2 mm", "12 mm"; null when nothing falls, or so little that it would read as zero. */
export function amount(v: number | undefined, e: HassEntity, locale: Locale): string | null {
  if (v === undefined || v < 0.05) return null;
  return `${formatNumber(v, locale, { maxDecimals: v < 10 ? 1 : 0 })}${NBSP}${text(e.attributes.precipitation_unit, 'mm')}`;
}

/** "Regen ab 21 Uhr", for the line; null when the sky stays as it is. */
export function nextChange(e: HassEntity, hourly: readonly WeatherForecast[], now: number, t: TFunction, locale: Locale): string | null {
  const next = weatherOutlook(e.state, hourly, now);
  return next && t(`glas.weather.line.${next.kind}`, { time: hour(Date.parse(next.at.datetime), locale) });
}

/** "Ab 21 Uhr leichter Regen. Morgen 6 mm Regen."; null when there is nothing to tell. */
export function sentence(e: HassEntity, { hourly, daily }: Forecast, now: number, t: TFunction, locale: Locale): string | null {
  const out: string[] = [];
  const next = weatherOutlook(e.state, hourly, now);
  if (next) {
    const mm = next.at.precipitation;
    // the weather services call it light below 2.5 mm an hour
    const light = next.kind === 'rain' && mm !== undefined && mm < 2.5 && e.attributes.precipitation_unit !== 'in';
    out.push(t(`glas.weather.next.${light ? 'lightRain' : next.kind}`, { time: hour(Date.parse(next.at.datetime), locale) }));
  }
  const tomorrow = new Date(now);
  tomorrow.setDate(tomorrow.getDate() + 1);
  const day = daily.find((d) => new Date(d.datetime).toDateString() === tomorrow.toDateString());
  const falls = day && amount(day.precipitation, e, locale);
  if (falls) {
    const wet = weatherWet(day.condition);
    out.push(t(`glas.weather.tomorrow.${wet === 'rain' || wet === 'thunder' ? 'rain' : 'any'}`, { amount: falls }));
  }
  return out.length > 0 ? out.join(' ') : null;
}

/** "Höchstens 10°, mindestens 8°"; null without a low. */
export function highLow(day: WeatherForecast | undefined, t: TFunction, locale: Locale): string | null {
  if (day?.templow === undefined) return null;
  return t('glas.weather.highLow', { high: degrees(day.temperature, locale), low: degrees(day.templow, locale) });
}

/** "Noch 7 Std. 41 Min. hell"; null at night. */
export function daylight(sun: SunTimes, now: number, t: TFunction, locale: Locale): string | null {
  const minutes = now >= sun.rise ? Math.floor((sun.set - now) / 60_000) : 0;
  if (minutes < 1) return null;
  const unit = (value: number, name: 'hour' | 'minute') =>
    value > 0 ? [new Intl.NumberFormat(locale, { style: 'unit', unit: name, unitDisplay: 'short' }).format(value)] : [];
  const duration = [...unit(Math.floor(minutes / 60), 'hour'), ...unit(minutes % 60, 'minute')].join(' ');
  return t('glas.weather.daylight', { duration });
}

export type WeatherTileKind =
  | 'wind' | 'humidity' | 'uvIndex' | 'pressure' | 'feelsLike' | 'cloudCover' | 'visibility' | 'dewPoint' | 'gusts';

export interface WeatherTile {
  kind: WeatherTileKind;
  title: string;
  value: string;
  /** Beside the value: "hPa", "Niedrig"; for the wind below it: "km/h aus Südwest". */
  unit?: string;
  /** The last line: "Böen 46 km/h". */
  note?: string;
  /** The wind's bearing or the UV index, for the picture. */
  number?: number;
}

/**
 * Everything the source reports: what belongs together shares a tile, and a figure whose partner is missing gets one of
 * its own.
 */
export function weatherTiles(e: HassEntity, t: TFunction, locale: Locale): WeatherTile[] {
  const a = e.attributes;
  const title = (kind: WeatherTileKind) => t(`home.chipmodals.weather.stat.${kind}`);
  const one = (v: number) => formatNumber(v, locale, { maxDecimals: 1 });
  const degreeUnit = text(a.temperature_unit, '°C');
  const speedUnit = text(a.wind_speed_unit, 'km/h');
  const measured = (v: number | undefined, unit: string, format: (v: number) => string) => (v === undefined ? null : format(v) + NBSP + unit);
  const int = (v: number) => whole(v, locale);

  const wind = num(a.wind_speed);
  const humidity = num(a.humidity);
  const uv = num(a.uv_index);
  const pressure = num(a.pressure);
  const gusts = measured(num(a.wind_gust_speed), speedUnit, int);
  const dew = measured(num(a.dew_point), degreeUnit, one);
  const sight = measured(num(a.visibility), text(a.visibility_unit, 'km'), one);
  const feels = measured(num(a.apparent_temperature), degreeUnit, int);
  const clouds = measured(num(a.cloud_coverage), '%', int);

  const out: WeatherTile[] = [];
  const add = (kind: WeatherTileKind, value: string, more: Partial<WeatherTile> = {}) => out.push({ kind, title: title(kind), value, ...more });
  const note = (kind: WeatherTileKind, value: string | null) => (value ? { note: `${title(kind)} ${value}` } : {});

  if (wind !== undefined) {
    const bearing = windBearing(a.wind_bearing);
    add('wind', int(wind), {
      unit: bearing === null ? speedUnit : t(`glas.weather.windFrom.${windFrom(bearing)}`, { unit: speedUnit }),
      ...note('gusts', gusts),
      ...(bearing === null ? {} : { number: bearing }),
    });
  } else if (gusts) add('gusts', gusts);
  if (humidity !== undefined) add('humidity', int(humidity) + NBSP + '%', note('dewPoint', dew));
  else if (dew) add('dewPoint', dew);
  if (uv !== undefined) add('uvIndex', int(uv), { unit: t(`glas.weather.uv.${uvClass(uv)}`), number: uv });
  if (pressure !== undefined) {
    // inches of mercury say nothing without their decimals; hectopascals never read "1.028"
    const value = pressure < 100 ? formatNumber(pressure, locale, { maxDecimals: 2 }) : new Intl.NumberFormat(locale, { maximumFractionDigits: 0, useGrouping: false }).format(pressure);
    add('pressure', value, { unit: text(a.pressure_unit, 'hPa'), ...note('visibility', sight) });
  } else if (sight) add('visibility', sight);
  if (feels) add('feelsLike', feels);
  if (clouds) add('cloudCover', clouds);
  return out;
}
