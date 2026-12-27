/**
 * [fork] The overview's "Climate" as in the native app (`ClimateOverviewCard`, GLAS-DESIGN §7.11): the chosen room's
 * target as a ring to drag, with − and + beside it, the rooms as a strip, and the rooms' (de)humidifiers. The title
 * opens the climate window.
 */
import { useState } from 'react';
import { Flame, Minus, Plus, Snowflake, Thermometer } from 'lucide-react';
import { climateTone, formatNumber, setpointRing } from '@hapulse/core';
import type { HassEntity, HassEntityMap, Room } from '@hapulse/core';
import { Card } from '../ui/Card';
import { HomeCardHead } from '../glas/home/HomeCardHead';
import { RoomStrip } from '../glas/home/RoomStrip';
import { SetpointDial } from '../glas/home/SetpointDial';
import { useTarget } from '../glas/room/useTarget';
import { callService } from '../../ha/service';
import { useTemperatureUnit } from '../../ha/temperatureUnit';
import { useLocale, useStateLabel, useT } from '../../i18n/useT';
import { climateRooms } from '../../lib/climateRooms';
import type { ClimateRoom } from '../../lib/climateRooms';
import { useEntityName } from '../../lib/entityName';
import { useRoomTemperatureSources } from '../../lib/roomTemperatureSource';
import { HumidifierRows, roomHumidifiers } from './HumidifierRows';
import { climateSetpoint, stepSetpoint } from './climateLogic';
import './ClimateCard.css';

interface ClimateCardProps {
  entities: HassEntityMap;
  rooms: Room[];
  onSeeAll?: (() => void) | undefined;
}

/** What a thermostat does now: heating, cooling, or neither. */
function useClimateLook() {
  const sl = useStateLabel();
  const t = useT();
  return (e: HassEntity) => {
    const works = e.state !== 'off' && e.state !== 'unavailable' ? climateTone(e) : 'idle';
    const action = e.attributes['hvac_action'];
    return {
      tone: works === 'heat' || works === 'cool' ? works : undefined,
      action:
        e.state === 'unavailable' ? t('energy.battery.unavailable')
        : typeof action === 'string' && e.state !== 'off' && works !== 'auto' ? sl('climate', action, { attribute: 'hvac_action' })
        : sl('climate', e.state),
    };
  };
}

export function ClimateCard({ entities, rooms, onSeeAll }: ClimateCardProps) {
  const nameOf = useEntityName();
  const t = useT();
  const locale = useLocale();
  const look = useClimateLook();
  const sources = useRoomTemperatureSources();
  const [chosen, setChosen] = useState<string | null>(null);

  const list = climateRooms(rooms, entities, sources);
  const room = list.find((r) => r.id === chosen) ?? list[0];
  const humidifiers = roomHumidifiers(rooms, entities, nameOf);

  if (!room && humidifiers.length === 0) {
    return (
      <Card className="climate-card">
        <HomeCardHead title={t('home.climate.title')} onOpen={onSeeAll} dialog />
        <div className="climate-card__empty">
          <Thermometer size={28} strokeWidth={1.5} className="climate-card__empty-icon" />
          <p className="climate-card__empty-text">{t('home.climate.emptyTitle')}</p>
          <p className="climate-card__empty-sub">{t('home.climate.emptyDescription')}</p>
        </div>
      </Card>
    );
  }

  return (
    <Card className="climate-card card--scroll-body">
      <HomeCardHead title={t('home.climate.title')} onOpen={onSeeAll} dialog />
      <div className="card-scroll-body card-scroll-wrap">
        {room && <ClimateControl key={room.entity.entity_id} room={room} />}
        {room && list.length > 1 && (
          <RoomStrip
            label={t('glas.climate.pickAria')}
            selected={room.id}
            onPick={setChosen}
            chips={list.map((r) => {
              const { tone, action } = look(r.entity);
              const Icon = tone === 'cool' ? Snowflake : Flame;
              return {
                id: r.id,
                face: (
                  <span className="g-strip__text">
                    <span className="g-strip__name">{r.name}</span>
                    <span className="g-strip__value">
                      {tone && <Icon className="g-strip__tone" data-tone={tone} size={13} strokeWidth={2} role="img" aria-label={action} />}
                      {r.currentTemp === null ? '–' : `${formatNumber(r.currentTemp, locale, { minDecimals: 1, maxDecimals: 1 })}°`}
                    </span>
                  </span>
                ),
              };
            })}
          />
        )}
        <HumidifierRows humidifiers={humidifiers} below={room !== undefined} />
      </div>
    </Card>
  );
}

/** A room's thermostat: the ring, what it does now, and − +. A dragged value is sent when the finger lifts. */
function ClimateControl({ room }: { room: ClimateRoom }) {
  const t = useT();
  const locale = useLocale();
  const unit = useTemperatureUnit();
  const { tone, action } = useClimateLook()(room.entity);
  const e = room.entity;
  const sp = climateSetpoint(e.attributes as Record<string, unknown>, unit);
  const gone = e.state === 'unavailable';
  const target = useTarget(
    gone ? null : sp.value,
    (from, dir) => stepSetpoint(from, dir, sp),
    (temperature) => callService('climate', 'set_temperature', { temperature }, { entity_id: e.entity_id }),
  );
  const [dragged, setDragged] = useState<number | null>(null);
  const shown = dragged ?? target.shown;
  const adjustable = !gone && e.state !== 'off' && sp.value !== null && sp.min < sp.max;
  const text = shown === null ? '–' : `${formatNumber(shown, locale, { minDecimals: sp.decimals, maxDecimals: 1 })}°`;
  const Icon = tone === 'cool' ? Snowflake : Flame;
  const step = (dir: 1 | -1) => (
    <button
      type="button"
      className="g-round"
      disabled={!adjustable || target.peek(dir) === target.shown}
      onClick={() => target.step(dir)}
      aria-label={t(dir > 0 ? 'home.climate.raiseAria' : 'home.climate.lowerAria')}
    >
      {dir > 0 ? <Plus size={20} strokeWidth={2} aria-hidden="true" /> : <Minus size={20} strokeWidth={2} aria-hidden="true" />}
    </button>
  );

  return (
    <div className="g-octl g-octl--climate" data-tone={tone}>
      <SetpointDial
        ring={setpointRing(sp.fahrenheit)}
        sp={sp}
        adjustable={adjustable}
        value={shown}
        current={room.currentTemp}
        dragging={dragged !== null}
        text={text}
        caption={t('glas.climate.target')}
        label={t('glas.climate.stepAria', { room: room.name })}
        onChange={setDragged}
        onCommit={(v) => {
          setDragged(null);
          target.set(v);
        }}
        onCancel={() => setDragged(null)}
        onStep={target.step}
      />
      <div className="g-octl__side">
        <span className="g-octl__name">{room.name}</span>
        {room.currentTemp !== null && (
          <span className="g-octl__now">
            {t('cards.climate.current')} {formatNumber(room.currentTemp, locale, { minDecimals: 1, maxDecimals: 1 })}
            {room.currentUnit ?? unit ? ` ${room.currentUnit ?? unit}` : '°'}
          </span>
        )}
        <span className="g-octl__action">
          {tone && <Icon size={15} strokeWidth={2} aria-hidden="true" />}
          {action}
        </span>
        <div className="g-round-row" role="group" aria-label={t('glas.climate.stepAria', { room: room.name })}>
          {step(-1)}
          {step(1)}
        </div>
      </div>
    </div>
  );
}
