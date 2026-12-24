/**
 * [fork] PoolGauge — a ring that fills up to `value`, with something in its middle: the filter time, the battery's
 * charge, what is left of a manual run. It fills once when it appears, then follows.
 */

import type { ReactNode } from 'react';

interface PoolGaugeProps {
  /** Progress fraction, 0..1. */
  value: number;
  tone?: 'teal' | 'green';
  /** The big value in the middle, in the tone's ink when `inked`. */
  primary: ReactNode;
  inked?: boolean;
  secondary?: ReactNode;
  size: number;
  /** The countdown: it moves evenly from second to second. */
  ticking?: boolean;
}

const STROKE = 11;

export function PoolGauge({ value, tone = 'teal', primary, inked = false, secondary, size, ticking = false }: PoolGaugeProps) {
  const clamped = Math.min(1, Math.max(0, Number.isFinite(value) ? value : 0));
  const r = (size - STROKE) / 2;
  const c = 2 * Math.PI * r;
  const circle = { cx: size / 2, cy: size / 2, r, fill: 'none', strokeWidth: STROKE };
  return (
    <div className="pool-gauge" data-tone={tone} style={{ width: size, height: size }}>
      <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} aria-hidden="true">
        <circle className="pool-gauge__track" {...circle} />
        {/* the round cap of an empty ring would leave a dot */}
        {clamped > 0 && (
          <circle
            className={`pool-gauge__value${ticking ? ' pool-gauge__value--ticking' : ''}`}
            {...circle}
            strokeLinecap="round"
            strokeDasharray={`${clamped * c} ${c}`}
            transform={`rotate(-90 ${size / 2} ${size / 2})`}
          />
        )}
      </svg>
      <div className="pool-gauge__center">
        <span className={`pool-gauge__primary${inked ? ' pool-gauge__primary--inked' : ''}`}>{primary}</span>
        {secondary != null && <span className="pool-gauge__secondary">{secondary}</span>}
      </div>
    </div>
  );
}
