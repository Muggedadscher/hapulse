/**
 * [fork] The batteries without a charge: a row below the card's list ("7 not reporting") and its window with their
 * names. The list scrolls inside the card, so the row stands below it, where it is always in view. A tap on a name
 * opens the sensor's detail with its history.
 */

import React, { useMemo, useState } from 'react';
import { ChevronRight, CloudOff } from 'lucide-react';
import type { HassEntity } from '@hapulse/core';
import { Modal } from '../ui/Modal';
import { useT } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName';
import { useEntityStore } from '../../stores/entityStore';
import { useUIStore } from '../../stores/uiStore';
import { batteryName } from './batteryName';

export function SilentBatteries({ batteries }: { batteries: HassEntity[] }) {
  const t = useT();
  const nameOf = useEntityName();
  const registries = useEntityStore((s) => s.registries);
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  const [open, setOpen] = useState(false);

  const rows = useMemo(() => {
    if (!open) return [];
    const areas = new Map((registries?.areas ?? []).map((a) => [a.area_id, a.name]));
    const devices = new Map((registries?.devices ?? []).map((d) => [d.id, d.area_id]));
    const entries = new Map((registries?.entities ?? []).map((e) => [e.entity_id, e]));
    return batteries
      .map((e) => {
        const entry = entries.get(e.entity_id);
        const area = entry?.area_id ?? devices.get(entry?.device_id ?? '');
        const name = batteryName(e, nameOf);
        const room = area ? areas.get(area) : undefined;
        // the room only where the name does not say it already
        return { id: e.entity_id, name, room: room && !name.toLowerCase().includes(room.toLowerCase()) ? room : undefined };
      })
      .sort((a, b) => a.name.localeCompare(b.name));
  }, [open, batteries, registries, nameOf]);

  return (
    <>
      <button type="button" className="g-bat-silent-link" aria-haspopup="dialog" onClick={() => setOpen(true)}>
        <span>{t('system.batteries.silentCount', { count: batteries.length })}</span>
        <ChevronRight size={16} strokeWidth={2.25} aria-hidden="true" />
      </button>
      <Modal open={open} onClose={() => setOpen(false)} title={t('system.batteries.silent')} icon={<CloudOff size={20} strokeWidth={1.75} />}>
        <ul className="g-bat-silent">
          {rows.map(({ id, name, room }) => (
            <li key={id} className="g-bat-silent__item">
              <button type="button" className="g-bat-silent__row" onClick={() => openEntityDetail(id)}>
                <span className="g-bat-silent__icon" aria-hidden="true">
                  <CloudOff size={18} strokeWidth={2} />
                </span>
                <span className="g-bat-silent__text">
                  <span className="g-bat-silent__name">{name}</span>
                  {room && <span className="g-bat-silent__room">{room}</span>}
                </span>
                <ChevronRight size={16} strokeWidth={2.25} className="g-bat-silent__chevron" aria-hidden="true" />
              </button>
            </li>
          ))}
        </ul>
      </Modal>
    </>
  );
}
