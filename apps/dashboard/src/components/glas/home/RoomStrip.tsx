/**
 * [fork] A row of chips along a card of the overview, from edge to edge and scrolling sideways (the native app's
 * `OverviewStrip`): the rooms of the climate and the blinds card. With `selected` they are radios (arrow keys, Home and
 * End choose, only the chosen one is in the tab order), the chosen one is ringed in the accent and comes into sight;
 * without it every chip is a button that opens something. In size L all of them stand in rows. Looks in
 * styles/glas/overview-controls.css.
 */

import { useEffect, useRef } from 'react';
import type { KeyboardEvent, ReactNode } from 'react';

export interface StripChip {
  id: string;
  face: ReactNode;
}

interface RoomStripProps {
  chips: readonly StripChip[];
  /** The chosen chip; undefined = the chips open something. */
  selected?: string | undefined;
  /** Accessible name of the group. */
  label: string;
  onPick: (id: string) => void;
}

export function RoomStrip({ chips, selected, label, onPick }: RoomStripProps) {
  const ref = useRef<HTMLDivElement>(null);
  const chooses = selected !== undefined;
  const index = chips.findIndex((c) => c.id === selected);
  const first = useRef(true);

  useEffect(() => {
    if (first.current) {
      first.current = false;
      return;
    }
    const strip = ref.current;
    const chip = strip?.children[index];
    if (!strip || !(chip instanceof HTMLElement)) return;
    // only the strip moves, never the page (scrollIntoView moves both)
    const left = chip.offsetLeft - (strip.clientWidth - chip.offsetWidth) / 2;
    strip.scrollTo({ left, behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' });
  }, [index]);

  const onKeyDown = (e: KeyboardEvent) => {
    const n = chips.length;
    const i =
      e.key === 'ArrowDown' || e.key === 'ArrowRight' ? (index + 1) % n
      : e.key === 'ArrowUp' || e.key === 'ArrowLeft' ? (index - 1 + n) % n
      : e.key === 'Home' ? 0
      : e.key === 'End' ? n - 1
      : null;
    const next = i === null ? undefined : chips[i];
    if (i === null || !next) return;
    e.preventDefault();
    onPick(next.id);
    (ref.current?.children[i] as HTMLElement | undefined)?.focus({ preventScroll: true });
  };

  return (
    <div ref={ref} className="g-strip" role={chooses ? 'radiogroup' : 'group'} aria-label={label} onKeyDown={chooses ? onKeyDown : undefined}>
      {chips.map((c, i) => (
        <button
          key={c.id}
          type="button"
          className="g-strip__chip"
          {...(chooses ? { role: 'radio', 'aria-checked': i === index, tabIndex: i === index ? 0 : -1 } : { 'aria-haspopup': 'dialog' as const })}
          onClick={() => onPick(c.id)}
        >
          {c.face}
        </button>
      ))}
    </div>
  );
}
