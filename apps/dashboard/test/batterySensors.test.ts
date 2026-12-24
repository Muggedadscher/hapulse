// [fork] The system page names the batteries that report nothing instead of leaving them out.
import { describe, expect, it } from 'vitest';
import { batterySensors } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { batteryName } from '../src/components/system/batteryName';
import { entityName } from '../src/lib/entityName';

const sensor = (id: string, state: string, attributes: Record<string, unknown> = { device_class: 'battery' }): HassEntity =>
  ({ entity_id: id, state, attributes }) as unknown as HassEntity;
const ids = (list: HassEntity[]) => list.map((e) => e.entity_id);

describe('batterySensors', () => {
  const home = [
    sensor('sensor.full', '100'),
    sensor('sensor.balcony', 'unavailable'),
    sensor('sensor.low', '7.5'),
    sensor('sensor.phone', 'unknown'),
    sensor('sensor.empty', '0'),
    sensor('sensor.temperature', 'unavailable', { device_class: 'temperature' }),
    sensor('binary_sensor.battery', 'unavailable'),
  ];

  it('parts the sensors with a charge, lowest first, from those without', () => {
    const { known, silent } = batterySensors(home);
    expect(ids(known)).toEqual(['sensor.empty', 'sensor.low', 'sensor.full']);
    expect(ids(silent)).toEqual(['sensor.balcony', 'sensor.phone']);
  });

  it('leaves hidden sensors out of both', () => {
    const { known, silent } = batterySensors(home, ['sensor.low', 'sensor.phone']);
    expect(ids(known)).toEqual(['sensor.empty', 'sensor.full']);
    expect(ids(silent)).toEqual(['sensor.balcony']);
  });
});

describe('batteryName', () => {
  const nameOf = (overrides: Record<string, { name?: string }>) => (e: Parameters<typeof entityName>[1], fallback?: string) => entityName(overrides, e, fallback);

  it('drops the word "Battery" and keeps the spelling', () => {
    expect(batteryName(sensor('sensor.a', '1', { friendly_name: 'iPad von Jannick Battery' }), nameOf({}))).toBe('iPad von Jannick');
    expect(batteryName(sensor('sensor.a', '1', { friendly_name: 'Battery' }), nameOf({}))).toBe('a');
    expect(batteryName(sensor('sensor.front_door', '1', {}), nameOf({}))).toBe('front door');
  });

  it('an own name from the settings comes first', () => {
    expect(batteryName(sensor('sensor.a', '1', { friendly_name: 'x' }), nameOf({ 'sensor.a': { name: 'Balkontür' } }))).toBe('Balkontür');
  });
});
