/**
 * [fork] A thermostat or humidifier of the room page (the native app's `ClimateTile`): a wide tile with what it does now
 * and what it measures, and − / + for its target. A tap beside them opens the detail with the modes; without a single
 * target (off, a range of two) the buttons are gone. Looks in styles/glas/room.css.
 */

import { Minus, Plus } from 'lucide-react';
import { climateTone, contactStatus, currentHumidity, domainOf, formatNumber, humidifierTone, humiditySetpoint, stepHumidity } from '@hapulse/core';
import type { ReactNode } from 'react';
import type { HassEntity } from '@hapulse/core';
import { callService } from '../../../ha/service';
import { useTemperatureUnit } from '../../../ha/temperatureUnit';
import { useLocale, useStateLabel, useT } from '../../../i18n/useT';
import { useUIStore } from '../../../stores/uiStore';
import { climateSetpoint, stepSetpoint } from '../../home/climateLogic';
import { DomainIcon } from '../../settings/DomainIcon';
import { GlasMenuTarget } from '../GlasMenuTarget';
import { useTarget } from './useTarget';

const num = (v: unknown): number | null => (typeof v === 'number' && Number.isFinite(v) ? v : null);

/** What differs between the two: the target's rules and words, the measured value, the colour. */
function useKind(entity: HassEntity) {
  const t = useT();
  const locale = useLocale();
  const unit = useTemperatureUnit();
  const id = { entity_id: entity.entity_id };
  const attrs = entity.attributes as Record<string, unknown>;
  const reachable = contactStatus(entity.state) !== 'unavailable';
  if (domainOf(entity.entity_id) === 'humidifier') {
    const sp = humiditySetpoint(attrs);
    const percent = (v: number) => `${formatNumber(v, locale)} %`;
    const current = currentHumidity(entity);
    return {
      action: 'action',
      chip: reachable && humidifierTone(entity) === 'active' ? 'lit-blue' : undefined,
      current: current === null ? null : percent(current),
      target: entity.state === 'on' && sp.min < sp.max ? sp.value : null,
      text: percent,
      next: (from: number, dir: 1 | -1) => stepHumidity(from, dir, sp),
      send: (humidity: number) => callService('humidifier', 'set_humidity', { humidity }, id),
      lower: t('cards.humidifier.decreaseAria'),
      raise: t('cards.humidifier.increaseAria'),
    };
  }
  const sp = climateSetpoint(attrs, unit);
  const current = num(attrs['current_temperature']);
  const tone = reachable && entity.state !== 'off' ? climateTone(entity) : 'idle';
  return {
    action: 'hvac_action',
    chip: tone === 'heat' ? 'lit-orange' : tone === 'cool' ? 'lit-blue' : undefined,
    current: current === null ? null : `${formatNumber(current, locale, { minDecimals: 1, maxDecimals: 1 })} ${unit ?? '°'}`,
    target: reachable && entity.state !== 'off' && sp.min < sp.max ? sp.value : null,
    text: (v: number) => `${formatNumber(v, locale, { minDecimals: sp.decimals, maxDecimals: 1 })}°`,
    next: (from: number, dir: 1 | -1) => stepSetpoint(from, dir, sp),
    send: (temperature: number) => callService('climate', 'set_temperature', { temperature }, id),
    lower: t('cards.climate.decreaseAria'),
    raise: t('cards.climate.increaseAria'),
  };
}

interface RoomClimateTileProps {
  entity: HassEntity;
  name: string;
  /** What is measured, where the room has its own source (the climate window). */
  current?: string | undefined;
  /** In a window: no context menu, and room for a foot below the tile's line (the room's heating plan). */
  foot?: ReactNode;
}

export function RoomClimateTile({ entity, name, current, foot }: RoomClimateTileProps) {
  const t = useT();
  const sl = useStateLabel();
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  const id = entity.entity_id;
  const domain = domainOf(id);
  const kind = useKind(entity);
  const target = useTarget(kind.target, kind.next, kind.send);
  const deviceClass = entity.attributes['device_class'] as string | undefined;
  const action = entity.attributes[kind.action];
  const doing =
    entity.state !== 'unavailable' && typeof action === 'string'
      ? sl(domain, action, { attribute: kind.action, deviceClass })
      : sl(domain, entity.state, { deviceClass });

  const tile = (
    <div className="g-rtile g-rtile--wide" data-entity={id} data-chip={kind.chip} data-dim={entity.state === 'unavailable' || undefined}>
      <button type="button" className="g-rtile__open" aria-haspopup="dialog" onClick={() => openEntityDetail(id)}>
        <span className="g-device__circle" aria-hidden="true">
          <DomainIcon entity={entity} size={20} />
        </span>
        <span className="g-device__text">
          <span className="g-device__name">{name}</span>
          <span className="g-device__state">{[doing, current ?? kind.current].filter(Boolean).join(' · ')}</span>
        </span>
      </button>
      {target.shown !== null && (
        <div className="g-rtile__step" role="group" aria-label={`${name}, ${t('cards.climate.target')}`}>
          <button type="button" aria-label={kind.lower} disabled={target.peek(-1) === target.shown} onClick={() => target.step(-1)}>
            <Minus size={18} strokeWidth={2} aria-hidden="true" />
          </button>
          <output>{kind.text(target.shown)}</output>
          <button type="button" aria-label={kind.raise} disabled={target.peek(1) === target.shown} onClick={() => target.step(1)}>
            <Plus size={18} strokeWidth={2} aria-hidden="true" />
          </button>
        </div>
      )}
    </div>
  );
  if (foot === undefined) return <GlasMenuTarget entityId={id} name={name}>{tile}</GlasMenuTarget>;
  return <div className="g-win-tile">{tile}{foot}</div>;
}
