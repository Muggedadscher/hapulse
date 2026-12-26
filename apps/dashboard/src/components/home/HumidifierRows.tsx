/**
 * [fork] The dehumidifiers (and humidifiers) of the rooms under the overview's climate card: a short heading
 * „Luftfeuchte“, then a row per device with its name, what it does in HA's own words („Entfeuchtung“, „Leerlauf“,
 * „Aus“; core humidifier.ts) and the current humidity, as in the native app (`HumidifierLine`). A row is named after its room, like the thermostats above
 * („Bad“, not „Luftentfeuchter Bad“); a room with more than one device names them by their own names. A tap opens the device's detail, whose control is the
 * HumidifierCard (target −/+, On/Off). Only devices with a room (HA area or the device's area), like the thermostats.
 * Looks in styles/glas/humidifier.css.
 */

import React from 'react';
import { ChevronRight, Droplets } from 'lucide-react';
import { currentHumidity, humidifierTone } from '@hapulse/core';
import type { HassEntity, HassEntityMap, Room } from '@hapulse/core';
import { useLocale, useStateLabel, useT } from '../../i18n/useT';
import { useUIStore } from '../../stores/uiStore';
import type { EntityNamer } from '../../lib/entityName';

export interface RoomHumidifier {
  entity: HassEntity;
  /** the room's name, or the device's own when its room has more than one */
  name: string;
}

/** The rooms' humidifier entities, in room order. */
export function roomHumidifiers(rooms: readonly Room[], entities: HassEntityMap, nameOf: EntityNamer): RoomHumidifier[] {
  const seen = new Set<string>();
  const out: RoomHumidifier[] = [];
  for (const room of rooms) {
    const found = (room.domains['humidifier'] ?? [])
      .map((id) => entities[id])
      .filter((e): e is HassEntity => !!e && !seen.has(e.entity_id));
    for (const entity of found) {
      seen.add(entity.entity_id);
      out.push({ entity, name: found.length === 1 ? room.name : nameOf(entity) });
    }
  }
  return out;
}

interface HumidifierRowsProps {
  humidifiers: readonly RoomHumidifier[];
  /** Something stands above them in the card: a line between. */
  below?: boolean | undefined;
  /** The window has its own heading. */
  bare?: boolean | undefined;
}

export function HumidifierRows({ humidifiers, below = false, bare = false }: HumidifierRowsProps) {
  const t = useT();
  const sl = useStateLabel();
  const locale = useLocale();
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  if (humidifiers.length === 0) return null;

  const pct = (v: number | null) =>
    v == null ? '—' : new Intl.NumberFormat(locale, { style: 'percent', maximumFractionDigits: 1 }).format(v / 100);

  const rows = humidifiers.map(({ entity, name }) => {
    const deviceClass = typeof entity.attributes['device_class'] === 'string' ? (entity.attributes['device_class'] as string) : undefined;
    const action = typeof entity.attributes['action'] === 'string' ? (entity.attributes['action'] as string) : undefined;
    const label = action
      ? sl('humidifier', action, { attribute: 'action', deviceClass })
      : sl('humidifier', entity.state, { deviceClass });
    return { id: entity.entity_id, name, label, tone: humidifierTone(entity), value: pct(currentHumidity(entity)) };
  });

  const title = t('home.climate.humidity');

  return (
    <div className="g-humid" data-below={below || undefined}>
      {!bare && <h3 className="g-humid__title">{title}</h3>}
      <div role="list" aria-label={title}>
        {rows.map((r) => (
          <div key={r.id} role="listitem" className="g-humid__item">
            <button type="button" className="g-humid__row" aria-haspopup="dialog" onClick={() => openEntityDetail(r.id)}>
              <Droplets className="g-humid__icon" size={20} strokeWidth={1.75} aria-hidden="true" />
              <span className="g-humid__line">
                <span className="g-humid__name">{r.name}</span>
                <span className="g-humid__state" data-tone={r.tone}>{r.label}</span>
                <span className="g-humid__value">{r.value}</span>
              </span>
              <ChevronRight className="g-humid__chev" size={16} strokeWidth={2.25} aria-hidden="true" />
            </button>
          </div>
        ))}
      </div>
    </div>
  );
}
