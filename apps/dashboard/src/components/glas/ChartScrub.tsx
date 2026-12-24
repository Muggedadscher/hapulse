/**
 * [fork] A finger or the mouse over a chart shows the value under it (as in the app, `HAPulseUI/Scrub.swift`): a mouse by
 * hovering, a finger by drawing sideways; vertical moves still scroll the page (`touch-action: pan-y` on `.g-scrub`,
 * styles/glas/controls.css). The chart decides what lies at `x` and places the bubble, a mark or a dimmed bar itself.
 */

import { useLayoutEffect, useRef, useState } from 'react';
import type { PointerEvent, PointerEventHandler } from 'react';

/** From here on a finger's move counts as drawing over the chart (px). */
const DRAW = 6;

type Handler = PointerEventHandler<HTMLElement>;

export interface ChartScrub {
  /** Distance from the chart's left edge in px, null while nothing points at it. */
  x: number | null;
  /** For the element the finger moves over; it needs the class `g-scrub`. */
  handlers: Record<'onPointerDown' | 'onPointerMove' | 'onPointerUp' | 'onPointerCancel' | 'onPointerLeave', Handler>;
}

export function useChartScrub(): ChartScrub {
  const [x, setX] = useState<number | null>(null);
  const from = useRef<number | null>(null);
  const at = (e: PointerEvent<HTMLElement>) => {
    const r = e.currentTarget.getBoundingClientRect();
    return Math.max(0, Math.min(r.width, e.clientX - r.left));
  };
  const end = () => {
    from.current = null;
    setX(null);
  };
  return {
    x,
    handlers: {
      onPointerDown: (e) => {
        if (e.pointerType !== 'mouse') from.current = e.clientX;
      },
      onPointerMove: (e) => {
        if (e.pointerType !== 'mouse') {
          if (from.current === null) return;
          if (x === null && Math.abs(e.clientX - from.current) < DRAW) return;
        }
        setX(at(e));
      },
      onPointerUp: (e) => {
        if (e.pointerType !== 'mouse') end();
      },
      onPointerCancel: end,
      onPointerLeave: end,
    },
  };
}

/** When and how much, above `x` and inside `width` (the look of the overview's energy card). */
export function ScrubBubble({ x, width, when, value }: { x: number; width: number; when: string; value: string }) {
  const ref = useRef<HTMLSpanElement>(null);
  useLayoutEffect(() => {
    const el = ref.current;
    if (el) el.style.left = `${Math.max(0, Math.min(width - el.offsetWidth, x - el.offsetWidth / 2))}px`;
  }, [x, width, when, value]);
  return (
    <span ref={ref} className="g-scrub__bubble" aria-hidden="true">
      <span className="g-scrub__when">{when}</span>
      <span className="g-scrub__value">{value}</span>
    </span>
  );
}
