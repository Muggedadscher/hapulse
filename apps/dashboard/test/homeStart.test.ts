/** [fork] The start of the overview: what it keeps on this device, and which starts show it. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { EnergyPreferences } from '@hapulse/core';
import { startsInFrame } from '../src/app/startsInFrame';
import { forgetOverview, keepOverview, lastOverview } from '../src/lib/lastOverview';
import { blankEnergyWindow } from '../src/ha/useEnergyWindow';
import { useConnectionStore } from '../src/stores/connectionStore';

beforeEach(() => {
  const kept = new Map<string, string>();
  vi.stubGlobal('localStorage', {
    getItem: (key: string) => kept.get(key) ?? null,
    setItem: (key: string, value: string) => void kept.set(key, value),
    removeItem: (key: string) => void kept.delete(key),
  });
});
afterEach(() => vi.unstubAllGlobals());

describe('lastOverview', () => {
  it('keeps the name and the number of cameras until the sign-out', () => {
    expect(lastOverview()).toEqual({});
    keepOverview({ name: 'Alice' });
    keepOverview({ cameras: 2 });
    expect(lastOverview()).toEqual({ name: 'Alice', cameras: 2 });
    keepOverview({ name: undefined });
    expect(lastOverview()).toEqual({ name: undefined, cameras: 2 });
    // nothing to compare with is something else than not known
    keepOverview({ change: null });
    expect(lastOverview()).toEqual({ name: undefined, cameras: 2, change: null });
    keepOverview({ change: -18 });
    expect(lastOverview().change).toBe(-18);
    keepOverview({ doorCamera: true });
    expect(lastOverview().doorCamera).toBe(true);
    forgetOverview();
    expect(lastOverview()).toEqual({});
  });

  it('takes only what fits from the storage', () => {
    for (const stored of ['null', '[]', '{"name":3,"cameras":0,"change":"5"}', '{"name":"","cameras":"2"}', 'broken']) {
      localStorage.setItem('hapulse:start', stored);
      expect(lastOverview().name).toBeUndefined();
      expect(lastOverview().cameras).toBeUndefined();
      expect(lastOverview().change).toBeUndefined();
    }
  });
});

describe('the energy card before its values', () => {
  const prefs = { energy_sources: [], device_consumption: [] } as unknown as EnergyPreferences;
  const change = () => blankEnergyWindow('day', prefs).change;
  afterEach(() => useConnectionStore.setState({ demo: false }));

  it('has a place for the comparison where there was one the last time', () => {
    expect(change()).toBe(-18);
    keepOverview({ change: null });
    expect(change()).toBeNull();
    keepOverview({ change: 250 });
    expect(change()).toBe(250);
    useConnectionStore.setState({ demo: true });
    expect(change()).toBe(-18);
  });
});

describe('startsInFrame', () => {
  const at = (pathname: string, search = '', basename?: string) => startsInFrame(basename, { pathname, search });

  it('is every page, also below a base path', () => {
    expect(at('/')).toBe(true);
    expect(at('/', '?kiosk=1')).toBe(true);
    expect(at('/security')).toBe(true);
    expect(at('/app', '', '/app/')).toBe(true);
    expect(at('/app/', '', '/app')).toBe(true);
    expect(at('/app/pool', '', '/app')).toBe(true);
    expect(at('/app/onboarding', '', '/app')).toBe(false);
    expect(at('/', '', '/app')).toBe(false);
  });

  it('is not the way back from the sign-in', () => {
    expect(at('/onboarding', '?auth_callback=1')).toBe(false);
    expect(at('/', '?auth_callback=1&code=x')).toBe(false);
  });
});
