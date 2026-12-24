/**
 * DevicesCard — [fork] the favourites as in the native app: every starred device that answers, on or off, in the order
 * it was starred, as a tile (`GlasDeviceItem`) with its room's name in front. Without one the section is not shown;
 * in edit mode it says how to star a device.
 */
import React, { useMemo } from 'react';
import { Star } from 'lucide-react';
import { nameWithRoom, overviewFavorites } from '@hapulse/core';
import type { HassEntityMap, Room } from '@hapulse/core';
import { useT } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName';
import { useSettingsStore } from '../../stores/settingsStore';
import { GlasDeviceItem } from '../glas/home/GlasDeviceItem';
import { Card } from '../ui/Card';
import './DevicesCard.css';

interface DevicesCardProps {
  entities: HassEntityMap;
  rooms: Room[];
  favorites: string[];
}

export function DevicesCard({ entities, rooms, favorites }: DevicesCardProps) {
  const t = useT();
  const nameOf = useEntityName();
  const overrides = useSettingsStore((s) => s.customization.entityOverrides);
  const devices = overviewFavorites(entities, favorites);
  const roomNames = useMemo(() => new Map(rooms.flatMap((r) => r.entityIds.map((id) => [id, r.name] as const))), [rooms]);

  return (
    <Card className={`devices-card${devices.length > 0 ? ' devices-card--tiles card--scroll-body' : ''}`}>
      <div className="devices-card__header">
        <div className="devices-card__title-row">
          <span className="devices-card__icon-chip" aria-hidden="true">
            <Star size={16} strokeWidth={1.75} />
          </span>
          <span className="devices-card__title">{t('home.favorites.title')}</span>
        </div>
      </div>

      {devices.length === 0 ? (
        <div className="devices-card__empty">
          <Star size={28} strokeWidth={1.5} className="devices-card__empty-icon" />
          <p className="devices-card__empty-sub">{t('home.devices.emptyHintNoFavorites')}</p>
        </div>
      ) : (
        <ul className="g-tiles card-scroll-body" aria-label={t('home.favorites.listAria')}>
          {devices.map((e) => {
            const fullName = nameOf(e, e.entity_id.split('.')[1]).replace(/_/g, ' ');
            const roomName = roomNames.get(e.entity_id);
            // a name the user gave stays as it is
            const name = overrides[e.entity_id]?.name ? fullName : nameWithRoom(fullName, roomName);
            return <GlasDeviceItem key={e.entity_id} entity={e} name={name} fullName={fullName} roomName={roomName} />;
          })}
        </ul>
      )}
    </Card>
  );
}
