/**
 * An entity's row in its device's window: the name, which opens the entity's detail with its history, and by its kind what
 * can be done with it. What only measures or does not answer shows its state.
 * [fork] After the native app (`DeviceEntityRow`, `DeviceEditRow`); what a row offers is core `deviceRowControl`.
 */

import type { ReactNode } from 'react';
import { ChevronDown, ChevronRight, ChevronsUpDown, ChevronUp, Eye, EyeOff, House, Minus, Pause, Play, Plus, SkipBack, SkipForward, Square, Star } from 'lucide-react';
import { deviceRowControl, domainOf, formatEntityState, formatNumber, stepNumber } from '@hapulse/core';
import type { HassEntity } from '@hapulse/core';
import { callService } from '../../ha/service';
import { useTemperatureUnit } from '../../ha/temperatureUnit';
import { useLocale, useStateLabel, useT } from '../../i18n/useT';
import type { TKey } from '../../i18n/useT';
import { usePendingValue } from '../../lib/usePendingValue';
import { useUIStore } from '../../stores/uiStore';
import { useGarageAction } from '../garage/GarageConfirm';
import { climateSetpoint, stepSetpoint } from '../home/climateLogic';
import { useLockAction } from '../security/LockConfirm';
import { lockBusy } from '../security/lockLogic';

interface DeviceEntityRowProps {
  entity: HassEntity;
  name: string;
}

export function DeviceEntityRow({ entity, name }: DeviceEntityRowProps) {
  const t = useT();
  const locale = useLocale();
  const stateLabel = useStateLabel();
  const unit = useTemperatureUnit();
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  const lockAction = useLockAction();
  const garageAction = useGarageAction();
  const domain = domainOf(entity.entity_id);
  const send = (service: string, data: Record<string, unknown> = {}) => callService(domain, service, data, { entity_id: entity.entity_id });
  // a refusal shows its notice (ha/service.ts)
  const run = (service: string, data?: Record<string, unknown>) => void send(service, data).catch(() => {});
  const iconButton = (label: TKey, icon: ReactNode, onClick: () => void, disabled = false) => (
    <button type="button" className="device-icon-btn" aria-label={`${t(label)}: ${name}`} disabled={disabled} onClick={onClick}>
      {icon}
    </button>
  );
  const action = (title: string, onClick: () => void, disabled = false) => (
    <button type="button" className="device-row-action" aria-label={`${title}, ${name}`} disabled={disabled} onClick={onClick}>
      {title}
    </button>
  );
  const stateText = formatEntityState(entity, locale, stateLabel);

  const control = (): ReactNode => {
    // nothing to set on what does not answer
    if (entity.state === 'unavailable') return null;
    const c = deviceRowControl(entity);
    switch (c.kind) {
      case 'toggle':
        // on or off, not "toggle": a second tap before a slow device answers must not undo the first
        return (
          <button type="button" role="switch" aria-checked={c.on} aria-label={name} className={`device-toggle${c.on ? ' device-toggle--on' : ''}`}
            onClick={() => run(c.on ? 'turn_off' : 'turn_on')}>
            <span className="device-toggle__knob" aria-hidden="true" />
          </button>
        );
      case 'lock':
        return action(
          t(c.locked ? 'security.locks.unlock' : 'security.locks.lock'),
          () => lockAction.request(c.locked ? 'unlock' : 'lock', [entity]),
          lockBusy(entity.state),
        );
      case 'climate': {
        const sp = climateSetpoint(entity.attributes, unit);
        if (entity.state === 'off' || sp.value === null || sp.min >= sp.max) return null;
        return (
          <Stepper
            name={name} reported={sp.value} min={sp.min} max={sp.max}
            text={(v) => `${formatNumber(v, locale, { minDecimals: sp.decimals, maxDecimals: 1 })}°`}
            next={(from, dir) => stepSetpoint(from, dir, sp)}
            send={(temperature) => send('set_temperature', { temperature })}
          />
        );
      }
      case 'number': {
        const { number } = c;
        return (
          <Stepper
            name={name} reported={number.value} min={number.min} max={number.max}
            text={(v) => formatNumber(v, locale, { maxDecimals: 3 }) + (number.unit ? `\u00a0${number.unit}` : '')}
            next={(from, dir) => stepNumber(from, dir, number)}
            send={(value) => send('set_value', { value })}
          />
        );
      }
      case 'garage':
        return (
          <div className="device-transport">
            {iconButton('devices.row.openAria', <ChevronUp size={18} strokeWidth={2} />, () => garageAction.request('open', [entity]), !c.canOpen)}
            {c.canStop && iconButton('devices.row.stopAria', <Square size={14} strokeWidth={2} />, () => garageAction.stop(entity))}
            {iconButton('devices.row.closeAria', <ChevronDown size={18} strokeWidth={2} />, () => garageAction.request('close', [entity]), !c.canClose)}
          </div>
        );
      case 'cover':
        return (
          <div className="device-transport">
            {iconButton('devices.row.openAria', <ChevronUp size={18} strokeWidth={2} />, () => run('open_cover'))}
            {iconButton('devices.row.stopAria', <Square size={14} strokeWidth={2} />, () => run('stop_cover'))}
            {iconButton('devices.row.closeAria', <ChevronDown size={18} strokeWidth={2} />, () => run('close_cover'))}
          </div>
        );
      case 'media':
        return (
          <div className="device-transport">
            {iconButton('devices.row.previousAria', <SkipBack size={18} strokeWidth={2} />, () => run('media_previous_track'))}
            {c.playing
              ? iconButton('devices.row.pauseAria', <Pause size={18} strokeWidth={2} />, () => run('media_pause'))
              : iconButton('devices.row.playAria', <Play size={18} strokeWidth={2} />, () => run('media_play'))}
            {iconButton('devices.row.nextAria', <SkipForward size={18} strokeWidth={2} />, () => run('media_next_track'))}
          </div>
        );
      case 'vacuum':
        return (
          <div className="device-transport">
            {c.cleaning
              ? iconButton('devices.row.pauseAria', <Pause size={18} strokeWidth={2} />, () => run('pause'))
              : iconButton('devices.row.startAria', <Play size={18} strokeWidth={2} />, () => run('start'))}
            {iconButton('devices.row.returnToDockAria', <House size={18} strokeWidth={2} />, () => run('return_to_base'))}
          </div>
        );
      case 'choice':
        // the words are the integration's own
        return (
          <div className="device-row-select">
            <select value={c.current} aria-label={name} onChange={(e) => run('select_option', { option: e.target.value })}>
              {c.options.map((o) => <option key={o} value={o}>{o === 'unknown' ? stateText : o}</option>)}
            </select>
            <ChevronsUpDown size={14} strokeWidth={2} className="device-row-select__chevron" aria-hidden="true" />
          </div>
        );
      case 'press':
        return action(t('devices.row.pressLabel'), () => run('press'));
      case 'activate':
        return action(t('devices.row.activateLabel'), () => run('turn_on'));
      case 'run':
        return action(t('devices.row.runLabel'), () => run('turn_on'));
      case 'state':
        return null;
    }
  };

  const shown = control();
  return (
    <li className="device-entity-row" data-id={entity.entity_id}>
      <button type="button" className="device-entity-row__open" onClick={() => openEntityDetail(entity.entity_id)}>
        <span className="device-entity-row__name">{name}</span>
        {!shown && (
          <>
            <span className="device-entity-row__value">{stateText}</span>
            <ChevronRight className="device-entity-row__chevron" size={16} strokeWidth={2.25} aria-hidden="true" />
          </>
        )}
      </button>
      {shown}
      {lockAction.dialog}
      {garageAction.dialog}
    </li>
  );
}

