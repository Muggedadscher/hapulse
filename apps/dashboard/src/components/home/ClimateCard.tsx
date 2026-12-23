/**
 * ClimateCard — per-room climate overview with selectable room controls.
 */
import React, { useCallback, useState } from 'react';
import { Thermometer, ChevronRight } from 'lucide-react';
import { Card } from '../ui/Card';
import type { HassEntityMap, HassEntity, Room } from '@hapulse/core';
import { useT } from '../../i18n/useT'; // [fork] useLocale
import { useEntityName } from '../../lib/entityName'; // [fork]
import { roomTemperature } from '@hapulse/core'; // [fork]
import { useRoomTemperatureSources } from '../../lib/roomTemperatureSource'; // [fork]
import './ClimateCard.css';
import { climateSetpoint } from './climateLogic'; // [fork]
import { useClimateStepper } from './useClimateStepper'; // [fork] sends set_temperature (upstream's callService import dropped)
import { GlasClimateBody } from '../glas/home/GlasClimateBody'; // [fork]
import { useTemperatureUnit } from '../../ha/temperatureUnit'; // [fork]
import { HumidifierRows, roomHumidifiers } from './HumidifierRows'; // [fork] the rooms' dehumidifiers below the thermostats

interface ClimateCardProps {
  entities: HassEntityMap;
  rooms: Room[];
  onSeeAll?: (() => void) | undefined;
}

type HvacKey = 'heating' | 'cooling' | 'auto' | 'off';

interface ClimateRoomEntry {
  name: string;
  entity: HassEntity;
  currentTemp: number | null;
  currentUnit: string | null; // [fork] the room sensor's unit; null = the thermostat's reading, in HA's unit
}

/** Map hvac_action → colour key; fall back to mode when idle/unknown */
function hvacColorKey(entity: HassEntity): HvacKey {
  const action = entity.attributes.hvac_action as string | undefined;
  if (action === 'heating') return 'heating';
  if (action === 'cooling') return 'cooling';
  const mode = entity.state;
  if (mode === 'auto' || mode === 'heat_cool') return 'auto';
  return 'off';
}

/** Aggregate colour for the header chip across all climate rooms */
function chipColorKey(entries: ClimateRoomEntry[]): HvacKey {
  const keys = entries.map((r) => hvacColorKey(r.entity));
  if (keys.some((k) => k === 'heating')) return 'heating';
  if (keys.some((k) => k === 'cooling')) return 'cooling';
  if (keys.filter((k) => k === 'auto').length > keys.length / 2) return 'auto';
  return 'off';
}

// ── ClimateCard ───────────────────────────────────────────────────────────────

