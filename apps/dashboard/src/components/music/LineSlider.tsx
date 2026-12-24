/**
 * [fork] A thin line to drag (the app's `HPLineSlider`): volume and the place in a title. It is sent once, when the finger
 * lifts or the key is let go; until Home Assistant reports it (at most 4 s) the line stays where it was put. Looks in
 * styles/glas/music.css.
 */

import { useEffect, useRef, useState } from 'react';
import type { CSSProperties, KeyboardEvent } from 'react';

const HELD_MS = 4000;
const MOVE_KEYS: Record<string, 1 | -1> = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1 };

interface LineSliderProps {
  /** 0…max as reported */
  value: number;
  max: number;
  /** what an arrow key moves */
  keyStep: number;
  label: string;
  valueText: (v: number) => string;
  disabled?: boolean;
  /** a new value: Home Assistant has reported, what is held goes */
  report?: string | number | undefined;
  onStart?: () => void;
  onCommit: (v: number) => void;
  /** what the line shows while it is dragged or held; null: `value` again */
  onShown?: (v: number | null) => void;
}

export function LineSlider({ value, max, keyStep, label, valueText, disabled, report, onStart, onCommit, onShown }: LineSliderProps) {
  const [held, setHeld] = useState<number | null>(null);
  /** changed and not sent yet */
  const draft = useRef<number | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);

  const show = (v: number | null) => {
    clearTimeout(timer.current);
    setHeld(v);
    onShown?.(v);
  };
  const latest = useRef(show);
  latest.current = show;

  const change = (v: number) => {
    if (draft.current === null) onStart?.();
    draft.current = Math.min(max, Math.max(0, v));
    show(draft.current);
  };
  const commit = () => {
    const v = draft.current;
    if (v === null) return;
    draft.current = null;
    onCommit(v);
    timer.current = setTimeout(() => latest.current(null), HELD_MS);
  };
  const cancel = () => {
    draft.current = null;
    show(null);
  };

  useEffect(() => () => clearTimeout(timer.current), []);
  // reported: from here, or from somewhere else
  useEffect(() => {
    if (draft.current === null) latest.current(null);
  }, [report]);
  useEffect(() => {
    if (draft.current === null && held !== null && Math.abs(held - value) < max * 0.015) latest.current(null);
  }, [held, value, max]);

  const onKeyDown = (e: KeyboardEvent) => {
    const way = MOVE_KEYS[e.key];
    if (!way) return;
    e.preventDefault();
    change((held ?? value) + way * keyStep);
  };

  const now = held ?? value;
  return (
    <input
      type="range"
      className="g-mus-line"
      min={0}
      max={max}
      step="any"
      value={now}
      disabled={disabled}
      aria-label={label}
      aria-valuetext={valueText(now)}
      style={{ '--g-mus-at': max > 0 ? now / max : 0 } as CSSProperties}
      onChange={(e) => change(Number(e.target.value))}
      onPointerUp={commit}
      onPointerCancel={cancel}
      onKeyDown={onKeyDown}
      onKeyUp={commit}
      onBlur={commit}
    />
  );
}
