/**
 * [fork] A thermostat's target as a ring open at the bottom (the native app's `HPSetpointDial`, GLAS-DESIGN §7.11): a
 * knob to drag, a small dot at the temperature now, the target in the middle. Only the knob takes the finger, so the
 * page scrolls everywhere else on the ring; the arrow keys go step by step. The rules are core `overviewControls.ts`,
 * the looks styles/glas/overview-controls.css.
 */

import { useRef } from 'react';
import type { CSSProperties, KeyboardEvent } from 'react';
import { RING_START, RING_SWEEP, ringFraction, ringValue } from '@hapulse/core';
import type { RingRange } from '@hapulse/core';
import type { ClimateSetpoint } from '../../home/climateLogic';
import { RollingValue } from '../RollingValue';
import { useGrip } from '../useGrip';

/** The drawing's own units; the size on the page is CSS. */
const SIZE = 164;
const RADIUS = SIZE / 2 - 15;
const DOT_RADIUS = RADIUS - 17;

interface SetpointDialProps {
  ring: RingRange;
  /** Grid and ends of the thermostat. */
  sp: ClimateSetpoint;
  /** Off or not reachable: nothing to drag. */
  adjustable: boolean;
  value: number | null;
  /** The room's temperature now. */
  current: number | null;
  dragging: boolean;
  text: string;
  caption: string;
  /** Accessible name of the slider. */
  label: string;
  onChange: (value: number) => void;
  onCommit: (value: number) => void;
  onCancel: () => void;
  onStep: (dir: 1 | -1) => void;
}

const angle = (fraction: number) => RING_START + RING_SWEEP * fraction;

function onRing(fraction: number, radius: number) {
  const a = (angle(fraction) * Math.PI) / 180;
  return { x: SIZE / 2 + radius * Math.cos(a), y: SIZE / 2 + radius * Math.sin(a) };
}

export function SetpointDial({ ring, sp, adjustable, value, current, dragging, text, caption, label, onChange, onCommit, onCancel, onStep }: SetpointDialProps) {
  const area = useRef<HTMLDivElement>(null);
  const at = value === null ? null : ringFraction(ring, value);
  const grip = useGrip({
    area,
    enabled: adjustable,
    value,
    place: (box) => {
      const p = onRing(at ?? 0, RADIUS);
      return { x: (p.x * box.width) / SIZE, y: (p.y * box.height) / SIZE };
    },
    read: (p, box, from) => ringValue(ring, p.x - box.width / 2, p.y - box.height / 2, from, sp),
    onChange,
    onCommit,
    onCancel,
  });
  const arc = 2 * Math.PI * RADIUS;
  const dash = (fraction: number) => ({ strokeDasharray: `${arc * 0.75} ${arc}`, strokeDashoffset: arc * 0.75 * (1 - fraction) });
  const circle = { cx: SIZE / 2, cy: SIZE / 2, r: RADIUS, transform: `rotate(${RING_START} ${SIZE / 2} ${SIZE / 2})` };
  const dot = current === null ? null : onRing(ringFraction(ring, current), DOT_RADIUS);

  const onKeyDown = (e: KeyboardEvent) => {
    const dir = e.key === 'ArrowUp' || e.key === 'ArrowRight' ? 1 : e.key === 'ArrowDown' || e.key === 'ArrowLeft' ? -1 : null;
    if (dir === null) return;
    e.preventDefault();
    onStep(dir);
  };

  return (
    <div ref={area} className="g-dial" data-dragging={dragging || undefined}>
      <svg className="g-dial__ring" viewBox={`0 0 ${SIZE} ${SIZE}`} aria-hidden="true" focusable="false">
        <circle className="g-dial__track" {...circle} style={dash(1)} />
        {at !== null && <circle className="g-dial__glow" {...circle} style={dash(at)} />}
        {/* an empty dash would still draw its round end as a dot */}
        {at !== null && at > 0 && <circle className="g-dial__value" {...circle} style={dash(at)} />}
        {dot && <circle className="g-dial__now" cx={dot.x} cy={dot.y} r={3.5} />}
      </svg>
      <span className="g-dial__center" aria-hidden={adjustable || undefined}>
        <RollingValue className="g-dial__text" text={text} value={value ?? 0} />
        {value !== null && <span className="g-dial__caption">{caption}</span>}
      </span>
      {at !== null && (
        // turns around the middle, so the knob moves along the ring and not straight across it
        <span className="g-dial__arm" style={{ '--g-at': `${angle(at)}deg` } as CSSProperties}>
          <span
            className="g-dial__knob"
            data-touching={grip.touching || undefined}
            {...(adjustable
              ? {
                  role: 'slider',
                  tabIndex: 0,
                  'aria-label': label,
                  'aria-valuemin': sp.min,
                  'aria-valuemax': sp.max,
                  'aria-valuenow': value ?? undefined,
                  'aria-valuetext': text,
                  onKeyDown,
                  ...grip.handlers,
                }
              : {})}
          >
            <span className="g-dial__face" />
          </span>
        </span>
      )}
    </div>
  );
}
