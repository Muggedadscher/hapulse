/** [fork] Words the row on "Sicherheit" and the page "Haustür" share. */

import type { DoorLockState } from '@hapulse/core';
import type { TKey } from '../i18n/useT';

export function doorStateKey(state: DoorLockState): TKey {
  return `door.state.${state}`;
}

const DAY_MS = 86_400_000;

/** "08:42" today, "Mo., 08:42" within a week, "12. Dez., 08:42" before that. */
export function doorWhen(at: number, now: number, locale: string): string {
  const time: Intl.DateTimeFormatOptions = { hour: '2-digit', minute: '2-digit' };
  if (new Date(at).toDateString() === new Date(now).toDateString()) return new Intl.DateTimeFormat(locale, time).format(at);
  const day: Intl.DateTimeFormatOptions = now - at < 6 * DAY_MS ? { weekday: 'short' } : { day: 'numeric', month: 'short' };
  return new Intl.DateTimeFormat(locale, { ...day, ...time }).format(at);
}
