import { afterEach, describe, expect, it, vi } from 'vitest';
import { DEMO_ENERGY_PREFS } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { loadAhead, reloadIfMissed } from '../src/app/chunkReload';
import { blankEnergy } from '../src/ha/useEnergy';
import { measures } from '../src/lib/measures';

// [fork] What stands on a page before its data is there.

const entity = (state: string, unit?: string) =>
  ({ entity_id: 'sensor.a', state, attributes: unit ? { unit_of_measurement: unit } : {} }) as unknown as HassEntity;

afterEach(() => vi.unstubAllGlobals());

describe('places of what is still loading', () => {
  it('the energy page has the cards of the home, each figure with a length', () => {
    const d = blankEnergy(DEMO_ENERGY_PREFS);
    expect([d.hasGrid, d.hasSolar, d.hasBattery]).toEqual([true, true, true]);
    expect(d.devices.length).toBe(DEMO_ENERGY_PREFS.device_consumption.length);
    expect([d.homeConsumption, ...d.devices.map((x) => x.consumed)].every((v) => v === 8.8)).toBe(true);
  });

  it('a history gets the place of a chart or of a band of states', () => {
    expect([entity('21.5', '°C'), entity('3'), entity('unavailable', 'W')].map(measures)).toEqual([true, true, true]);
    expect([entity('on'), entity(''), entity('unknown')].map(measures)).toEqual([false, false, false]);
  });
});

describe('pages loaded ahead', () => {
  it('a failure reloads on the next page change, not at once and only online', async () => {
    const reload = vi.fn();
    vi.stubGlobal('navigator', { onLine: true });
    expect(await loadAhead(() => Promise.resolve())).toBe(true);
    reloadIfMissed(reload);
    expect(reload).not.toHaveBeenCalled();
    expect(await loadAhead(() => Promise.reject(new Error('Unable to preload CSS')))).toBe(false);
    vi.stubGlobal('navigator', { onLine: false });
    reloadIfMissed(reload);
    expect(reload).not.toHaveBeenCalled();
    vi.stubGlobal('navigator', { onLine: true });
    reloadIfMissed(reload);
    reloadIfMissed(reload);
    expect(reload).toHaveBeenCalledTimes(1);
  });
});
