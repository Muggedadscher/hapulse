/** [fork] The pool's switch at the end of a row; the row is its label. */

interface PoolSwitchProps {
  label: string;
  on: boolean;
  disabled?: boolean;
  onChange: (on: boolean) => Promise<unknown>;
}

export function PoolSwitch({ label, on, disabled = false, onChange }: PoolSwitchProps) {
  return (
    <span className="pool-switch">
      <input
        type="checkbox"
        checked={on}
        disabled={disabled}
        onChange={(e) => void onChange(e.target.checked).catch(() => { /* toast shown */ })}
        aria-label={label}
      />
      <span className="pool-switch__track" aria-hidden="true"><span className="pool-switch__thumb" /></span>
    </span>
  );
}
