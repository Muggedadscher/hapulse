import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { EnergyPreferences } from '@hapulse/core';
import { askEnergyStart, resetEnergyStart, setEnergyStart, useEnergyStart } from '../src/ha/energyStart';

const prefs = { energy_sources: [], device_consumption: [] } as unknown as EnergyPreferences;
const state = () => useEnergyStart.getState();

describe('energyStart: does the overview have an energy card', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    resetEnergyStart();
  });
  afterEach(() => vi.useRealTimers());

  it('holds the overview until the answer is there', async () => {
    let answer!: (p: EnergyPreferences | null) => void;
    askEnergyStart(() => new Promise((r) => { answer = r; }));
    expect(state()).toEqual({ pending: true, prefs: undefined });
    answer(prefs);
    await vi.advanceTimersByTimeAsync(0);
    expect(state()).toEqual({ pending: false, prefs });
  });

  it('holds it two seconds at most, a late answer still counts', async () => {
    let answer!: (p: EnergyPreferences | null) => void;
    askEnergyStart(() => new Promise((r) => { answer = r; }));
    await vi.advanceTimersByTimeAsync(2000);
    expect(state()).toEqual({ pending: false, prefs: undefined });
    answer(null);
    await vi.advanceTimersByTimeAsync(0);
    expect(state()).toEqual({ pending: false, prefs: null });
  });

  it('a failure lets the overview go on without knowing', async () => {
    askEnergyStart(() => Promise.reject(new Error('lost')));
    await vi.advanceTimersByTimeAsync(0);
    expect(state()).toEqual({ pending: false, prefs: undefined });
  });

  it('a reconnect does not take the cards away again', () => {
    setEnergyStart(prefs);
    askEnergyStart(() => new Promise(() => {}));
    expect(state()).toEqual({ pending: false, prefs });
  });

  it('an answer from before signing out is dropped', async () => {
    let answer!: (p: EnergyPreferences | null) => void;
    askEnergyStart(() => new Promise((r) => { answer = r; }));
    resetEnergyStart();
    answer(prefs);
    await vi.advanceTimersByTimeAsync(2000);
    expect(state()).toEqual({ pending: false, prefs: undefined });
  });
});
