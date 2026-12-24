/** [fork] How the system page says its values, changes and times. */

import { formatDataSize, formatNumber } from '@hapulse/core';
import type { SystemMetric } from '@hapulse/core';
import type { TFunction } from '../../i18n/useT';

/** Whole percent as the language writes it (German "82 %", English "82%"). */
export function percentText(value: number, locale: string): string {
  return new Intl.NumberFormat(locale, { style: 'percent', maximumFractionDigits: 0 }).format(Math.round(value) / 100);
}

export function metricText({ value }: SystemMetric, t: TFunction, locale: string): string {
  switch (value.kind) {
    case 'missing':
      return '–';
    case 'text':
      return value.text;
    case 'size':
      return formatDataSize(value.bytes, locale);
    case 'number': {
      const decimals = value.value < 10 ? 1 : 0;
      const number = formatNumber(value.value, locale, { minDecimals: decimals, maxDecimals: decimals });
      return value.unit ? `${number} ${value.unit}` : number;
    }
    case 'started':
      return value.days > 0
        ? t('system.monitor.startedDays', { count: value.days, hours: value.hours })
        : t('system.monitor.startedHours', { hours: value.hours });
  }
}

const startOfDay = (ms: number, days = 0) => {
  const d = new Date(ms);
  return new Date(d.getFullYear(), d.getMonth(), d.getDate() + days).getTime();
};

/** "Heute", "Gestern", then the date ("Sonntag, 20. Dezember"). */
export function dayTitle(day: number, now: number, t: TFunction, locale: string): string {
  if (day >= startOfDay(now)) return t('entityDetail.today');
  if (day >= startOfDay(now, -1)) return t('entityDetail.yesterday');
  const otherYear = new Date(day).getFullYear() !== new Date(now).getFullYear();
  return new Intl.DateTimeFormat(locale, { weekday: 'long', day: 'numeric', month: 'long', ...(otherYear ? { year: 'numeric' as const } : {}) }).format(day);
}

/** When a change was: "Jetzt" in its first minute, then the time; of an earlier day "Gestern" or the date, where no
 *  heading says the day. */
export function changeTime(at: number, now: number, t: TFunction, locale: string, underDay = false): string {
  if (now - at < 60_000) return t('energy.now.title');
  if (underDay || at >= startOfDay(now)) return new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' }).format(at);
  if (at >= startOfDay(now, -1)) return t('entityDetail.yesterday');
  return new Intl.DateTimeFormat(locale, { day: 'numeric', month: 'numeric' }).format(at);
}
