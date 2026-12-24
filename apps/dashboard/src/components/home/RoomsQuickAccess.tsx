/**
 * RoomsQuickAccess — [fork] the overview's rooms as in the native app: each room a section with its devices as tiles
 * (`GlasRoomSection`), last the devices without a room.
 */
import React from 'react';
import { useNavigate } from 'react-router';
import { useShallow } from 'zustand/react/shallow';
import { roomSummary, stripRoomName, withRoomTemperature } from '@hapulse/core';
import type { HassEntityMap, OverviewDevices, Room } from '@hapulse/core';
import { useT } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName';
import { roomDisplayIcon } from '../../lib/roomIcon';
import { useRoomTemperatureSources } from '../../lib/roomTemperatureSource';
import { useSettingsStore } from '../../stores/settingsStore';
import { GlasDeviceItem } from '../glas/home/GlasDeviceItem';
import { GlasRoomSection } from '../glas/home/GlasRoomSection';
import './RoomsQuickAccess.css';

interface RoomsQuickAccessProps {
  rooms: Room[];
  devices: OverviewDevices;
  entities: HassEntityMap;
}

export function RoomsQuickAccess({ rooms, devices, entities }: RoomsQuickAccessProps) {
  const navigate = useNavigate();
  const t = useT();
  const nameOf = useEntityName();
  const { hiddenEntities, entityOverrides } = useSettingsStore(
    useShallow((s) => ({ hiddenEntities: s.customization.hiddenEntities, entityOverrides: s.customization.entityOverrides })),
  );
  const temperatureSources = useRoomTemperatureSources();

  const tiles = (ids: readonly string[], room?: Room) => (
    <ul className="g-tiles">
      {ids.map((id) => {
        const e = entities[id];
        if (!e) return null;
        const fullName = nameOf(e, id.split('.')[1]).replace(/_/g, ' ');
        // a name the user gave stays as it is
        const name = room && !entityOverrides[id]?.name ? stripRoomName(fullName, room.name) : fullName;
        return <GlasDeviceItem key={id} entity={e} name={name} fullName={fullName} roomName={room?.name} />;
      })}
    </ul>
  );

  return (
    <div className="rooms-quick-section card--scroll-body">
      <div className="rooms-quick-list card-scroll-body">
        {rooms.map((room) => {
          const summary = withRoomTemperature(roomSummary(room, entities), room, entities, temperatureSources[room.id]);
          const lights = (room.domains['light'] ?? []).filter((id) => !hiddenEntities.includes(id));
          const ids = devices.byRoom.get(room.id);
          return (
            <GlasRoomSection
              key={room.id}
              room={room}
              {...roomDisplayIcon(room, entities, hiddenEntities)}
              temperature={summary.temperature}
              humidity={summary.humidity}
              lights={lights.length}
              lightsOn={lights.filter((id) => entities[id]?.state === 'on').length}
              onOpen={() => void navigate(`/room/${room.id}`)}
            >
              {ids && tiles(ids, room)}
            </GlasRoomSection>
          );
        })}
        {devices.rest.length > 0 && (
          <section className="g-room">
            <h2 className="g-room__heading g-room__heading--rest">{t('room.section.label.misc')}</h2>
            {tiles(devices.rest)}
          </section>
        )}
      </div>
    </div>
  );
}
