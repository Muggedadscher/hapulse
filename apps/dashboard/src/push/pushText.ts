/**
 * [fork] What the notification pages show: what this home can report, and the words that depend on something. Pure, as
 * the app's `PushOffers.swift` (test/push.test.ts).
 */

import { isGarageDoor } from '@hapulse/core';
import type { HassEntity, Registries } from '@hapulse/core';
import type { TFunction } from '../i18n/useT';
import type { PushDevice, PushPrefs } from './client';

export const PUSH_DANGERS = ['smoke', 'gas', 'leak', 'alarm'] as const;
export type PushDanger = (typeof PUSH_DANGERS)[number];

const deviceClass = (e: HassEntity) => (e.entity_id.startsWith('binary_sensor.') ? e.attributes.device_class : undefined);

/** The service's own rules (`apps/push/src/rules.ts`): danger sensors by their device class, hidden ones too. */
export function pushDangers(entities: readonly HassEntity[]): PushDanger[] {
  const found = new Set<PushDanger>();
  for (const e of entities) {
    if (e.entity_id.startsWith('alarm_control_panel.')) found.add('alarm');
    const cls = deviceClass(e);
    if (cls === 'smoke') found.add('smoke');
    else if (cls === 'gas' || cls === 'carbon_monoxide') found.add('gas');
    else if (cls === 'moisture') found.add('leak');
  }
  return PUSH_DANGERS.filter((d) => found.has(d));
}

/** Rain is told with a forecast and at least one window that says whether it is open. */
export const pushHasRain = (entities: readonly HassEntity[]): boolean =>
  entities.some((e) => e.entity_id.startsWith('weather.')) && entities.some((e) => deviceClass(e) === 'window');

/** The service's rule (`apps/push/src/live.ts`): an oven of Home Connect, or a garage door. */
export const pushHasLive = (entities: readonly HassEntity[], registries: Registries | null): boolean =>
  (registries?.entities.some((r) => r.platform === 'home_connect' && r.translation_key === 'oven_current_cavity_temperature') ?? false)
  || entities.some((e) => isGarageDoor(e));

const list = (parts: readonly string[], locale: string) => new Intl.ListFormat(locale, { type: 'conjunction' }).format(parts);

/** "Rauch, Wasser und Alarm" */
export const dangersText = (dangers: readonly PushDanger[], locale: string, t: TFunction): string =>
  list(dangers.map((d) => t(`notify.danger.${d}`)), locale);

/** "Pool, nur wenn niemand zu Hause ist"; with many cameras without their names. */
export const personText = (cameras: readonly string[], locale: string, t: TFunction): string =>
  cameras.length > 0 && cameras.length <= 2 ? t('notify.person.note', { cameras: list(cameras, locale) }) : t('notify.person.noteAll');

export const ringText = (p: PushPrefs, t: TFunction): string =>
  t(!p.ring ? 'notify.off' : p.ringPicture ? 'notify.ring.withPicture' : 'notify.ring.noPicture');

/** Two replies fit next to "Öffnen" and "Live ansehen". */
const MAX_REPLIES = 2;

/**
 * The replies as the page lists them, each with whether it stands in the notification: those not switched off, and of
 * them only as many as fit.
 */
export function pushReplies(options: readonly string[], off: readonly string[]): { text: string; on: boolean }[] {
  let left = MAX_REPLIES;
  return options.map((text) => {
    const on = !off.includes(text) && left > 0;
    if (on) left -= 1;
    return { text, on };
  });
}

/** `ringRepliesOff` after a tap on the switch of `text`. Switching on a third switches off the last of the others. */
export function setPushReply(text: string, on: boolean, options: readonly string[], off: readonly string[]): string[] {
  let shown = pushReplies(options, off).filter((r) => r.on).map((r) => r.text);
  if (!on) shown = shown.filter((r) => r !== text);
  else if (!shown.includes(text)) shown = [...shown.slice(0, MAX_REPLIES - 1), text];
  // replies of a doorbell that is away just now stay as they were
  return [...off.filter((r) => !options.includes(r)), ...options.filter((r) => !shown.includes(r))];
}

/** A quick reply about a parcel has a symbol of its own. */
export const isParcel = (text: string): boolean =>
  /paket|p[äa]ckchen|liefer|parcel|package|deliver|abstell|vor die t|paquete|colis|pacco|encomenda/i.test(text);

/**
 * Why this person is told nothing although they may have chosen it: iOS forbids it on their devices, or none of them has
 * allowed it yet. null: something arrives, or Apple just does not know the device for the moment.
 */
export function pushSilence(own: readonly PushDevice[]): 'denied' | 'none' | null {
  if (own.some((d) => d.state === 'active' || d.state === 'lost')) return null;
  return own.some((d) => d.state === 'denied') ? 'denied' : 'none';
}
