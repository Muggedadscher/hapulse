import { afterEach, describe, expect, it, vi } from 'vitest';
import { wakeKiosk } from '../src/doorbell/wakeKiosk';

// [fork] a ring ends Fully Kiosk's screensaver; other browsers have no `window.fully`

const setFully = (fully: unknown) => vi.stubGlobal('window', { fully });

describe('wakeKiosk', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('does nothing outside Fully', () => {
    setFully(undefined);
    expect(() => wakeKiosk()).not.toThrow();
  });

  it('turns the screen on and ends the screensaver, called as methods', () => {
    const calls: string[] = [];
    const fully = {
      turnScreenOn() {
        if (this !== fully) throw new Error('detached');
        calls.push('on');
      },
      stopScreensaver() {
        if (this !== fully) throw new Error('detached');
        calls.push('stop');
      },
    };
    setFully(fully);
    wakeKiosk();
    expect(calls).toEqual(['on', 'stop']);
  });

  it('still ends the screensaver when turning the screen on fails', () => {
    const stopScreensaver = vi.fn();
    setFully({
      turnScreenOn() {
        throw new Error('not available');
      },
      stopScreensaver,
    });
    wakeKiosk();
    expect(stopScreensaver).toHaveBeenCalledOnce();
  });
});
