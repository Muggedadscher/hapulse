// [fork] The pure parts of the movements: counting numbers (components/glas/Counting.tsx), the chat's glide to its end
// (assistant/useFollowEnd.ts) and what keeps the charts of styles/glas/state.css from staying hidden. Rows and states
// that move are checked in the browser (scripts/glas-checks-polish.cjs, block polishStates).
import { afterEach, describe, expect, it, vi } from 'vitest';
import { countAt } from '../src/components/glas/Counting';
import { seen } from '../src/components/glas/seen';
import { glideStep } from '../src/assistant/useFollowEnd';

afterEach(() => vi.unstubAllGlobals());

describe('numbers on their way', () => {
  it('counts from the old to exactly the new value', () => {
    expect(countAt(2, 10, 0)).toBe(2);
    expect(countAt(2, 10, 100)).toBeGreaterThan(2);
    expect(countAt(10, 2, 100)).toBeLessThan(10);
    expect(countAt(2, 10, 450)).toBe(10);
    expect(countAt(2, 10, 9999)).toBe(10);
  });

  it('glides to the end of the chat and arrives', () => {
    for (const [from, to] of [[0, 900], [900, 0], [5, 5.4]] as const) {
      let at: number = from, frames = 0;
      while (at !== to && frames < 200) {
        const next = glideStep(at, to, 16);
        expect(Math.abs(to - next)).toBeLessThan(Math.abs(to - at));
        at = next;
        frames++;
      }
      expect(at).toBe(to);
      expect(frames).toBeLessThan(60);
    }
  });
});

describe('charts that wait until they are seen', () => {
  const box = () => {
    const attrs = new Set<string>();
    return { attrs, el: { setAttribute: (name: string) => attrs.add(name) } as unknown as Element };
  };

  it('show at once where the browser cannot tell what is in view', () => {
    vi.stubGlobal('IntersectionObserver', undefined);
    const { attrs, el } = box();
    seen(el);
    expect(attrs.has('data-g-seen')).toBe(true);
  });

  it('wait for a third of them or a good piece of something high', () => {
    let tell: (entries: unknown[]) => void = () => {};
    const stop = vi.fn();
    vi.stubGlobal('IntersectionObserver', class { constructor(cb: typeof tell) { tell = cb; } observe() {} disconnect = stop; });
    const { attrs, el } = box();
    seen(el);
    tell([{ isIntersecting: false, intersectionRatio: 0, intersectionRect: { height: 0 } }]);
    tell([{ isIntersecting: true, intersectionRatio: 0.1, intersectionRect: { height: 60 } }]);
    expect(attrs.size).toBe(0);
    tell([{ isIntersecting: true, intersectionRatio: 0.1, intersectionRect: { height: 240 } }]);
    expect(attrs.has('data-g-seen')).toBe(true);
    expect(stop).toHaveBeenCalledOnce();
  });
});
