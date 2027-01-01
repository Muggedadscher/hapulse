/**
 * [fork] The hours of a day as 24 grey bars, the chosen one in the accent (native app `HPHourBars`). A tap or a sideways
 * drag chooses an hour, a tap on the chosen one lets it go; the page still scrolls. Arrow keys step through the hours,
 * Escape lets go. Looks in styles/glas/controls.css (`.g-hours`).
 */

import { useRef } from 'react';
import type { KeyboardEvent, PointerEvent } from 'react';
import { GreyColumns } from './Grey';

interface HourBarsProps {
  /** 24, one per hour */
  values: readonly number[];
  selected: number | null;
  onSelect: (hour: number | null) => void;
  /** the words under 0, 6, 12 and 18 o'clock */
  marks: readonly string[];
  /** the word at the right end ("24 Uhr") */
  end: string;
  height?: number;
  label: string;
  /** the chosen hour or the day in words, for screen readers */
  valueText: string;
  /** the runs are still on their way: grey columns */
  blank?: boolean;
}

export function HourBars({ values, selected, onSelect, marks, end, height = 56, label, valueText, blank }: HourBarsProps) {
  const last = values.length - 1;
  const most = Math.max(1, ...values);
  const drag = useRef<{ x: number; moved: boolean } | null>(null);

  const hourAt = (e: PointerEvent<HTMLDivElement>) => {
    const box = e.currentTarget.getBoundingClientRect();
    return Math.min(last, Math.max(0, Math.floor(((e.clientX - box.left) / box.width) * values.length)));
  };
  const onPointerMove = (e: PointerEvent<HTMLDivElement>) => {
    const d = drag.current;
    if (!d) return;
    if (Math.abs(e.clientX - d.x) > 6) d.moved = true;
    if (d.moved) onSelect(hourAt(e));
  };
  const onPointerUp = (e: PointerEvent<HTMLDivElement>) => {
    const hour = hourAt(e);
    if (drag.current && !drag.current.moved) onSelect(hour === selected ? null : hour);
    drag.current = null;
  };
  const onKeyDown = (e: KeyboardEvent) => {
    const next: Record<string, number | null> = {
      ArrowRight: selected === null ? 0 : Math.min(last, selected + 1),
      ArrowLeft: selected === null ? last : Math.max(0, selected - 1),
      Home: 0,
      End: last,
    };
    if (selected !== null) next.Escape = null;
    if (!(e.key in next)) return;
    e.preventDefault(); // Escape closes the window around it only when no hour is chosen
    onSelect(next[e.key]!);
  };

  return (
    <div className="g-hours">
      <div
        className="g-hours__bars"
        style={{ height }}
        role="slider"
        tabIndex={0}
        aria-label={label}
        aria-valuemin={0}
        aria-valuemax={last}
        aria-valuenow={selected ?? 0}
        aria-valuetext={valueText}
        onPointerDown={(e) => {
          if (e.button !== 0) return;
          drag.current = { x: e.clientX, moved: false };
          e.currentTarget.setPointerCapture(e.pointerId);
        }}
        onPointerMove={onPointerMove}
        onPointerUp={onPointerUp}
        onPointerCancel={() => (drag.current = null)}
        onKeyDown={onKeyDown}
      >
        {blank ? <GreyColumns count={values.length} gap={3} radius={2} /> : values.map((v, hour) => (
          <span
            key={hour}
            data-selected={hour === selected || undefined}
            data-empty={v === 0 || undefined}
            style={v > 0 ? { height: `${Math.max(8, (v / most) * 100)}%` } : undefined}
          />
        ))}
      </div>
      <div className="g-hours__marks" aria-hidden="true">
        {marks.map((m) => <span key={m}>{m}</span>)}
        <span>{end}</span>
      </div>
    </div>
  );
}

/** The same day in a list row's second line, only to look at. */
export function HourSpark({ values }: { values: readonly number[] }) {
  const most = Math.max(1, ...values);
  const step = 63 / values.length;
  return (
    <svg className="g-hour-spark" width={62} height={15} viewBox="0 0 62 15" aria-hidden="true">
      {values.map((v, hour) => {
        const h = v > 0 ? Math.max(2, (15 * v) / most) : 1;
        return <rect key={hour} data-empty={v === 0 || undefined} x={hour * step} y={15 - h} width={step - 1} height={h} />;
      })}
    </svg>
  );
}
