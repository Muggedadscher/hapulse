import { describe, expect, it, vi } from 'vitest';

const calls: unknown[][] = [];
vi.mock('../src/ha/service', () => ({
  callService: vi.fn(async (...args: unknown[]) => {
    calls.push(args);
    if (args[0] === 'input_number' && (args[2] as { value: number }).value === 999) throw new Error('rejected');
  }),
}));
const { startManualRun } = await import('../src/ha/pool');
const { isPumpReachable, poolModeLabel } = await import('../src/components/pool/poolConfig');

describe('startManualRun', () => {
  it('writes the duration BEFORE switching the mode to Manuell', async () => {
    calls.length = 0;
    await startManualRun('input_number.d', 'input_select.m', 'Manuell', false, 'script.restart', 90);
    expect(calls.map((c) => `${c[0]}.${c[1]}`)).toEqual(['input_number.set_value', 'input_select.select_option']);
  });
  it('already in Manuell: restarts the timer script instead of re-selecting the option (a no-op in HA)', async () => {
    calls.length = 0;
    await startManualRun('input_number.d', 'input_select.m', 'Manuell', true, 'script.restart', 45);
    expect(calls.map((c) => `${c[0]}.${c[1]}`)).toEqual(['input_number.set_value', 'script.turn_on']);
    expect(calls[1]![3]).toEqual({ entity_id: 'script.restart' });
  });
  it('a failed duration write stops before the mode switch and rejects', async () => {
    calls.length = 0;
    await expect(startManualRun('input_number.d', 'input_select.m', 'Manuell', false, 'script.restart', 999)).rejects.toThrow();
    expect(calls).toHaveLength(1);
  });
});

describe('isPumpReachable', () => {
  it('only a pump that says on or off answers', () => {
    expect(['on', 'off'].map((state) => isPumpReachable({ state }))).toEqual([true, true]);
    expect(['unavailable', 'unknown', ''].map((state) => isPumpReachable({ state }))).toEqual([false, false, false]);
    expect(isPumpReachable(undefined)).toBe(false);
  });
});

describe('poolModeLabel', () => {
  it('names the three modes in the UI language and keeps any other option as it is', () => {
    const t = ((key: string) => key) as Parameters<typeof poolModeLabel>[1];
    expect(['Ausgeschalten', 'Automatik', 'Manuell', 'Urlaub'].map((o) => poolModeLabel(o, t)))
      .toEqual(['pool.pump.idle', 'pool.mode.auto', 'pool.mode.manual', 'Urlaub']);
  });
});
