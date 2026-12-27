/**
 * [fork] The window "Gerät anpassen" (admins), after the native app's `DeviceEditSheet`: the device's name in HAPulse,
 * whether it is a favourite of one's own and whether HAPulse shows it. The tile on top changes along; ✓ saves.
 */

import { useEffect, useId, useRef, useState } from 'react';
import { Check, SlidersHorizontal, Star } from 'lucide-react';
import { domainOf, formatEntityState, overviewLook } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { SettingsSwitch } from '../../doorbell/DoorbellSettings';
import { useLocale, useStateLabel, useT } from '../../i18n/useT';
import { useEntityStore } from '../../stores/entityStore';
import { useSettingsStore } from '../../stores/settingsStore';
import { Modal } from '../ui/Modal';
import { ClearButton } from './ClearButton';
import { DomainIcon } from './DomainIcon';
import { deviceEditPatch } from './deviceList';
import type { DeviceEdit, DeviceListItem } from './deviceList';

interface DeviceEditModalProps {
  open: boolean;
  /** as it was when the window opened */
  item: DeviceListItem;
  room: string;
  onClose: () => void;
}

export function DeviceEditModal({ open, item, room, onClose }: DeviceEditModalProps) {
  const t = useT();
  const entity = useEntityStore((s) => s.entities[item.id]);
  const update = useSettingsStore((s) => s.updateCustomization);
  const [edit, setEdit] = useState<DeviceEdit>(item);
  // the same device again: what was typed and thrown away last time is gone
  const [opened, setOpened] = useState(open);
  if (opened !== open) {
    setOpened(open);
    if (open) setEdit(item);
  }
  const changed = edit.name !== item.name || edit.favorite !== item.favorite || edit.hidden !== item.hidden;

  // removed in Home Assistant
  const gone = !entity;
  useEffect(() => {
    if (open && gone) onClose();
  }, [open, gone, onClose]);

  const save = () => {
    const patch = deviceEditPatch(useSettingsStore.getState().customization, item, edit);
    if (Object.keys(patch).length > 0) update(patch);
    onClose();
  };

  return (
    <Modal
      open={open && !gone}
      onClose={onClose}
      title={t('manage.device.title')}
      subtitle={room}
      icon={<SlidersHorizontal size={18} strokeWidth={1.75} />}
      swipeToClose={!changed}
      trailing={
        <button type="button" className="g-sched-done" aria-label={t('manage.save')} onClick={save}>
          <span className="g-sched-done__circle" aria-hidden="true"><Check size={18} strokeWidth={2.5} /></span>
        </button>
      }
    >
      {entity && <DeviceForm entity={entity} item={item} edit={edit} onEdit={setEdit} onSave={save} />}
    </Modal>
  );
}

/** What only reports something, or keeps the time it last ran, is never "on" (the app's `ShellDevice`). */
const NEVER_ON = [
  'sensor', 'binary_sensor', 'number', 'input_number', 'weather', 'sun', 'person', 'scene', 'button', 'input_button', 'script',
];

interface DeviceFormProps {
  entity: HassEntity;
  item: DeviceListItem;
  edit: DeviceEdit;
  onEdit: (edit: DeviceEdit) => void;
  onSave: () => void;
}

function DeviceForm({ entity, item, edit, onEdit, onSave }: DeviceFormProps) {
  const t = useT();
  const locale = useLocale();
  const stateLabel = useStateLabel();
  const field = useRef<HTMLInputElement>(null);
  const fieldId = useId();
  const original = item.original ?? item.name;
  const look = overviewLook(entity);
  const on = look.on && !NEVER_ON.includes(domainOf(item.id));
  return (
    <>
      <div className="g-dev-tile" data-off={edit.hidden || undefined} data-favorite={edit.favorite || undefined} aria-hidden="true">
        <div className="g-device" data-on={on || undefined} data-tone={look.tone}>
          <span className="g-device__open">
            <span className="g-device__circle"><DomainIcon entity={entity} size={20} /></span>
            <span className="g-device__text">
              <span className="g-device__name">{edit.name.trim() || original}</span>
              <span className="g-device__state">{formatEntityState(entity, locale, stateLabel)}</span>
            </span>
          </span>
          {edit.favorite && <Star className="g-dev-tile__star" size={15} strokeWidth={1.5} fill="currentColor" />}
        </div>
      </div>
      <div className="g-set-window__list">
        <div className="g-set-row g-dev-name">
          <label className="g-dev-name__label" htmlFor={fieldId}>{t('manage.device.name')}</label>
          <input
            ref={field}
            id={fieldId}
            type="text"
            className="g-set-field"
            placeholder={original}
            autoComplete="off"
            enterKeyHint="done"
            value={edit.name}
            onChange={(e) => onEdit({ ...edit, name: e.target.value })}
            onKeyDown={(e) => { if (e.key === 'Enter') onSave(); }}
          />
          {edit.name && (
            <ClearButton
              onClick={() => {
                onEdit({ ...edit, name: '' });
                field.current?.focus();
              }}
            />
          )}
        </div>
        <div className="g-set-row">
          <span className="g-set-row__label">{t('manage.device.favorite')}</span>
          <SettingsSwitch checked={edit.favorite} label={t('manage.device.favorite')} onChange={(favorite) => onEdit({ ...edit, favorite })} />
        </div>
        <div className="g-set-row">
          <span className="g-set-row__label">{t('manage.device.show')}</span>
          <SettingsSwitch checked={!edit.hidden} label={t('manage.device.show')} onChange={(shown) => onEdit({ ...edit, hidden: !shown })} />
        </div>
      </div>
      <p className="g-set-window__foot">{t('manage.device.foot', { name: original, id: item.id })}</p>
    </>
  );
}
