import { describe, expect, it } from 'vitest';
import { DEMO_ENTITIES } from '@hapulse/core';
import type { HassEntity, HassEntityMap, Room } from '@hapulse/core';
import { roomDisplayIcon } from '../src/lib/roomIcon';

// [fork] hidden entities are left out of the room, not out of a copy of the whole entity map

const sensor = (id: string, dc: string, state = 'on') => ({ ...Object.values(DEMO_ENTITIES)[0]!, entity_id: id, state, attributes: { device_class: dc } }) as HassEntity;
const entities: HassEntityMap = {
  'binary_sensor.door': sensor('binary_sensor.door', 'door'),
  'binary_sensor.window': sensor('binary_sensor.window', 'window'),
  'binary_sensor.elsewhere': sensor('binary_sensor.elsewhere', 'smoke'),
};
const room = { id: 'r', name: 'Bad', icon: null, entityIds: ['binary_sensor.door', 'binary_sensor.window'], domains: {} } as unknown as Room;

describe('roomDisplayIcon', () => {
  it('shows what is open, without the hidden entities', () => {
    expect(roomDisplayIcon(room, entities)).toEqual({ iconName: 'door-open', isStatus: true });
    const window = roomDisplayIcon(room, entities, ['binary_sensor.door']);
    expect(window.isStatus).toBe(true);
    expect(window.iconName).not.toBe('door-open');
    expect(roomDisplayIcon(room, entities, ['binary_sensor.door', 'binary_sensor.window']).isStatus).toBe(false);
  });

  it('leaves the room untouched', () => {
    roomDisplayIcon(room, entities, ['binary_sensor.door']);
    expect(room.entityIds).toHaveLength(2);
  });
});
