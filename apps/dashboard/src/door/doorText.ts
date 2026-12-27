/** [fork] Words the row on "Sicherheit", the page "Haustür" and its windows share (the app's `DoorText.swift`). */

import { DOOR_FINGERS, DOOR_HANDS, doorFingerKey, doorFingerStored, tidyDoorName } from '@hapulse/core';
import type { DoorEnroll, DoorFinger, DoorFingerUse, DoorGuest, DoorView } from '@hapulse/core';
import type { TFunction, TKey } from '../i18n/useT';

export function doorStateKey(state: DoorView): TKey {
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

/** "Heute, 17:00", "Mo., 08:42", "Noch nicht": when a finger opened last. */
export function doorUseText(use: DoorFingerUse, now: number, t: TFunction, locale: string): string {
  if (use === 'not-yet') return t('door.fp.usedNotYet');
  if (use === 'not-lately') return t('door.fp.usedNotLately');
  const on = new Date(use.at).toDateString();
  const yesterday = new Date(now);
  yesterday.setDate(yesterday.getDate() - 1);
  const day = on === new Date(now).toDateString() ? t('door.act.today') : on === yesterday.toDateString() ? t('door.act.yesterday') : null;
  return day ? `${day}, ${new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' }).format(use.at)}` : doorWhen(use.at, now, locale);
}

/** "22. Dezember", with the year when it is not this one. */
export function doorDate(at: number, now: number, locale: string): string {
  const year = new Date(at).getFullYear() === new Date(now).getFullYear() ? {} : { year: 'numeric' as const };
  return new Intl.DateTimeFormat(locale, { day: 'numeric', month: 'long', ...year }).format(at);
}

/** A stored label in the UI's language; a name somebody wrote stays. */
export function doorFingerName(label: string, t: TFunction): string {
  const key = doorFingerKey(label);
  return key ? t(`door.fingerName.${key}`) : label;
}

/** A typed name as the controller stores it: one of the usual names in the UI's language stays that finger in every language. */
export function doorFingerToStore(typed: string, t: TFunction): string {
  const name = tidyDoorName(typed);
  for (const f of DOOR_FINGERS) {
    for (const h of DOOR_HANDS) {
      const stored = doorFingerStored(f, h);
      if (doorFingerName(stored, t).toLowerCase() === name.toLowerCase()) return stored;
    }
  }
  return name;
}

export function doorFingerCount(n: number, t: TFunction): string {
  return n === 0 ? t('door.fp.none') : t('door.fp.count', { count: n });
}

/** "Angelernt am 22. Dezember"; a finger the sensor lost says so. */
export function doorEnrolledText(f: DoorFinger, t: TFunction, locale: string): string {
  if (!f.print) return t('door.fp.noPrint');
  return f.enrolledAt === null ? t('door.fp.enrolled') : t('door.fp.enrolledOn', { date: doorDate(f.enrolledAt, Date.now(), locale) });
}

/** "Darf öffnen bis 6. Januar 2027" */
export function doorUntilText(g: DoorGuest, now: number, t: TFunction, locale: string): string {
  if (g.until === null) return t('door.guest.forever');
  return t(g.expired ? 'door.guest.expiredOn' : 'door.guest.until', { date: doorDate(g.until, now, locale) });
}

/** What the window says to a step of enrolling. `you`: the finger is the signed-in person's own. */
export function doorEnrollText(e: DoorEnroll, finger: string, person: string, you: boolean, t: TFunction): { title: string; text: string } {
  switch (e.step) {
    case 'start':
      return { title: t('door.enroll.start'), text: t('door.enroll.startSub') };
    case 'touch':
      return { title: t('door.enroll.touch'), text: t('door.enroll.touchSub') };
    case 'lift':
    case 'again':
      return { title: t('door.enroll.again'), text: t('door.enroll.againSub') };
    case 'done': {
      const key = doorFingerKey(finger);
      const by = key ? t(`door.fingerWith.${key}`) : finger;
      return { title: t('door.enroll.done'), text: you ? t('door.enroll.doneYou', { finger: by }) : t('door.enroll.doneOther', { name: person, finger: by }) };
    }
    case 'failed': {
      if (e.reason === 'timeout') return { title: t('door.enroll.timeout'), text: t('door.enroll.timeoutSub') };
      // `unseen` never stands here: the controller's list decides (doorFingers.ts)
      const why = e.reason === 'mismatch' || e.reason === 'unclear' || e.reason === 'cancelled' || e.reason === 'offline' ? e.reason : 'error';
      return { title: t('door.enroll.failed'), text: t(`door.enroll.${why}`) };
    }
  }
}
