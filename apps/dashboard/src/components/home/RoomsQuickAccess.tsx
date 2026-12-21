/**
 * RoomsQuickAccess — grid of horizontal room summary cards.
 */
import React from 'react';
import { useNavigate } from 'react-router';
import { useShallow } from 'zustand/react/shallow';
import { LayoutGrid } from 'lucide-react'; // [fork] Glas title (docs/glas/PLAN-ETAPPE-4.md K83)
import { roomSummary, withRoomTemperature } from '@hapulse/core'; // [fork] withRoomTemperature
import { useRoomTemperatureSources } from '../../lib/roomTemperatureSource'; // [fork]
import type { Room, HassEntityMap } from '@hapulse/core';
import { roomDisplayIcon } from '../../lib/roomIcon';
import { SectionLabel } from '../ui/SectionLabel';
import { useSettingsStore } from '../../stores/settingsStore';
import { useT } from '../../i18n/useT';
import { GlasRoomTile } from '../glas/home/GlasRoomTile'; // [fork]
import './RoomsQuickAccess.css';

interface RoomsQuickAccessProps {
  rooms: Room[];
  entities: HassEntityMap;
}

export function RoomsQuickAccess({ rooms, entities }: RoomsQuickAccessProps) {
  const navigate = useNavigate();
  const t = useT();
  const hiddenEntities = useSettingsStore(
    useShallow((s) => s.customization.hiddenEntities)
  );

  const temperatureSources = useRoomTemperatureSources(); // [fork]

  if (rooms.length === 0) return null;

  return (
    <section className="rooms-quick-section">
      <SectionLabel style={{ marginBottom: 0 }}><LayoutGrid className="g-rooms__icon" size={18} strokeWidth={2} aria-hidden="true" />{t('home.roomsQuickAccess.sectionLabel')}</SectionLabel>{/* [fork] Glas: symbol */}
      <div className="rooms-quick-strip" role="list" aria-label={t('home.roomsQuickAccess.listAria')}>
        {rooms.map((room) => {
          const summary = withRoomTemperature(roomSummary(room, entities), room, entities, temperatureSources[room.id]); // [fork] chosen source
          const { iconName, isStatus } = roomDisplayIcon(room, entities, hiddenEntities);

          // Lights: visible (non-hidden) entities only
          const visibleLightIds = (room.domains['light'] ?? []).filter(
            (id) => !hiddenEntities.includes(id)
          );
          const visibleLightsOn = visibleLightIds.filter(
            (id) => entities[id]?.state === 'on'
          ).length;

          const totalDevices = Object.values(room.domains).flat().length;

          // [fork] Glas tile (GLAS-DESIGN §7.17)
          return (
            <GlasRoomTile
              key={room.id}
              room={room}
              iconName={iconName}
              isStatus={isStatus}
              temperature={summary.temperature}
              humidity={summary.humidity}
              lights={visibleLightIds.length}
              lightsOn={visibleLightsOn}
              devices={totalDevices}
              onOpen={() => void navigate(`/room/${room.id}`)}
            />
          );
        })}
      </div>
    </section>
  );
}
