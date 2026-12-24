/**
 * [fork] A scene's words on the scenes page, as the native app has them (`HAPulseKit/Home/ScenesPage.swift`): its name
 * next to its room, and when it was used last.
 */

import { stripRoomName } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import type { TFunction } from '../../i18n/useT';

/** The name in Home Assistant, else the entity id's; it picks symbol and colour. */
export function sceneHaName(scene: HassEntity): string {
  return ((scene.attributes.friendly_name as string | undefined) ?? scene.entity_id.split('.')[1]!).replace(/_/g, ' ');
}

/** The name a scene goes by next to its room: the user's own one as it is, else Home Assistant's without the room's. */
export function sceneNameInRoom(scene: HassEntity, own: string | undefined, room: string | null): string {
  if (own) return own;
  const name = sceneHaName(scene);
  return room ? stripRoomName(name, room) : name;
}

const MINUTE = 60_000;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;

/** When a scene was used last ("vor 1h"), after a week the date ("9. Juli 2026"). */
export function sceneTimeText(t: TFunction, locale: string, at: number | null, now: number): string {
  if (at === null) return t('scenes.time.never');
  const ms = now - at;
  if (ms < MINUTE) return t('scenes.time.justNow');
  if (ms < HOUR) return t('scenes.time.minutesAgo', { count: Math.floor(ms / MINUTE) });
  if (ms < DAY) return t('scenes.time.hoursAgo', { count: Math.floor(ms / HOUR) });
  if (ms < 2 * DAY) return t('scenes.time.yesterday');
  if (ms < 7 * DAY) return t('scenes.time.daysAgo', { count: Math.floor(ms / DAY) });
  return new Intl.DateTimeFormat(locale, { day: 'numeric', month: 'long', year: 'numeric' }).format(at);
}
