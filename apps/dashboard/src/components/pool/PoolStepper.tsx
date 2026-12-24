/**
 * [fork] PoolStepper — a value of Home Assistant that is set in steps, − value + in one capsule; "—" while it is not
 * known. Quick taps count on from the value just sent (`usePendingValue`).
 */

import { Minus, Plus } from 'lucide-react';
import { usePendingValue } from '../../lib/usePendingValue';

interface PoolStepperProps {
  /** Names the buttons, together with `stepText`: "An ab −5 %". */
  label: string;
  stepText: string;
  /** NaN while it is not known. */
  value: number;
  text: (value: number) => string;
  /** The value one step on; null where it does not move. */
  next: (from: number, dir: 1 | -1) => number | null;
  send: (value: number) => Promise<unknown>;
}

export function PoolStepper({ label, stepText, value, text, next, send }: PoolStepperProps) {
  const { shown, step } = usePendingValue(value);
  if (Number.isNaN(shown)) return <span className="pool-stepper__value">—</span>;
  const button = (dir: 1 | -1) => {
    const Icon = dir > 0 ? Plus : Minus;
    return (
      <button
        type="button"
        className="pool-stepper__btn"
        aria-label={`${label} ${dir > 0 ? '+' : '−'}${stepText}`}
        disabled={next(shown, dir) === null}
        onClick={() => step((from) => next(from, dir) ?? from, send)}
      >
        <Icon size={18} strokeWidth={2} />
      </button>
    );
  };
  return (
    <div className="pool-stepper">
      {button(-1)}
      <span className="pool-stepper__value" aria-live="polite">{text(shown)}</span>
      {button(1)}
    </div>
  );
}