export function ClimateCard({ entities, rooms, onSeeAll }: ClimateCardProps) {
  const nameOf = useEntityName(); // [fork]
  const t = useT();
  const temperatureUnit = useTemperatureUnit(); // [fork] HA's unit (was guessed from max_temp)
  const temperatureSources = useRoomTemperatureSources(); // [fork] the rooms' chosen temperature sources
  const [selectedRoomName, setSelectedRoomName] = useState<string | null>(null);

  // Build list of rooms that have at least one climate entity
  const climateRooms: ClimateRoomEntry[] = rooms.flatMap((room) => {
    const climateIds = room.domains['climate'] ?? [];
    if (climateIds.length === 0) return [];
    const entity = entities[climateIds[0]!];
    if (!entity) return [];

    // [fork] The room's temperature (core roomTemperature): the chosen source, else as upstream — the room's
    // temperature sensor, falling back to climate.current_temperature
    const roomTemp = roomTemperature(room, entities, temperatureSources[room.id]);
    const currentTemp: number | null = roomTemp?.value ?? null;
    const currentUnit: string | null = roomTemp?.unit ?? null; // [fork]

    return [{ name: room.name, entity, currentTemp, currentUnit }]; // [fork] currentUnit
  });

  // All hooks must run before any conditional return (Rules of Hooks). The
  // climate set can flip between empty and non-empty across renders — entities
  // momentarily flash to `unavailable` during an HA reconnect — so these
  // useCallbacks (and the values they close over) must be computed before the
  // early return below; otherwise the hook count changes between renders and
  // React throws error #310.
  const activeRoom =
    climateRooms.find((r) => r.name === selectedRoomName) ?? climateRooms[0];
  const activeEntity = activeRoom?.entity;

  // Temperatures
  // [fork] no invented 20° reading, no current temperature as a setpoint; step/min/max from the entity; quick
  // taps build on the value just sent until HA reports it (two taps = two steps, not the same value twice)
  const sp = climateSetpoint((activeEntity?.attributes ?? {}) as Record<string, unknown>, temperatureUnit); // [fork] unit
  // the value just sent shows at once and quick taps build on it (shared with the room hero card: useClimateStepper)
  const stepper = useClimateStepper();
  const setpointTemp = stepper.shownSetpoint(activeEntity?.entity_id, sp);

  const stepBy = useCallback((dir: 1 | -1) => {
    if (!activeEntity) return;
    stepper.step(activeEntity.entity_id, sp, dir);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [activeEntity, sp.value, sp.step, sp.min, sp.max]);
  const handleDown = useCallback(() => stepBy(-1), [stepBy]);
  const handleUp = useCallback(() => stepBy(1), [stepBy]);
  const humidifiers = roomHumidifiers(rooms, entities, nameOf); // [fork]

  // No climate entities found — show the card with a prompt to hide it
  if (climateRooms.length === 0 || !activeRoom || !activeEntity) {
    return (
      <Card className={`climate-card${humidifiers.length > 0 ? ' card--scroll-body' : ''}`}>{/* [fork] */}
        <div className="climate-card__header">
          <div className="climate-card__title-row">
            <span className="climate-card__icon-chip" aria-hidden="true">
              <Thermometer size={16} strokeWidth={1.75} />
            </span>
            <span className="climate-card__title">{t('home.climate.title')}</span>
          </div>
          {humidifiers.length > 0 && onSeeAll && ( // [fork] "Alle anzeigen" lists the dehumidifiers too
            <button className="climate-card__link" type="button" onClick={onSeeAll} aria-label={t('home.climate.seeAllAria')}>
              {t('home.climate.seeAll')}
              <ChevronRight size={14} strokeWidth={2} />
            </button>
          )}
        </div>
        {humidifiers.length > 0 ? ( // [fork] no thermostat, but dehumidifiers: just their rows
          <div className="card-scroll-body card-scroll-wrap">
            <HumidifierRows humidifiers={humidifiers} />
          </div>
        ) : (<>{/* [fork] */}
        <div className="climate-card__empty">
          <Thermometer size={28} strokeWidth={1.5} className="climate-card__empty-icon" />
          <p className="climate-card__empty-text">{t('home.climate.emptyTitle')}</p>
          <p className="climate-card__empty-sub">
            {t('home.climate.emptyDescription')}
          </p>
        </div>
        </>)}{/* [fork] */}
      </Card>
    );
  }

  const chipKey = chipColorKey(climateRooms);

  return (
    <Card className="climate-card card--scroll-body">{/* [fork] */}
      {/* Header */}
      <div className="climate-card__header">
        <div className="climate-card__title-row">
          <span className={`climate-card__icon-chip climate-card__icon-chip--${chipKey}`} aria-hidden="true">
            <Thermometer size={16} strokeWidth={1.75} />
          </span>
          <span className="climate-card__title">{t('home.climate.title')}</span>
        </div>
        {onSeeAll && (
          <button
            className="climate-card__link"
            type="button"
            onClick={onSeeAll}
            aria-label={t('home.climate.seeAllAria')}
          >
            {t('home.climate.seeAll')}
            <ChevronRight size={14} strokeWidth={2} />
          </button>
        )}
      </div>

      <div className="card-scroll-body card-scroll-wrap">
      {/* [fork] Glas: ring with the setpoint, the rooms as radios */}
      <GlasClimateBody
        room={activeRoom}
        rooms={climateRooms}
        onSelect={setSelectedRoomName}
        setpoint={setpointTemp}
        sp={sp}
        onDown={handleDown}
        onUp={handleUp}
      />
      <HumidifierRows humidifiers={humidifiers} />{/* [fork] */}
      </div>
    </Card>
  );
}
