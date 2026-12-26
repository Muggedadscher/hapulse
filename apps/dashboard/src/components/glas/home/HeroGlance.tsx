/**
 * [fork] HeroGlance — a room's temperature and humidity as capsules (docs/GLAS-DESIGN.md §7.8): in the overview's main
 * room (`short`: "21,4°") and under a room page's title. The values `roomSummary` shows (core `roomGlances`), each a
 * button that opens the detail of the entity it comes from. Looks in styles/glas/overview-controls.css.
 */

import { Droplets, Thermometer } from 'lucide-react';
import { formatNumber, roomGlances } from '@hapulse/core';
import type { HassEntityMap, Room } from '@hapulse/core';
import { useRoomTemperatureSources } from '../../../lib/roomTemperatureSource';
import { useUIStore } from '../../../stores/uiStore';
import { useLocale, useT } from '../../../i18n/useT';

interface HeroGlanceProps {
  room: Room;
  entities: HassEntityMap;
  /** Without the unit's letter. */
  short?: boolean | undefined;
}

export function HeroGlance({ room, entities, short = false }: HeroGlanceProps) {
  const t = useT();
  const locale = useLocale();
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  const temperatureSources = useRoomTemperatureSources(); // the room's chosen temperature source
  const glances = roomGlances(room, entities, temperatureSources[room.id]);
  if (glances.length === 0) return null;

  return (
    <div className="g-glance" role="group" aria-label={t('home.hero.conditionsAria')}>
      {glances.map((g) => {
        const text =
          g.kind === 'temperature'
            ? `${formatNumber(g.value, locale, { minDecimals: 1, maxDecimals: 1 })}${short || !g.unit ? '°' : ` ${g.unit}`}`
            : `${formatNumber(g.value, locale, { maxDecimals: 0 })} %`;
        const Icon = g.kind === 'temperature' ? Thermometer : Droplets;
        return (
          <button
            key={g.kind}
            type="button"
            className="g-glance__chip"
            aria-haspopup="dialog"
            aria-label={t(g.kind === 'temperature' ? 'glas.hero.temperatureAria' : 'glas.hero.humidityAria', { value: text })}
            onClick={() => openEntityDetail(g.entityId)}
          >
            <Icon size={15} strokeWidth={2} aria-hidden="true" />
            {text}
          </button>
        );
      })}
    </div>
  );
}
