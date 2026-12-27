import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { CHECK_MS, entryOf, IDLE_MS,  LEFT_OPEN_MS, mayReload, watchVersion } from '../src/app/freshVersion';

const page = (entry: string) =>
  `<!doctype html><head><script>1</script><script type="module" crossorigin src="/assets/${entry}"></script></head>`;

describe('entryOf', () => {
  it('names the entry script of a built page', () => {
    expect(entryOf(page('index-Ab_1.js'))).toBe('/assets/index-Ab_1.js');
  });
  it('finds none in another page', () => {
    expect(entryOf('<html><script src="/x.js"></script></html>')).toBeNull();
  });
});

describe('mayReload', () => {
  it('waits for five quiet minutes, an hour while something is left open, never into something running', () => {
    expect(mayReload({ idleMs: IDLE_MS - 1, open: false, running: false })).toBe(false);
    expect(mayReload({ idleMs: IDLE_MS, open: false, running: false })).toBe(true);
    expect(mayReload({ idleMs: LEFT_OPEN_MS - 1, open: true, running: false })).toBe(false);
    expect(mayReload({ idleMs: LEFT_OPEN_MS, open: true, running: false })).toBe(true);
    expect(mayReload({ idleMs: LEFT_OPEN_MS * 9, open: false, running: true })).toBe(false);
  });
});

describe('watchVersion', () => {
  const MIN = 60_000;
  const reload = vi.fn();
  const load = vi.fn<() => Promise<string | null>>();
  let served = '';
  let open = false;
  let watch: ReturnType<typeof watchVersion>;

  beforeEach(() => {
    vi.useFakeTimers();
    reload.mockReset();
    served = 'index-old.js';
    open = false;
    load.mockReset().mockImplementation(async () => page(served));
    const kept = new Map<string, string>();
    watch = watchVersion({
      own: '/assets/index-old.js',
      load,
      open: () => open,
      running: () => false,
      kept: { getItem: (k) => kept.get(k) ?? null, setItem: (k, v) => void kept.set(k, v) },
      reload,
    });
  });
  afterEach(() => {
    watch.stop();
    vi.useRealTimers();
  });

  it('leaves the page alone while the version is the same', async () => {
    await vi.advanceTimersByTimeAsync(5 * LEFT_OPEN_MS);
    expect(load).toHaveBeenCalled();
    expect(reload).not.toHaveBeenCalled();
  });

  it('reloads once for a new version, and not again if the old page comes back', async () => {
    served = 'index-new.js';
    await vi.advanceTimersByTimeAsync(CHECK_MS + MIN);
    expect(reload).toHaveBeenCalledTimes(1);
    await vi.advanceTimersByTimeAsync(LEFT_OPEN_MS);
    expect(reload).toHaveBeenCalledTimes(1);
  });

  it('waits until nobody has touched the page for a while', async () => {
    served = 'index-new.js';
    for (let i = 0; i < 20; i++) {
      await vi.advanceTimersByTimeAsync(MIN);
      watch.used();
    }
    expect(reload).not.toHaveBeenCalled();
    await vi.advanceTimersByTimeAsync(IDLE_MS + MIN);
    expect(reload).toHaveBeenCalledTimes(1);
  });

  it('lets an open window stand for an hour at most', async () => {
    served = 'index-new.js';
    open = true;
    await vi.advanceTimersByTimeAsync(LEFT_OPEN_MS - MIN);
    expect(reload).not.toHaveBeenCalled();
    await vi.advanceTimersByTimeAsync(2 * MIN);
    expect(reload).toHaveBeenCalledTimes(1);
  });

  it('goes on after a failed request', async () => {
    load.mockRejectedValueOnce(new TypeError('offline'));
    served = 'index-new.js';
    await vi.advanceTimersByTimeAsync(2 * CHECK_MS + MIN);
    expect(reload).toHaveBeenCalledTimes(1);
  });
});
