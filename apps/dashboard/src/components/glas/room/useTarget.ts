/**
 * [fork] A target value with − and + (thermostat, humidifier): a tap shows the new value at once and the next tap builds
 * on it, until Home Assistant reports it or HOLD_MS have passed (a Zigbee thermostat takes seconds); a refused call drops
 * it. For any domain (the native app's `SetpointStepper`); one component per device, so a pending value stays its own.
 */

import { useEffect, useRef, useState } from 'react';

const HOLD_MS = 4000;

export interface Target {
  shown: number | null;
  /** The value a step would lead to; the same as `shown` at the end of the range. */
  peek: (dir: 1 | -1) => number | null;
  step: (dir: 1 | -1) => void;
  /** Sends a value picked otherwise (dragged on a ring). */
  set: (value: number) => void;
}

export function useTarget(reported: number | null, next: (from: number, dir: 1 | -1) => number, send: (value: number) => Promise<unknown>): Target {
  const [pending, setPending] = useState<number | null>(null);
  // read when a tap lands: two taps before a re-render are two steps
  const pendingRef = useRef<number | null>(null);
  const hold = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const put = (value: number | null) => {
    pendingRef.current = value;
    setPending(value);
  };
  useEffect(() => () => clearTimeout(hold.current), []);
  useEffect(() => {
    if (reported !== null && reported === pendingRef.current) put(null);
  }, [reported]);

  const shown = reported === null ? null : (pending ?? reported);
  const peek = (dir: 1 | -1) => (shown === null ? null : next(shown, dir));
  const set = (value: number) => {
    if (reported === null || value === (pendingRef.current ?? reported)) return;
    put(value);
    clearTimeout(hold.current);
    hold.current = setTimeout(() => put(null), HOLD_MS);
    // the value goes back unless a newer one is on its way
    send(value).catch(() => {
      if (pendingRef.current === value) put(null);
    });
  };
  const step = (dir: 1 | -1) => {
    const from = pendingRef.current ?? reported;
    if (from !== null) set(next(from, dir));
  };
  return { shown, peek, step, set };
}
