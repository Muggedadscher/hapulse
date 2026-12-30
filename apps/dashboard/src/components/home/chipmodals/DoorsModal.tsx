import React from 'react';
import { DoorOpen, Grid2x2 } from 'lucide-react';
import { useShallow } from 'zustand/react/shallow';
import { Modal } from '../../ui/Modal';
import { EmptyState } from '../../ui/EmptyState';
import { useEntityStore } from '../../../stores/entityStore';
import { useSettingsStore } from '../../../stores/settingsStore';
import { contactStatus, contactSummary, contactTone, sortContacts } from '@hapulse/core'; // [fork]
import type { HassEntity } from '@hapulse/core';
import { contactSummaryText } from '../../security/contactText'; // [fork]
import { useT } from '../../../i18n/useT';
import { useEntityName } from '../../../lib/entityName'; // [fork]
import { useChipWindow } from '../chipLabels'; // [fork] Glas: the chip's label under the title (K97)
import './chipmodals.css';

const DOOR_CLASSES = new Set(['door', 'garage_door', 'opening']);

interface DoorsModalProps {
  open: boolean;
  onClose: () => void;
}

function SensorRow({ sensor }: { sensor: HassEntity }) {
  const t = useT();
  const nameOf = useEntityName(); // [fork]
  const status = contactStatus(sensor.state); // [fork] without a connection: not "closed"
  const isOpen = status === 'open';
  const name = nameOf(sensor, sensor.entity_id.split('.')[1]);

  return (
    <div className="doors-modal__row">
      <span className="doors-modal__row-name">{name}</span>
      <span
        className={[
          'doors-modal__pill',
          `doors-modal__pill--${status}`, // [fork]
        ].join(' ')}
      >
        {isOpen && <span className="doors-modal__dot" aria-hidden="true" />}
        {status === 'unavailable' ? t('energy.battery.unavailable') /* [fork] */ : isOpen ? t('home.chipmodals.doors.open') : t('home.chipmodals.doors.closed')}
      </span>
    </div>
  );
}

interface SectionProps {
  icon: React.ReactNode;
  label: string;
  sensors: HassEntity[];
}

function Section({ icon, label, sensors }: SectionProps) {
  const t = useT();
  const sum = contactSummary(sensors); // [fork]
  const tone = contactTone(sum);
  return (
    <div className="doors-modal__group">
      <div className="doors-modal__group-header">
        <span className="doors-modal__group-icon">{icon}</span>
        <span className="doors-modal__group-label">{label}</span>
        <span
          className={[
            'doors-modal__group-count',
            tone === 'open' ? 'doors-modal__group-count--alert' : tone === 'unavailable' ? 'doors-modal__group-count--warn' : '', // [fork]
          ]
            .filter(Boolean)
            .join(' ')}
        >
          {/* [fork] */ contactSummaryText(t, sum, (count) => t('home.summaryChips.openCount', { count }), `0/${sum.total}`)}
        </span>
      </div>
      <div className="doors-modal__list">
        {sensors.map((s) => (
          <SensorRow key={s.entity_id} sensor={s} />
        ))}
      </div>
    </div>
  );
}

export function DoorsModal({ open, onClose }: DoorsModalProps) {
  const t = useT();
  const subtitle = useChipWindow('doors', open); // [fork]
  const hiddenEntities = useSettingsStore(
    useShallow((s) => s.customization.hiddenEntities)
  );

  const sensors = useEntityStore(
    useShallow((s) =>
      (open ? Object.values(s.entities) : []).filter((e) => {
        // [fork] the cheap check first: this runs on every entity update, open or not
        if (!e.entity_id.startsWith('binary_sensor.')) return false;
        if (hiddenEntities.includes(e.entity_id)) return false;
        const dc = e.attributes.device_class as string | undefined;
        return (
          dc === 'door' ||
          dc === 'window' ||
          dc === 'opening' ||
          dc === 'garage_door'
        );
      })
    )
  );

  // [fork] open first, then without a connection, then closed
  const doors = sortContacts(sensors.filter((e) => DOOR_CLASSES.has((e.attributes.device_class as string) ?? '')));
  const windows = sortContacts(sensors.filter((e) => (e.attributes.device_class as string | undefined) === 'window'));

  return (
    <Modal
      open={open}
      onClose={onClose}
      title={t('home.chipmodals.doors.title')}
      subtitle={subtitle} // [fork]
      icon={<DoorOpen size={20} strokeWidth={1.75} />}
    >
      {sensors.length === 0 ? (
        <EmptyState
          icon={<DoorOpen size={32} strokeWidth={1.5} />}
          title={t('home.chipmodals.doors.emptyTitle')}
          description={t('home.chipmodals.doors.emptyDescription')}
        />
      ) : (
        <div className="doors-modal">
          {doors.length > 0 && (
            <Section
              icon={<DoorOpen size={14} strokeWidth={1.75} />}
              label={t('home.chipmodals.doors.doorsLabel')}
              sensors={doors}
            />
          )}
          {windows.length > 0 && (
            <Section
              icon={<Grid2x2 size={14} strokeWidth={1.75} />}
              label={t('home.chipmodals.doors.windowsLabel')}
              sensors={windows}
            />
          )}
        </div>
      )}
    </Modal>
  );
}
