import { useEffect, useState } from 'react';
import { ShieldAlert } from 'lucide-react';
import { useShallow } from 'zustand/react/shallow';
import { Modal } from '../../ui/Modal';
import { EmptyState } from '../../ui/EmptyState';
import { AlarmPanelCard } from '../../security/AlarmPanelCard';
import { useEntityStore } from '../../../stores/entityStore';
import { useSettingsStore } from '../../../stores/settingsStore';
import { sortAlarmPanels } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { useT } from '../../../i18n/useT';

interface AlarmModalProps {
  open: boolean;
  onClose: () => void;
}

export function AlarmModal({ open, onClose }: AlarmModalProps) {
  const t = useT();
  // All visible panels, most severe first — a home can have a master plus
  // per-area panels (Alarmo), and a hidden panel must not appear here.
  const hiddenEntities = useSettingsStore(
    useShallow((s) => s.customization.hiddenEntities)
  );
  const panels = useEntityStore(
    useShallow((s) =>
      sortAlarmPanels(
        // [fork] the cheap check first: this runs on every entity update, open or not
        (open ? Object.values(s.entities) : []).filter((e) => e.entity_id.startsWith('alarm_control_panel.') && !hiddenEntities.includes(e.entity_id))
      )
    )
  );

  return (
    <Modal
      open={open}
      onClose={onClose}
      title={t('home.chipmodals.alarm.title')}
      icon={<ShieldAlert size={20} strokeWidth={1.75} />}
    >
      {panels.length === 0 ? (
        <EmptyState
          icon={<ShieldAlert size={32} strokeWidth={1.5} />}
          title={t('home.chipmodals.alarm.emptyTitle')}
          description={t('home.chipmodals.alarm.emptyDescription')}
        />
      ) : (
        <AlarmPanels panels={panels} /> // [fork]
      )}
    </Modal>
  );
}

/** [fork] The panels in the order the window opened with: one that changes its state must not slide under the finger. */
function AlarmPanels({ panels }: { panels: readonly HassEntity[] }) {
  const [order, setOrder] = useState(() => panels.map((p) => p.entity_id));
  const byId = new Map(panels.map((p) => [p.entity_id, p]));
  const shown = [...order.flatMap((id) => byId.get(id) ?? []), ...panels.filter((p) => !order.includes(p.entity_id))];
  const ids = shown.map((p) => p.entity_id).join(' ');
  useEffect(() => setOrder(ids.split(' ')), [ids]);
  return (
    <div className="alarm-modal__content" data-several={shown.length > 1 || undefined}>
      {shown.map((panel) => <AlarmPanelCard key={panel.entity_id} entity={panel} place={shown.length > 1 ? 'named' : 'alone'} />)}
    </div>
  );
}
