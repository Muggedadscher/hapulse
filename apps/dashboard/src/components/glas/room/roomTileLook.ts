/**
 * [fork] What a tile of the room page shows and does (the native app's `EntityRoomTile`): the colour of its circle and
 * what a tap means. DOM-free; test in test/roomTileLook.test.ts.
 */

import { contactStatus, domainOf, garageStatus, isGarageDoor, isToggleable, overviewLook } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { binaryOnType } from '../../cards/SensorTile';

/** `lit-*` = the full colour of a device that is on, `soft-*` = a state in its soft tone, `warn` = attention. */
export type RoomTileChip = 'lit-yellow' | 'lit-green' | 'lit-teal' | 'lit-blue' | 'soft-green' | 'soft-red' | 'soft-blue' | 'warn';

const LIT_DOMAINS = new Set(['light', 'switch', 'fan', 'media_player', 'vacuum', 'input_boolean']);
const BINARY = { danger: 'soft-red', positive: 'soft-green', info: 'warn', accent: 'soft-blue' } as const;
const GATE = { closed: 'soft-green', open: 'soft-red', moving: 'soft-red', unavailable: 'warn' } as const;

/** The colour of the circle; none for what is off, runs only (a button) or has no state worth a colour (a sensor). */
export function roomTileChip(e: HassEntity): RoomTileChip | undefined {
  const domain = domainOf(e.entity_id);
  if (domain === 'cover' && isGarageDoor(e)) return GATE[garageStatus(e.state)];
  if (contactStatus(e.state) === 'unavailable') return undefined;
  if (domain === 'binary_sensor') return e.state === 'on' ? BINARY[binaryOnType(e.attributes['device_class'] as string | undefined)] : undefined;
  if (domain === 'lock') return e.state === 'locked' ? 'soft-green' : 'soft-red';
  if (!LIT_DOMAINS.has(domain)) return undefined;
  const { on, tone } = overviewLook(e);
  return on ? `lit-${tone}` : undefined;
}

export type RoomTileAction =
  /** switches the device, the tile is its switch */
  | { kind: 'toggle'; domain: string }
  /** runs once (a button, a script) */
  | { kind: 'run'; domain: string; service: string }
  /** opens the detail */
  | { kind: 'open' };

/** What a tap on the tile does. A device that does not answer opens its detail, which says why. */
export function roomTileAction(e: HassEntity): RoomTileAction {
  const domain = domainOf(e.entity_id);
  if (e.state === 'unavailable') return { kind: 'open' };
  if (isToggleable(domain)) return e.state === 'unknown' ? { kind: 'open' } : { kind: 'toggle', domain };
  if (domain === 'button' || domain === 'input_button') return { kind: 'run', domain, service: 'press' };
  if (domain === 'script') return { kind: 'run', domain, service: 'turn_on' };
  return { kind: 'open' };
}

/** How many of the page's four columns a section takes: one per tile, two for each wide one (climate, blinds, cameras). */
export function roomSectionSpan(key: string, count: number): number {
  const tiles = Math.max(1, count);
  return Math.min(4, key === 'climate' || key === 'cover' || key === 'nvrCameras' ? tiles * 2 : tiles);
}
