/** [fork] The devices in the settings: what stands where, by which name, what the search finds, what the window writes. */

import { describe, expect, it } from 'vitest';
import type { HassEntity, HassEntityMap, Room } from '@hapulse/core';
import { DeviceList, deviceEditPatch, deviceScopeOf, deviceScopeSub, withId } from '../src/components/settings/deviceList';
import type { DeviceListSettings } from '../src/components/settings/deviceList';

const e = (id: string, name?: string) => ({ entity_id: id, state: 'on', attributes: name ? { friendly_name: name } : {} }) as unknown as HassEntity;
const entities: HassEntityMap = Object.fromEntries(
  [e('light.b', 'Übersee'), e('light.a', 'Decke'), e('switch.p', 'Shelly Plug S 3'), e('sensor.w'), e('scene.x', 'Abend')].map((x) => [x.entity_id, x]),
);
const settings = {
  entityOverrides: { 'switch.p': { name: 'Stehlampe' }, 'light.a': { name: 'Decke' }, 'light.b': { icon: 'x' } },
  hiddenEntities: ['light.b', 'light.gone'],
  favorites: ['switch.p', 'light.gone'],
} as unknown as DeviceListSettings;
const rooms = [{ id: 'k', name: 'Küche', entityIds: ['switch.p', 'light.b', 'light.a', 'light.stateless'] }] as unknown as Room[];
const list = new DeviceList(rooms, entities, settings, 'de');
const ids = (items: { id: string }[]) => items.map((i) => i.id);

// the cases of the app's DeviceListTests.swift
describe('the devices in the settings', () => {
  it('lists a room by name, without what has no state', () => {
    const items = list.items('room.k');
    expect(items.map((i) => i.name)).toEqual(['Decke', 'Stehlampe', 'Übersee']);
    // the same name is no other one; an override without a name is none
    expect(items.map((i) => i.original)).toEqual([null, 'Shelly Plug S 3', null]);
    expect(items.map((i) => i.hidden)).toEqual([false, false, true]);
    expect(items.map((i) => i.favorite)).toEqual([false, true, false]);
    expect(list.items('room.gone')).toEqual([]);
  });

  it('lists what has no room, what is hidden and the favourites', () => {
    expect(ids(list.items('none'))).toEqual(['scene.x', 'sensor.w']);
    expect(ids(list.items('hidden'))).toEqual(['light.b']);
    expect(ids(list.items('favorites'))).toEqual(['switch.p']);
    expect([list.count('hidden'), list.count('none')]).toEqual([1, 2]);
  });

  it('searches both names and the id', () => {
    expect(ids(list.search('steh'))).toEqual(['switch.p']);
    expect(ids(list.search('SHELLY'))).toEqual(['switch.p']);
    expect(ids(list.search('ubersee'))).toEqual(['light.b']);
    expect(ids(list.search('sensor.'))).toEqual(['sensor.w']);
    expect(list.search('  ')).toEqual([]);
    expect(list.search('gibtsnicht')).toEqual([]);
    expect([list.room('light.a')?.id, list.room('scene.x')]).toEqual(['k', undefined]);
  });

  it('has an address for every page', () => {
    for (const scope of ['hidden', 'favorites', 'none', 'room.k'] as const) expect(deviceScopeOf(deviceScopeSub(scope), rooms)).toBe(scope);
    expect(['', 'room.gone', 'room.%', 'other'].map((s) => deviceScopeOf(s, rooms))).toEqual([null, null, null, null]);
  });
});

describe('the window "Gerät anpassen"', () => {
  const plug = list.item('switch.p')!;
  const same = { name: plug.name, favorite: plug.favorite, hidden: plug.hidden };

  it('writes nothing when nothing changed', () => {
    expect(deviceEditPatch(settings, plug, { ...same, name: ' Stehlampe ' })).toEqual({});
  });

  it('takes the own name away when the field is empty or says what Home Assistant says', () => {
    for (const name of ['', '  ', 'Shelly Plug S 3']) {
      expect(deviceEditPatch(settings, plug, { ...same, name })).toEqual({ entityOverrides: { 'light.a': { name: 'Decke' }, 'light.b': { icon: 'x' } } });
    }
  });

  it('keeps what else is stored with the device', () => {
    const over = list.item('light.b')!;
    const named = deviceEditPatch(settings, over, { name: 'Neu', favorite: true, hidden: false });
    expect(named.entityOverrides?.['light.b']).toEqual({ icon: 'x', name: 'Neu' });
    expect(named.favorites).toEqual(['switch.p', 'light.gone', 'light.b']);
    expect(named.hiddenEntities).toEqual(['light.gone']);
  });

  it('adds an id once and leaves the order alone', () => {
    expect(withId(['a', 'b'], 'a', true)).toEqual(['a', 'b']);
    expect(withId(['a', 'b'], 'a', false)).toEqual(['b']);
  });
});
