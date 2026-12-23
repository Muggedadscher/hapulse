import { describe, expect, it } from 'vitest';
import { entityName } from '../src/lib/entityName';

const door = { entity_id: 'binary_sensor.balkontuer', attributes: { friendly_name: 'Tür Sensor Balkontür' } };
const bare = { entity_id: 'light.desk_lamp', attributes: {} };

describe('entityName', () => {
  it('takes the own name from the settings first', () => {
    expect(entityName({ 'binary_sensor.balkontuer': { name: 'Balkon' } }, door)).toBe('Balkon');
  });
  it('falls back to the name in Home Assistant without an own name', () => {
    expect(entityName({}, door)).toBe('Tür Sensor Balkontür');
    expect(entityName({ 'binary_sensor.balkontuer': {} }, door)).toBe('Tür Sensor Balkontür');
    expect(entityName({ 'binary_sensor.balkontuer': { name: '' } }, door)).toBe('Tür Sensor Balkontür');
  });
  it('then to the given fallback, else the entity id', () => {
    expect(entityName({}, bare, 'desk_lamp')).toBe('desk_lamp');
    expect(entityName({}, bare)).toBe('light.desk_lamp');
  });
});
