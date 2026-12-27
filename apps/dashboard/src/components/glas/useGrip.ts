/**
 * [fork] A handle that goes with the finger (the knob of the climate ring, the grip of the blind): pointer capture, five
 * pixels before anything moves (a touch, or a finger that trembles, sets no thermostat), the handle keeps its distance to
 * the finger, one commit when it lifts. When the browser takes the finger away, nothing is sent.
 */

import { useRef, useState } from 'react';
import type { PointerEvent, RefObject } from 'react';

interface Point {
  x: number;
  y: number;
}

interface GripOptions {
  /** What the points are measured in, from its top left corner. */
  area: RefObject<HTMLElement | null>;
  enabled: boolean;
  /** Where the handle stands for the value shown now. */
  place: (box: DOMRect) => Point;
  /** The value for the handle at this point. */
  read: (at: Point, box: DOMRect, from: number) => number;
  value: number | null;
  onChange: (value: number) => void;
  onCommit: (value: number) => void;
  onCancel: () => void;
}

const START_PX = 5;

export function useGrip({ area, enabled, place, read, value, onChange, onCommit, onCancel }: GripOptions) {
  const [touching, setTouching] = useState(false);
  const drag = useRef<{ id: number; from: Point; hold: Point | null; value: number | null } | null>(null);

  const end = (e: PointerEvent, commit: boolean) => {
    const d = drag.current;
    if (!d || d.id !== e.pointerId) return;
    drag.current = null;
    setTouching(false);
    if (d.value === null) return;
    if (commit) onCommit(d.value);
    else onCancel();
  };

  return {
    touching,
    handlers: {
      onPointerDown: (e: PointerEvent<HTMLElement>) => {
        if (!enabled || value === null || drag.current || e.button !== 0) return;
        e.currentTarget.setPointerCapture(e.pointerId);
        drag.current = { id: e.pointerId, from: { x: e.clientX, y: e.clientY }, hold: null, value: null };
        setTouching(true);
      },
      onPointerMove: (e: PointerEvent<HTMLElement>) => {
        const d = drag.current;
        const box = area.current?.getBoundingClientRect();
        if (!d || d.id !== e.pointerId || !box || value === null) return;
        if (!d.hold && Math.hypot(e.clientX - d.from.x, e.clientY - d.from.y) < START_PX) return;
        const finger = { x: e.clientX - box.left, y: e.clientY - box.top };
        if (!d.hold) {
          const at = place(box);
          d.hold = { x: finger.x - at.x, y: finger.y - at.y };
        }
        const shown = d.value ?? value;
        const next = read({ x: finger.x - d.hold.x, y: finger.y - d.hold.y }, box, shown);
        if (next === shown) return;
        d.value = next;
        onChange(next);
      },
      onPointerUp: (e: PointerEvent<HTMLElement>) => end(e, true),
      onPointerCancel: (e: PointerEvent<HTMLElement>) => end(e, false),
    },
  };
}
