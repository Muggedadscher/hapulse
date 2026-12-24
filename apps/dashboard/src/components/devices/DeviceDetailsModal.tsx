/**
 * DeviceDetailsModal — a device with all its entities: what it is and where, then its controls, sensors, settings and
 * diagnoses, each to be used in its row.
 * [fork] After the native app (`DeviceWindow`): beside the page from 1100 px, else a sheet. Who may edit gets "Bearbeiten"
 * in its head: the star and the eye take the controls' place, with the hidden entities, stepped back. Favourites are the
 * person's own, hiding is for everybody.
 */

import { useEffect, useMemo, useState } from 'react';
import { Check, Eye, EyeOff, SlidersHorizontal } from 'lucide-react';
import { useShallow } from 'zustand/react/shallow';
import { deviceGroups, deviceHidden, deviceModel, deviceRowName, formatNumber, hideEntities } from '@hapulse/core';
import type { DeviceEntityCategory, DeviceModel } from '@hapulse/core';
import { useCanEdit, useEntities } from '../../ha/hooks';
import { useHiddenEverywhere } from '../../ha/useDevices';
import { useLocale, useT } from '../../i18n/useT';
import type { TKey } from '../../i18n/useT';
import { useEntityStore } from '../../stores/entityStore';
import { useSettingsStore } from '../../stores/settingsStore';
import { SystemIcon } from '../system/SystemIcon';
import { Modal } from '../ui/Modal';
import { DeviceEditRow, DeviceEntityRow } from './DeviceEntityRow';
import { useDeviceFace } from './DeviceItem';
import { integrationLabel } from './deviceMeta';
import './DeviceDetailsModal.css';

const CATEGORY: Record<DeviceEntityCategory, TKey> = {
  controls: 'devices.modal.category.controls',
  sensors: 'devices.modal.category.sensors',
  config: 'devices.modal.category.config',
  diagnostic: 'devices.modal.category.diagnostic',
};

interface DeviceDetailsModalProps {
  device: DeviceModel | null;
  open: boolean;
  onClose: () => void;
  /** counts up when a device is tapped */
  request?: number | undefined;
}

export function DeviceDetailsModal({ device, ...props }: DeviceDetailsModalProps) {
  return device && <DeviceWindow device={device} {...props} />;
}

function DeviceWindow({ device: opened, open, onClose, request }: DeviceDetailsModalProps & { device: DeviceModel }) {
  const t = useT();
  const locale = useLocale();
  const canEdit = useCanEdit();
  const registries = useEntityStore((s) => s.registries);
  const always = useHiddenEverywhere(true);
  // with its hidden entities; the registries may have changed since it was opened
  const device = useMemo(
    () => (registries && deviceModel(opened.id, registries, useEntityStore.getState().entities, always)) || opened,
    [registries, opened, always],
  );
  const { favorites, hiddenEntities, entityOverrides } = useSettingsStore(
    useShallow(({ customization: c }) => ({ favorites: c.favorites, hiddenEntities: c.hiddenEntities, entityOverrides: c.entityOverrides })),
  );
  const updateCustomization = useSettingsStore((s) => s.updateCustomization);
  const hidden = useMemo(() => new Set(hiddenEntities), [hiddenEntities]);
  const { icon, tone } = useDeviceFace(device, hidden);
  const ids = device.entities.map((e) => e.entity_id);
  const states = useEntities(ids);

  // nothing but hidden entities: there is only editing to do; another device starts without
  const allHidden = deviceHidden(device, hidden);
  const [wantsEdit, setWantsEdit] = useState(allHidden);
  useEffect(() => setWantsEdit(allHidden), [open, device.id]); // eslint-disable-line react-hooks/exhaustive-deps
  const editing = canEdit && (wantsEdit || allHidden);

  const groups = deviceGroups(editing ? device.entities : device.entities.filter((e) => !hidden.has(e.entity_id)));
  const hide = (list: string[], on: boolean) => updateCustomization({ hiddenEntities: hideEntities(list, on, hiddenEntities) });
  const toggleFavorite = (id: string) =>
    updateCustomization({ favorites: favorites.includes(id) ? favorites.filter((f) => f !== id) : [...favorites, id] });
  // the user's own name as it is, else Home Assistant's without the device's in front
  const nameOf = (id: string, name: string) => entityOverrides[id]?.name || deviceRowName(name, device.name);

  return (
    <Modal
      open={open}
      onClose={onClose}
      title={device.name}
      subtitle={[
        [device.areaName, integrationLabel(t, device.integration)],
        [device.manufacturer, device.model],
      ].map((line) => line.filter(Boolean).join(' · ')).filter(Boolean).join('\n')}
      lead={<span className="g-dev-symbol" data-tone={tone}><SystemIcon name={icon} size={24} /></span>}
      trailing={
        editing ? (
          <button type="button" className="g-head-btn" data-prominent aria-label={t('glas.edit.done')}
            onClick={() => (allHidden ? onClose() : setWantsEdit(false))}>
            <span aria-hidden="true"><Check size={18} strokeWidth={2.5} /></span>
          </button>
        ) : canEdit ? (
          <button type="button" className="g-head-btn" aria-label={t('glas.edit.label')} title={t('glas.edit.label')} onClick={() => setWantsEdit(true)}>
            <span aria-hidden="true"><SlidersHorizontal size={18} strokeWidth={2} /></span>
          </button>
        ) : undefined
      }
      className="g-dev-window"
      presentation="inspector"
      requestKey={request}
      contentKey={device.id}
    >
      <div className="device-modal">
        {editing && (
          <button type="button" className="device-modal__hide-all" onClick={() => hide(ids, !allHidden)}>
            <span aria-hidden="true">{allHidden ? <Eye size={18} strokeWidth={2} /> : <EyeOff size={18} strokeWidth={2} />}</span>
            {t(allHidden ? 'devices.modal.showAllEntities' : 'devices.modal.hideAllEntities')}
          </button>
        )}
        {groups.map(({ category, entities }) => (
          <section key={category} className="device-modal__section" data-category={category}>
            <div className="g-list-head">
              <h3>{t(CATEGORY[category])}</h3>
              <span>{formatNumber(entities.length, locale)}</span>
            </div>
            <ul className="device-modal__list">
              {entities.map(({ entity_id: id, name }) => {
                const live = states[ids.indexOf(id)];
                if (editing) {
                  return (
                    <DeviceEditRow
                      key={id}
                      name={nameOf(id, name)}
                      favorite={favorites.includes(id)}
                      hidden={hidden.has(id)}
                      onFavorite={() => toggleFavorite(id)}
                      onHide={() => hide([id], !hidden.has(id))}
                    />
                  );
                }
                return live && <DeviceEntityRow key={id} entity={live} name={nameOf(id, name)} />;
              })}
            </ul>
          </section>
        ))}
      </div>
    </Modal>
  );
}
