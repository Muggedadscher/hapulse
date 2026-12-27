// Notification texts: a text is a key of HAPulse's dictionaries plus values, and becomes words only per device, in that
// device's language. So one event is one note, whoever gets it.

import { LOCALES, translate, type Dict, type Locale } from '@hapulse/core';
import de from '@hapulse/core/locales/de.json';
import en from '@hapulse/core/locales/en.json';
import es from '@hapulse/core/locales/es.json';
import fr from '@hapulse/core/locales/fr.json';
import it from '@hapulse/core/locales/it.json';
import pt from '@hapulse/core/locales/pt.json';
import sv from '@hapulse/core/locales/sv.json';

const DICTS: Record<Locale, Dict> = { de, en, es, fr, it, pt, sv };

/** `time` = clock time ("16:43"), `hour` = as short as the language writes it ("17 Uhr", "5 PM"), `list` = "A, B und C". */
export type TextValue = string | number | { time: number } | { hour: number } | { list: string[] };

export interface Text {
  key: string;
  vars?: Record<string, TextValue>;
}

/** The dictionary language for a device's language tag ("de-DE"); English for a language HAPulse does not have. */
export function localeOf(tag: string | undefined): Locale {
  const base = (tag ?? '').split(/[-_]/)[0]!.toLowerCase();
  return LOCALES.find((l) => l === base) ?? 'en';
}

/** The full tag where its language is ours ("en-GB" keeps the 24-hour clock), else the dictionary's. */
function formatTag(tag: string | undefined): string {
  const locale = localeOf(tag);
  const clean = (tag ?? '').replace(/_/g, '-');
  if (clean.toLowerCase().split('-')[0] !== locale) return locale;
  try {
    return Intl.getCanonicalLocales(clean)[0] ?? locale;
  } catch {
    return locale;
  }
}

function valueText(v: TextValue, tag: string, timeZone: string): string | number {
  if (typeof v !== 'object') return v;
  const clock = (ms: number) => new Intl.DateTimeFormat(tag, { timeStyle: 'short', timeZone }).format(ms);
  if ('time' in v) return clock(v.time);
  if ('hour' in v) {
    const full = new Intl.DateTimeFormat('en', { minute: 'numeric', timeZone }).format(v.hour) === '0';
    const hour = new Intl.DateTimeFormat(tag, { hour: 'numeric', timeZone }).format(v.hour);
    // "Rain from 17" reads like a date: languages that write the bare number get the full clock time
    return full && !/^\d+$/.test(hour) ? hour : clock(v.hour);
  }
  return new Intl.ListFormat(tag, { type: 'conjunction' }).format(v.list);
}

export function renderText(text: Text, deviceTag: string | undefined, timeZone: string): string {
  const locale = localeOf(deviceTag);
  const tag = formatTag(deviceTag);
  const vars = Object.fromEntries(Object.entries(text.vars ?? {}).map(([k, v]) => [k, valueText(v, tag, timeZone)]));
  return translate(DICTS[locale], DICTS.en, locale, text.key, vars);
}

/** Whether every dictionary has this key (or its plural forms); for the tests. */
export function hasText(key: string): boolean {
  return LOCALES.every((l) => key in DICTS[l] || (`${key}.one` in DICTS[l] && `${key}.other` in DICTS[l]));
}
