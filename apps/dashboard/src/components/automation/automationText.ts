/** [fork] How the automations page says times, hours and what started a run. */

import { AUTOMATION_GENERAL } from '@hapulse/core';
import type { AutomationTrigger, HassEntity, HassEntityMap } from '@hapulse/core';
import type { TFunction } from '../../i18n/useT';

const startOfDay = (ms: number, days = 0) => {
  const d = new Date(ms);
  return new Date(d.getFullYear(), d.getMonth(), d.getDate() + days).getTime();
};

export const timeText = (at: number, locale: string) => new Intl.DateTimeFormat(locale, { timeStyle: 'short' }).format(at);
export const secondsText = (at: number, locale: string) => new Intl.DateTimeFormat(locale, { timeStyle: 'medium' }).format(at);

/** "Heute, 21:00", "Gestern, 12:51", "23. Okt.", "Nie". */
export function whenText(at: number | null, now: number, t: TFunction, locale: string): string {
  if (at === null) return t('automations.time.never');
  if (at >= startOfDay(now)) return `${t('entityDetail.today')}, ${timeText(at, locale)}`;
  if (at >= startOfDay(now, -1)) return `${t('entityDetail.yesterday')}, ${timeText(at, locale)}`;
  const otherYear = new Date(at).getFullYear() !== new Date(now).getFullYear();
  return new Intl.DateTimeFormat(locale, { day: 'numeric', month: 'short', ...(otherYear ? { year: 'numeric' as const } : {}) }).format(at);
}

/** The hours of a day without a clock change, so that each has its own word. */
function hourFormat(locale: string) {
  const format = new Intl.DateTimeFormat(locale, { hour: 'numeric', timeZone: 'UTC' });
  return { format, twelve: /^h1[12]$/.test(format.resolvedOptions().hourCycle ?? '') };
}
const atHour = (hour: number) => hour * 3_600_000;

/** "20 Uhr", "20:00", "8 PM" */
export function hourText(hour: number, t: TFunction, locale: string): string {
  const { format, twelve } = hourFormat(locale);
  return twelve ? format.format(atHour(hour)) : t('energy.chart.hourLast', { hour });
}

/** "6–7 Uhr", "6:00–7:00", "6 – 7 AM" */
export function hourRangeText(hour: number, t: TFunction, locale: string): string {
  const { format, twelve } = hourFormat(locale);
  if (!twelve) {
    const end = hourText(hour + 1, t, locale);
    return end.includes(':') ? `${hour}:00–${end}` : `${hour}–${end}`;
  }
  return hour < 23 ? format.formatRange(atHour(hour), atHour(hour + 1)) : `${format.format(atHour(hour))} – ${format.format(0)}`;
}

/** Under a day's bars: "0", "6", "12", "18" and "24 Uhr"; with a 12-hour clock "12 AM", "6 AM", "12 PM", "6 PM" and no end. */
export function hourMarks(t: TFunction, locale: string): { at: string[]; end: string } {
  const { twelve } = hourFormat(locale);
  return {
    at: [0, 6, 12, 18].map((h) => (twelve ? hourText(h, t, locale) : String(h))),
    end: twelve ? '' : hourText(24, t, locale),
  };
}

export const groupText = (category: string, t: TFunction) =>
  category === AUTOMATION_GENERAL ? t('automations.section.generalLabel') : category;

/** What started a run; null while Home Assistant has not said. */
export function triggerText(
  trigger: AutomationTrigger | null,
  entities: HassEntityMap,
  nameOf: (e: HassEntity) => string,
  t: TFunction,
): string | null {
  switch (trigger) {
    case null:
      return null;
    case 'time':
      return t('automations.trigger.time');
    case 'sun':
      return t('automations.trigger.sun');
    case 'system':
      return 'Home Assistant';
    case 'other':
      return t('automations.trigger.unknown');
    default: {
      const entity = entities[trigger];
      return entity ? nameOf(entity) : trigger;
    }
  }
}
