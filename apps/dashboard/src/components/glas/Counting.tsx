/**
 * [fork] A number that counts to its new value when it changes (energy page: another period), as in the native app. It
 * starts with the value itself; with reduced motion the new one stands there at once.
 */

import { useEffect, useRef, useState } from 'react';
import { reducedMotion } from './sheet/sheetMotion';

const COUNT_MS = 450;

/** Where the count stands after `ms`: quick first, then calmer. */
export function countAt(from: number, to: number, ms: number, over = COUNT_MS): number {
  if (ms >= over) return to;
  return from + (to - from) * (1 - (1 - Math.max(0, ms) / over) ** 3);
}

export function Counting({ value, format }: { value: number; format: (value: number) => string }) {
  const [shown, setShown] = useState(value);
  const at = useRef(value);
  useEffect(() => {
    const from = at.current;
    const show = (v: number) => {
      at.current = v;
      setShown(v);
    };
    if (from === value) return undefined;
    if (!Number.isFinite(from) || !Number.isFinite(value) || reducedMotion()) {
      show(value);
      return undefined;
    }
    let start = 0;
    let frame = requestAnimationFrame(function step(now) {
      start ||= now;
      show(countAt(from, value, now - start));
      if (at.current !== value) frame = requestAnimationFrame(step);
    });
    return () => cancelAnimationFrame(frame);
  }, [value]);
  return <>{format(shown)}</>;
}
