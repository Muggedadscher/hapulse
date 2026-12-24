/** [fork] What started a run, in words and as a symbol. The names are read when a row is drawn, not followed. */

import { useCallback } from 'react';
import type { ReactNode } from 'react';
import { triggerSymbol } from '@hapulse/core';
import type { AutomationTrigger } from '@hapulse/core';
import { useT } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName';
import { useEntityStore } from '../../stores/entityStore';
import { SystemIcon } from '../system/SystemIcon';
import { triggerText } from './automationText';

export function useTrigger(): (trigger: AutomationTrigger | null) => { text: string | null; icon: ReactNode } {
  const t = useT();
  const nameOf = useEntityName();
  return useCallback(
    (trigger) => {
      const { entities } = useEntityStore.getState();
      const symbol = triggerSymbol(trigger, trigger ? entities[trigger] : undefined);
      return { text: triggerText(trigger, entities, nameOf, t), icon: <SystemIcon name={symbol} size={18} /> };
    },
    [nameOf, t],
  );
}
