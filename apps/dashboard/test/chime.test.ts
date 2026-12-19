import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

// [fork] the chime starts the audio context at the first ring where the browser allows it, and never sounds late

let oscillators = 0;
let initial = 'suspended';
let allow: () => void = () => {};

class FakeContext {
  state = initial;
  currentTime = 0;
  destination = {};
  resume() {
    return new Promise<void>((r) => {
      allow = () => {
        this.state = 'running';
        r();
      };
    });
  }
  createOscillator() {
    oscillators += 1;
    return { type: '', frequency: { value: 0 }, connect: (x: unknown) => x, start: () => {}, stop: () => {} };
  }
  createGain() {
    const gain = { value: 0, setValueAtTime: () => {}, exponentialRampToValueAtTime: () => {} };
    return { gain, connect: (x: unknown) => x };
  }
}

describe('playChime', () => {
  beforeEach(() => {
    vi.resetModules();
    vi.useFakeTimers();
    oscillators = 0;
    initial = 'suspended';
    vi.stubGlobal('window', { AudioContext: FakeContext });
  });
  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it('sounds at the first ring when the browser allows it without a tap', async () => {
    const { playChime, chimeUnlocked } = await import('../src/doorbell/chime');
    playChime();
    expect(oscillators).toBe(0);
    allow();
    await vi.advanceTimersByTimeAsync(0);
    expect(oscillators).toBe(4);
    expect(chimeUnlocked()).toBe(true);
    playChime();
    expect(oscillators).toBe(8);
  });

  it('counts as unlocked when the context runs from the start', async () => {
    initial = 'running';
    const { playChime, chimeUnlocked } = await import('../src/doorbell/chime');
    playChime();
    expect(oscillators).toBe(4);
    expect(chimeUnlocked()).toBe(true);
  });

  it('stays silent when the first tap comes long after the ring', async () => {
    const { playChime, chimeUnlocked } = await import('../src/doorbell/chime');
    playChime();
    await vi.advanceTimersByTimeAsync(10_000);
    allow();
    await vi.advanceTimersByTimeAsync(0);
    expect(oscillators).toBe(0);
    expect(chimeUnlocked()).toBe(true);
  });
});
