/** [fork] Turns an automation on or off, at once and without a question. */

import type { AutomationItem } from '@hapulse/core';
import { callService } from '../../ha/service';
import { useT } from '../../i18n/useT';
import './AutomationSwitch.css';

export function AutomationSwitch({ item: { id, name, state } }: { item: AutomationItem }) {
  const t = useT();
  const on = state === 'on';
  return (
    <label className="auto-row-toggle" aria-label={t(on ? 'automations.row.enabledAria' : 'automations.row.disabledAria', { name })}>
      <input
        type="checkbox"
        checked={on}
        disabled={state === 'unavailable'}
        onChange={() => void callService('automation', on ? 'turn_off' : 'turn_on', {}, { entity_id: id })}
      />
      <span className="auto-row-toggle__track" aria-hidden="true">
        <span className="auto-row-toggle__knob" />
      </span>
    </label>
  );
}
