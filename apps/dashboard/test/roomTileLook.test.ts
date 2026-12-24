/** [fork] The room page's tiles (components/glas/room/roomTileLook.ts): colour, tap and width as in the native app. */
import { describe, expect, it } from 'vitest';
import type { HassEntity } from '@hapulse/core';
import { roomSectionSpan, roomTileAction, roomTileChip } from '../src/components/glas/room/roomTileLook';

const e = (entity_id: string, state: string, attributes: Record<string, unknown> = {}) =>
  ({ entity_id, state, attributes }) as unknown as HassEntity;

describe('roomTileChip', () => {
  it('full colour for what is on, none for what is off', () => {
    expect(roomTileChip(e('light.a', 'on'))).toBe('lit-yellow');
    expect(roomTileChip(e('light.a', 'off'))).toBeUndefined();
    expect(roomTileChip(e('switch.a', 'on'))).toBe('lit-green');
    expect(roomTileChip(e('fan.a', 'on'))).toBe('lit-teal');
    expect(roomTileChip(e('media_player.a', 'idle'))).toBe('lit-blue');
  });

  it('a soft tone for locks, gates and sensors', () => {
    expect(roomTileChip(e('lock.a', 'locked'))).toBe('soft-green');
    expect(roomTileChip(e('lock.a', 'jammed'))).toBe('soft-red');
    expect(roomTileChip(e('cover.a', 'open', { device_class: 'garage' }))).toBe('soft-red');
    expect(roomTileChip(e('binary_sensor.a', 'on', { device_class: 'smoke' }))).toBe('soft-red');
    expect(roomTileChip(e('binary_sensor.a', 'on', { device_class: 'window' }))).toBe('warn');
    expect(roomTileChip(e('binary_sensor.a', 'off', { device_class: 'window' }))).toBeUndefined();
  });

  it('a device that does not answer never looks fine', () => {
    expect(roomTileChip(e('lock.a', 'unavailable'))).toBeUndefined();
    expect(roomTileChip(e('light.a', 'unavailable'))).toBeUndefined();
    expect(roomTileChip(e('cover.a', 'unavailable', { device_class: 'gate' }))).toBe('warn');
  });

  it('no colour for values', () => {
    expect(roomTileChip(e('sensor.a', '21.4'))).toBeUndefined();
    expect(roomTileChip(e('number.a', '5'))).toBeUndefined();
  });
});

describe('roomTileAction', () => {
  it('switches what can be switched', () => {
    expect(roomTileAction(e('light.a', 'off'))).toEqual({ kind: 'toggle', domain: 'light' });
    expect(roomTileAction(e('input_boolean.a', 'on'))).toEqual({ kind: 'toggle', domain: 'input_boolean' });
  });

  it('never opens a lock or a gate, and shows why a device does not answer', () => {
    for (const x of [e('lock.a', 'locked'), e('cover.a', 'closed', { device_class: 'garage' }), e('vacuum.a', 'docked'), e('light.a', 'unavailable'), e('button.a', 'unavailable')]) {
      expect(roomTileAction(x)).toEqual({ kind: 'open' });
    }
  });

  it('runs buttons and scripts with their own service', () => {
    expect(roomTileAction(e('button.a', 'unknown'))).toEqual({ kind: 'run', domain: 'button', service: 'press' });
    expect(roomTileAction(e('input_button.a', '2026-12-24T00:00:00Z'))).toEqual({ kind: 'run', domain: 'input_button', service: 'press' });
    expect(roomTileAction(e('script.a', 'off'))).toEqual({ kind: 'run', domain: 'script', service: 'turn_on' });
  });
});

describe('roomSectionSpan', () => {
  it('one column per tile, two per wide tile, at most four', () => {
    expect([1, 2, 5].map((n) => roomSectionSpan('light', n))).toEqual([1, 2, 4]);
    expect([0, 1, 2, 3].map((n) => roomSectionSpan('climate', n))).toEqual([2, 2, 4, 4]);
    expect(roomSectionSpan('nvrCameras', 1)).toBe(2);
  });
});
