/**
 * [fork] A value just sent stands in for Home Assistant's until it has reported the new one (a Zigbee device takes seconds),
 * so quick taps on − and + count on. A refusal or `HOLD_MS` later Home Assistant's value counts again. The app does the
 * same (`PendingSetpoint`).
 */

import { useEffect, useRef, useState } from 'react';

const HOLD_MS = 4000;

export function usePendingValue(reported: number) {
  // the ref for a second tap before the re-render
  const pending = useRef<number | null>(null);
  const [, setTick] = useState(0);
  const timer = useRef<number | undefined>(undefined);
  useEffect(() => () => window.clearTimeout(timer.current), []);

  const set = (value: number | null) => {
    pending.current = value;
    setTick((n) => n + 1);
  };
  return {
    shown: pending.current ?? reported,
    /** `next`: the value one step on; `call` sends it */
    step(next: (from: number) => number, call: (value: number) => Promise<unknown>) {
      const from = pending.current ?? reported;
      const value = next(from);
      if (value === from) return;
      set(value);
      window.clearTimeout(timer.current);
      timer.current = window.setTimeout(() => set(null), HOLD_MS);
      // a refusal shows its notice; a newer value may be on its way
      call(value).catch(() => pending.current === value && set(null));
    },
  };
}
