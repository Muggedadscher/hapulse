/**
 * [fork] The devices page's rules (core `devicesPage.ts`), the same cases as the native app's `DevicesTests.swift`. The
 * search, the filters and what a row offers are compared with the app by the export (`devices.json`).
 */

import { describe, expect, it } from 'vitest';
import {
  deviceGroups, deviceLook, deviceRowControl, deviceRowName, deviceSections, deviceUnavailable, hideEntities, numberStep, stepNumber,
} from '@hapulse/core';
import type { DeviceEntityRef, DeviceModel, HassEntity } from '@hapulse/core';
import { lockBusy } from '../src/components/security/lockLogic';

const entity = (entity_id: string, state: string, attributes: Record<string, unknown> = {}) => ({ entity_id, state, attributes }) as unknown as HassEntity;

const CONTROLS = ['light', 'switch', 'climate', 'cover', 'lock', 'media_player', 'number', 'select', 'fan', 'button'];

function device(id: string, rest: Partial<DeviceModel> = {}): DeviceModel {
  return {
    id, name: id, areaId: null, areaName: null, manufacturer: null, model: null, integration: null, integrations: [], primaryDomain: null,
    entities: [], ...rest,
  } as DeviceModel;
}

function look(states: [string, string, Record<string, unknown>?][], { config = [], integration = 'mqtt' }: { config?: string[]; integration?: string } = {}) {
  const entities = states.map(([entity_id]): DeviceEntityRef => {
    const domain = entity_id.split('.')[0]!;
    return { entity_id, domain, name: entity_id, category: config.includes(entity_id) ? 'config' : CONTROLS.includes(domain) ? 'controls' : 'sensors' };
  });
  const states_ = Object.fromEntries(states.map(([id, s, a]) => [id, entity(id, s, a)]));
  const count = new Map<string, number>();
  for (const e of entities) count.set(e.domain, (count.get(e.domain) ?? 0) + 1);
  const primaryDomain = [...count].sort((a, b) => b[1] - a[1])[0]?.[0] ?? null;
  return deviceLook(device('x', { integration, integrations: [integration], primaryDomain, entities }), (id) => states_[id]);
}

describe('devices page', () => {
  it('takes symbol and colour from the main part', () => {
    // a thermostat with more number fields than thermostats, heating
    expect(look([['number.a', '1'], ['number.b', '1'], ['climate.a', 'heat', { hvac_action: 'heating' }]])).toEqual({ icon: 'thermometer', tone: 'orange' });
    // set to heat, but warm enough: no colour
    expect(look([['climate.a', 'heat', { hvac_action: 'idle' }]]).tone).toBeNull();
    expect(look([['light.a', 'off'], ['light.b', 'on']]).tone).toBe('yellow');
    expect(look([['light.a', 'unavailable']]).tone).toBeNull();
    // the status light of a loudspeaker is a setting, and so is a router's access switch
    expect(look([['light.led', 'on'], ['media_player.a', 'idle']], { config: ['light.led'] })).toEqual({ icon: 'speaker', tone: null });
    expect(look([['switch.net', 'on']], { config: ['switch.net'] })).toEqual({ icon: 'plug', tone: null });
    // an open garage door or lock, not an open blind
    expect(look([['cover.a', 'open', { device_class: 'garage' }]])).toEqual(look([['cover.a', 'opening', { device_class: 'garage' }]]));
    expect(look([['cover.a', 'open', { device_class: 'garage' }]]).tone).toBe('red');
    expect(look([['cover.a', 'open']]).tone).toBeNull();
    expect(look([['lock.a', 'unlocked']]).tone).toBe('red');
    expect(look([['sensor.a', '5']]).icon).toBe('gauge');
    expect(look([['sensor.a', '5']], { integration: 'mobile_app' }).icon).toBe('smartphone');
    expect(look([['select.a', 'x']]).icon).toBe('cpu');
  });

  it('does not answer only when no entity does', () => {
    const entities = ['light.a', 'sensor.b'].map((entity_id): DeviceEntityRef => ({ entity_id, domain: 'x', name: 'x', category: 'controls' }));
    const states = (a: string, b: string) => (id: string) => entity(id, id === 'light.a' ? a : b);
    expect(deviceUnavailable(device('x', { entities }), states('unavailable', '5'))).toBe(false);
    expect(deviceUnavailable(device('x', { entities }), states('unavailable', 'unavailable'))).toBe(true);
    expect(deviceUnavailable(device('x', { entities }), () => undefined)).toBe(true);
  });

  it('lists rooms, the devices without one last, and the groups that have an entity', () => {
    const kitchen = { areaId: 'k', areaName: 'Küche' };
    const sections = deviceSections([device('a', kitchen), device('b', kitchen), device('c', { areaId: 'gone' }), device('d')]);
    expect(sections.map((s) => s.devices.map((d) => d.id))).toEqual([['a', 'b'], ['c', 'd']]);
    expect(sections.map((s) => s.name)).toEqual(['Küche', null]);
    const refs = ([['sensor.a', 'sensors'], ['light.a', 'controls'], ['sensor.b', 'diagnostic']] as const)
      .map(([entity_id, category]): DeviceEntityRef => ({ entity_id, domain: 'x', name: 'x', category }));
    expect(deviceGroups(refs).map((g) => g.category)).toEqual(['controls', 'sensors', 'diagnostic']);
  });

  it("leaves the device's name out of its entities' names", () => {
    const names: [string, string, string][] = [
      ['Luftfilter Kindersicherung', 'Luftfilter', 'Kindersicherung'], ['luftfilter - filter', 'Luftfilter', 'Filter'],
      ['Luftfilter', 'Luftfilter', 'Luftfilter'], ['Lampenschirm', 'Lampe', 'Lampenschirm'], ['Lamp 2', 'Lamp', '2'], ['Akku', '', 'Akku'],
    ];
    for (const [name, of, want] of names) expect(deviceRowName(name, of)).toBe(want);
  });

  it('hides and shows without doubling, in the stored order', () => {
    expect(hideEntities(['b', 'c', 'b'], true, ['a', 'b'])).toEqual(['a', 'b', 'c']);
    expect(hideEntities(['a', 'c'], false, ['a', 'b', 'c'])).toEqual(['b']);
    expect(hideEntities([], true, ['a'])).toEqual(['a']);
  });

  it('steps a number on its grid, within its limits', () => {
    const n = numberStep(entity('number.x', '0.2', { step: 0.1, min: 0, max: 0.35 }))!;
    expect([stepNumber(0.2, 1, n), stepNumber(0.3, 1, n), stepNumber(0.05, -1, n)]).toEqual([0.3, 0.35, 0]);
    expect(stepNumber(-1.5, -1, numberStep(entity('number.x', '-1.5'))!)).toBe(-2.5);
    expect(numberStep(entity('number.x', 'unavailable'))).toBeNull();
  });

  it('locks only what is locked or unlocked', () => {
    expect(deviceRowControl(entity('lock.x', 'locked'))).toEqual({ kind: 'lock', locked: true });
    expect([lockBusy('locked'), lockBusy('unlocking'), lockBusy('unavailable')]).toEqual([false, true, true]);
  });
});
