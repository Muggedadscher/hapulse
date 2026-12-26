/** [fork] The heating plan's switch (card head, window), also in the door's guest window: one button with role switch. */

import './heating.css';


/**
 * The plan switch: the iOS switch (controls.css `.g-switch`). Disabled by
 * `aria-disabled`, not `disabled`: a disabled button loses the keyboard focus, and the switch is disabled while its
 * own call runs.
 */
export function HeatingSwitch({ on, disabled, label, onChange }: { on: boolean; disabled?: boolean; label: string; onChange: (on: boolean) => void }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={on}
      aria-label={label}
      className="heating-switch"
      aria-disabled={disabled || undefined}
      onClick={() => {
        if (!disabled) onChange(!on);
      }}
    >
      <span className="g-switch" aria-hidden="true" />
    </button>
  );
}
