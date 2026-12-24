/**
 * [fork] One device on its page, as in the native app: a row (symbol in the colour of what it does now, name, integration
 * and number of entities; the integration tells devices of one name apart) or a tile (name and number). A tap opens the
 * device's window.
 */

import { deviceHidden, deviceLook, deviceUnavailable } from '@hapulse/core';
import type { DeviceModel } from '@hapulse/core';
import { useEntities } from '../../ha/hooks';
import { useT } from '../../i18n/useT';
import { SystemIcon } from '../system/SystemIcon';
import { SystemRow } from '../system/SystemRow';
import { integrationLabel } from './deviceMeta';

export interface DeviceItemProps {
  device: DeviceModel;
  hiddenEntities: ReadonlySet<string>;
  /** its window is open */
  selected: boolean;
  onOpen: (device: DeviceModel) => void;
}

/** Symbol, colour and what there is to say about the device now. */
export function useDeviceFace(device: DeviceModel, hiddenEntities: ReadonlySet<string>) {
  const t = useT();
  const states = useEntities(device.entities.map((e) => e.entity_id));
  const entityOf = (id: string) => states.find((e) => e?.entity_id === id);
  const { icon, tone } = deviceLook(device, entityOf);
  const hidden = deviceHidden(device, hiddenEntities);
  const gone = deviceUnavailable(device, entityOf);
  return {
    icon,
    tone: tone ?? undefined,
    faded: hidden ? ('hidden' as const) : gone ? ('gone' as const) : undefined,
    count: hidden
      ? t('settings.roomsPage.hidden')
      : gone
        ? t('entityState.unavailable')
        : t('devices.card.entityCount', { count: device.entityCount }),
  };
}

export function DeviceRow({ device, hiddenEntities, selected, onOpen, withRoom }: DeviceItemProps & { withRoom: boolean }) {
  const t = useT();
  const { icon, tone, faded, count } = useDeviceFace(device, hiddenEntities);
  return (
    <SystemRow
      id={device.id}
      round
      icon={<SystemIcon name={icon} size={18} />}
      tone={tone}
      name={device.name}
      sub={[withRoom ? device.areaName : null, integrationLabel(t, device.integration), count].filter(Boolean).join(' · ')}
      faded={faded}
      chevron
      selected={selected}
      onOpen={() => onOpen(device)}
    />
  );
}

export function DeviceTile({ device, hiddenEntities, selected, onOpen }: DeviceItemProps) {
  const { icon, tone, faded, count } = useDeviceFace(device, hiddenEntities);
  return (
    <button
      type="button"
      className="device-card"
      data-id={device.id}
      data-faded={faded}
      data-selected={selected || undefined}
      aria-expanded={selected || undefined}
      onClick={() => onOpen(device)}
    >
      <span className="g-sys-row__icon" data-round data-tone={tone} aria-hidden="true"><SystemIcon name={icon} size={18} /></span>
      <span className="device-card__body">
        <span className="device-card__name">{device.name}</span>
        <span className="device-card__count">{count}</span>
      </span>
    </button>
  );
}
