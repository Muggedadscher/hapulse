/**
 * [fork] A choice as rows with a value and a check on the chosen one: the room's temperature source. Radios
 * (`role="radiogroup"`): arrow keys, Home and End choose and move the focus like the segment
 * (components/glas/Segment.tsx), only the chosen row is in the tab order. Looks in styles/glas/room-temperature.css.
 */

import React, { useRef } from 'react';
import { Check } from 'lucide-react';

export interface RoomPickerRow {
  key: string;
  name: string;
  value: string;
}

interface RoomPickerProps {
  rows: readonly RoomPickerRow[];
  selected: string;
  onSelect: (key: string) => void;
  /** Accessible name of the group. */
  label: string;
}

export function RoomPicker({ rows, selected, onSelect, label }: RoomPickerProps) {
  const ref = useRef<HTMLDivElement>(null);
  const n = rows.length;
  const index = Math.max(0, rows.findIndex((r) => r.key === selected));

  function onKeyDown(e: React.KeyboardEvent<HTMLDivElement>) {
    let i: number | null = null;
    if (e.key === 'ArrowDown' || e.key === 'ArrowRight') i = (index + 1) % n;
    else if (e.key === 'ArrowUp' || e.key === 'ArrowLeft') i = (index - 1 + n) % n;
    else if (e.key === 'Home') i = 0;
    else if (e.key === 'End') i = n - 1;
    const next = i === null ? undefined : rows[i];
    if (i === null || !next) return;
    e.preventDefault();
    if (next.key !== selected) onSelect(next.key);
    ref.current?.querySelectorAll<HTMLButtonElement>('.g-pick__row')[i]?.focus();
  }

  return (
    <div ref={ref} role="radiogroup" aria-label={label} className="g-pick" onKeyDown={onKeyDown}>
      {rows.map((r, i) => (
        <button
          key={r.key}
          type="button"
          role="radio"
          aria-checked={i === index}
          tabIndex={i === index ? 0 : -1}
          className="g-pick__row"
          onClick={() => {
            if (r.key !== selected) onSelect(r.key);
          }}
        >
          <span className="g-pick__line">
            <span className="g-pick__name">{r.name}</span>
            <span className="g-pick__value">{r.value}</span>
            <Check className="g-pick__check" size={18} strokeWidth={2.5} aria-hidden="true" />
          </span>
        </button>
      ))}
    </div>
  );
}
