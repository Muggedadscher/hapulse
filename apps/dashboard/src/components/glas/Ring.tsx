/**
 * [fork] A ring that fills clockwise from the top (native app `HPRing`): track `fill`, the arc in the tone's full
 * colour. It draws itself when it appears and follows the value. Looks in styles/glas/controls.css (`.g-ring`).
 */

import type { CSSProperties, ReactNode } from 'react';

export type RingTone = 'green' | 'yellow' | 'orange' | 'red';

interface RingProps {
  /** 0…1 */
  fraction: number;
  tone: RingTone;
  size: number;
  lineWidth: number;
  /** seconds before it draws itself (rings under each other fill one after the other) */
  delay?: number;
  /** in its middle */
  children?: ReactNode;
}

export function Ring({ fraction, tone, size, lineWidth, delay = 0, children }: RingProps) {
  const r = (size - lineWidth) / 2;
  const length = 2 * Math.PI * r;
  const filled = Math.max(0, Math.min(1, fraction));
  const circle = { cx: size / 2, cy: size / 2, r, strokeWidth: lineWidth };
  return (
    <span className="g-ring" data-tone={tone} style={{ width: size, height: size }}>
      <svg viewBox={`0 0 ${size} ${size}`} width={size} height={size} aria-hidden="true" focusable="false">
        <circle {...circle} className="g-ring__track" />
        {filled > 0 && (
          <circle
            {...circle}
            className="g-ring__arc"
            strokeDasharray={`${length} ${length}`}
            style={{ '--g-ring-empty': length, strokeDashoffset: length * (1 - filled), animationDelay: `${delay}s` } as CSSProperties}
            transform={`rotate(-90 ${size / 2} ${size / 2})`}
          />
        )}
      </svg>
      <span className="g-ring__middle">{children}</span>
    </span>
  );
}
