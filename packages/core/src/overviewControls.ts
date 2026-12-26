/**
 * [fork] Rules of the overview's climate ring and blinds window (the native app's `SetpointRing` and `BlindRoom`):
 * where a value stands on the ring and which one is under the finger, and what a room's blinds are together.
 */

import type { HassEntity } from './types.js';
import { isGarageDoor } from './garage.js';

/** The ring starts bottom left (degrees clockwise from three o'clock) and goes three quarters around. */
export const RING_START = 135;
export const RING_SWEEP = 270;

export interface RingRange {
  low: number;
  high: number;
}

export interface RingLimits {
  step: number;
  min: number;
  max: number;
}

export const setpointRing = (fahrenheit: boolean): RingRange => (fahrenheit ? { low: 50, high: 86 } : { low: 10, high: 30 });

/** 0…1 along the ring; a value beyond its ends stays at the end. */
export function ringFraction(ring: RingRange, value: number): number {
  return Math.max(0, Math.min(1, (value - ring.low) / (ring.high - ring.low)));
}

/**
 * The target under the finger at `x`, `y` from the ring's centre (y downwards), on the thermostat's grid and within its
 * limits. `from` is the value shown now: the gap at the bottom belongs to the end the finger comes from, so sliding on
 * past an end never jumps to the other one.
 */
export function ringValue(ring: RingRange, x: number, y: number, from: number, sp: RingLimits): number {
  if (sp.step <= 0 || (x === 0 && y === 0)) return from;
  let turn = ((Math.atan2(y, x) * 180) / Math.PI - RING_START) % 360;
  if (turn < 0) turn += 360;
  const was = ringFraction(ring, from);
  let f = turn / RING_SWEEP;
  if (f > 1 || Math.abs(f - was) > 0.5) f = was < 0.5 ? 0 : 1;
  // an end of the ring is not the thermostat's end: a target beyond it stays until the finger is half a step away
  const near = sp.step / 2 / (ring.high - ring.low);
  if ((from < ring.low && f < near) || (from > ring.high && f > 1 - near)) return from;
  const raw = ring.low + f * (ring.high - ring.low);
  const grid = Math.floor(raw / sp.step + 0.5) * sp.step;
  return Math.round(Math.min(sp.max, Math.max(sp.min, grid)) * 100) / 100;
}

export type BlindsState = 'open' | 'closed' | 'moving' | 'partly';

export interface BlindsSummary {
  /** Percent open on average; a blind without a position counts as open unless it is closed. */
  open: number;
  state: BlindsState;
  /** Whether "Open" and "Close" can still do something. */
  canOpen: boolean;
  canClose: boolean;
  /** The blinds that take a position: dragging moves only these. */
  positionable: string[];
}

const SET_POSITION = 4;

/** How far a blind is open (0…100), null when it does not say. */
export function blindPosition(e: HassEntity): number | null {
  const p = e.attributes['current_position'];
  return typeof p === 'number' && Number.isFinite(p) ? Math.max(0, Math.min(100, p)) : null;
}

const takesPosition = (e: HassEntity): boolean => {
  const f = e.attributes['supported_features'];
  return typeof f === 'number' && (f & SET_POSITION) !== 0;
};

const isMoving = (e: HassEntity): boolean => e.state === 'opening' || e.state === 'closing';

/** A cover that is a blind (garage doors have their own views). */
export const isBlind = (e: HassEntity): boolean => e.entity_id.startsWith('cover.') && !isGarageDoor(e);

export function blindsSummary(covers: readonly HassEntity[]): BlindsSummary {
  const closed = covers.map((e) => {
    const p = blindPosition(e);
    return p !== null ? 100 - p : e.state === 'closed' ? 100 : 0;
  });
  const average = covers.length > 0 ? closed.reduce((a, b) => a + b, 0) / covers.length : 100;
  // rounded as "closed": 49.5 % closed are 50, so 50 open
  const open = 100 - Math.round(average);
  const moving = covers.some(isMoving);
  return {
    open,
    state: moving ? 'moving' : open >= 100 ? 'open' : open <= 0 ? 'closed' : 'partly',
    // a blind that does not say how far it is open may stand anywhere unless it is closed
    canOpen: moving || !covers.every((e) => blindPosition(e) === 100),
    canClose: moving || !covers.every((e) => (blindPosition(e) ?? (e.state === 'closed' ? 0 : 100)) === 0),
    positionable: covers.filter(takesPosition).map((e) => e.entity_id),
  };
}

/** Every blind that takes a position already stands there, and none is on its way. */
export function blindsStandAt(covers: readonly HassEntity[], position: number): boolean {
  return !covers.some(isMoving) && covers.every((e) => !takesPosition(e) || blindPosition(e) === position);
}