interface StepperProps {
  name: string;
  reported: number;
  min: number;
  max: number;
  text: (value: number) => string;
  next: (from: number, dir: 1 | -1) => number;
  send: (value: number) => Promise<unknown>;
}

function Stepper({ name, reported, min, max, text, next, send }: StepperProps) {
  const t = useT();
  const { shown, step } = usePendingValue(reported);
  const button = (dir: 1 | -1, icon: ReactNode) => (
    <button
      type="button"
      className="device-icon-btn"
      aria-label={`${t(dir > 0 ? 'devices.row.increaseAria' : 'devices.row.decreaseAria')}: ${name}`}
      disabled={dir > 0 ? shown >= max : shown <= min}
      onClick={() => step((from) => next(from, dir), send)}
    >
      {icon}
    </button>
  );
  return (
    <div className="device-stepper">
      {button(-1, <Minus size={18} strokeWidth={2} />)}
      <span className="device-stepper__value" aria-live="polite">{text(shown)}</span>
      {button(1, <Plus size={18} strokeWidth={2} />)}
    </div>
  );
}

interface DeviceEditRowProps {
  name: string;
  favorite: boolean;
  hidden: boolean;
  onFavorite: () => void;
  onHide: () => void;
}

/** While the window is edited: the star and the eye instead of the controls. */
export function DeviceEditRow({ name, favorite, hidden, onFavorite, onHide }: DeviceEditRowProps) {
  const t = useT();
  return (
    <li className="device-entity-row" data-hidden={hidden || undefined}>
      <span className="device-entity-row__name">{name}</span>
      <span className="device-entity-row__edit">
        <button type="button" className="device-edit-btn" data-kind="favorite" aria-pressed={favorite}
          aria-label={t(favorite ? 'devices.row.unfavoriteLabel' : 'devices.row.favoriteLabel', { name })} onClick={onFavorite}>
          <Star size={18} strokeWidth={2} fill={favorite ? 'currentColor' : 'none'} />
        </button>
        <button type="button" className="device-edit-btn" data-kind="hide" aria-pressed={hidden}
          aria-label={t(hidden ? 'devices.row.showLabel' : 'devices.row.hideLabel', { name })} onClick={onHide}>
          {hidden ? <EyeOff size={18} strokeWidth={2} /> : <Eye size={18} strokeWidth={2} />}
        </button>
      </span>
    </li>
  );
}
