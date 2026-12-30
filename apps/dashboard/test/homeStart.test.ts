/** [fork] The start of the overview: what it keeps on this device, and which starts show it. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { startsAtHome } from '../src/app/startsAtHome';
import { forgetOverview, keepOverview, lastOverview } from '../src/lib/lastOverview';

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
    forgetOverview();
    expect(lastOverview()).toEqual({});
  });

  it('takes only what fits from the storage', () => {
    for (const stored of ['null', '[]', '{"name":3,"cameras":0}', '{"name":"","cameras":"2"}', 'broken']) {
      localStorage.setItem('hapulse:start', stored);
      expect(lastOverview().name).toBeUndefined();
      expect(lastOverview().cameras).toBeUndefined();
    }
  });
});

describe('startsAtHome', () => {
  const at = (pathname: string, search = '', basename?: string) => startsAtHome(basename, { pathname, search });

  it('is the overview only, also below a base path', () => {
    expect(at('/')).toBe(true);
    expect(at('/', '?kiosk=1')).toBe(true);
    expect(at('/security')).toBe(false);
    expect(at('/app', '', '/app/')).toBe(true);
    expect(at('/app/', '', '/app')).toBe(true);
    expect(at('/app/pool', '', '/app')).toBe(false);
    expect(at('/', '', '/app')).toBe(false);
  });

  it('is not the way back from the sign-in', () => {
    expect(at('/onboarding', '?auth_callback=1')).toBe(false);
    expect(at('/', '?auth_callback=1&code=x')).toBe(false);
  });
});
