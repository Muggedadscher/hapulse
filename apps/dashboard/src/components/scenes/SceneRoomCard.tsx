import React from 'react';
import { useT } from '../../i18n/useT';
import { Card } from '../ui/Card';
import { RoomDisplayIcon } from '../ui/RoomDisplayIcon';
import { callService } from '../../ha/service';
import { SceneIcon } from './SceneIcon'; // [fork]
import { sceneTone } from '@hapulse/core'; // [fork]
import { useEntityName } from '../../lib/entityName'; // [fork]
import type { HassEntity } from '@hapulse/core';
import '../../components/home/ScenesCard.css';
import './SceneRoomCard.css';

interface SceneRoomCardProps {
  roomName: string;
  /** Resolved lucide icon name (fallback when no usable HA mdi: icon). */
  roomIcon: string;
  /** Raw HA icon string for the room, e.g. "mdi:sofa" (null for synthetic rooms). */
  roomHaIcon?: string | null | undefined;
  scenes: HassEntity[];
}

function sceneName(e: HassEntity): string {
  return (
    (e.attributes.friendly_name as string | undefined) ??
    e.entity_id.split('.')[1]!.replace(/_/g, ' ')
  );
}

export function SceneRoomCard({ roomName, roomIcon, roomHaIcon, scenes }: SceneRoomCardProps) {
  const t = useT();
  const nameOf = useEntityName(); // [fork]
  return (
    <Card className="scene-room-card">
      <div className="scene-room-card__header">
        <div className="scene-room-card__title-row">
          <span className="scene-room-card__icon-chip" aria-hidden="true">
            <RoomDisplayIcon
              roomIcon={roomHaIcon}
              iconName={roomIcon}
              isStatus={false}
              size={14}
            />
          </span>
          <span className="scene-room-card__title">{roomName}</span>
        </div>
        <span
          className="scene-room-card__count"
          aria-label={t('scenes.room.countAria', { count: scenes.length })}
        >
          {scenes.length}
        </span>
      </div>

      <div className="scene-room-card__grid">
        {scenes.map((entity, idx) => {
          const haName  = sceneName(entity); // [fork] picks the icon
          const name    = nameOf(entity, haName); // [fork]
          return (
            <button
              key={entity.entity_id}
              type="button"
              className="scene-tile scene-tile--compact"
              onClick={() => void callService('scene', 'turn_on', {}, { entity_id: entity.entity_id })}
              aria-label={t('scenes.room.activateAria', { name })}
              data-tone={sceneTone(haName, idx) /* [fork] the overview's look (K88) */}
            >
              <span className="scene-tile__icon" aria-hidden="true">{/* [fork] Glas: colours by CSS */}
                <SceneIcon name={haName} size={16} />
              </span>
              <span className="scene-tile__name">{name}</span>
            </button>
          );
        })}
      </div>
    </Card>
  );
}
