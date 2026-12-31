/**
 * [fork] A room and its scenes, as in the native app (`ScenesRoomSection`): the heading opens the room, below it the
 * scenes' tiles on the page itself. The scenes without a room stand under "Allgemein", which opens nothing.
 */

import React from 'react';
import { Link } from 'react-router';
import { ChevronRight, Sparkles } from 'lucide-react';
import type { HassEntity } from '@hapulse/core';
import { useT } from '../../i18n/useT';
import { Card } from '../ui/Card';
import { RoomDisplayIcon } from '../ui/RoomDisplayIcon';
import { SceneTile } from './SceneTile';
import '../../components/home/ScenesCard.css';
import './SceneRoomCard.css';

export interface SceneItem {
  scene: HassEntity;
  /** the name next to the room, without the room's name */
  name: string;
  /** the room's name; null without a room */
  room: string | null;
  /** the position in the room, which colours the plain sparkles */
  index: number;
}

interface SceneRoomCardProps {
  roomName: string;
  /** Resolved lucide icon name (fallback when no usable HA mdi: icon); null for the scenes without a room. */
  roomIcon: string | null;
  /** Raw HA icon string for the room, e.g. "mdi:sofa". */
  roomHaIcon?: string | null | undefined;
  /** The room's page; null when there is none to open. */
  to: string | null;
  items: SceneItem[];
  active: ReadonlySet<string>;
  /** Tiles side by side where the page has columns that end on one line. */
  tiles?: number | undefined;
}

export function SceneRoomCard({ roomName, roomIcon, roomHaIcon, to, items, active, tiles }: SceneRoomCardProps) {
  const t = useT();
  const title = (
    <>
      <span className="scene-room-card__icon-chip" aria-hidden="true">
        {roomIcon ? (
          <RoomDisplayIcon roomIcon={roomHaIcon} iconName={roomIcon} isStatus={false} size={14} />
        ) : (
          <Sparkles size={14} strokeWidth={2} />
        )}
      </span>
      <span className="scene-room-card__title">{roomName}</span>
    </>
  );
  return (
    <Card className="scene-room-card">
      <div className="scene-room-card__header" data-level="area" data-level-more={12}>
        {to ? (
          <Link className="scene-room-card__title-row g-scene-room__link" to={to}>
            {title}
            <ChevronRight className="g-scene-room__chevron" size={16} strokeWidth={2.5} aria-hidden="true" />
          </Link>
        ) : (
          <div className="scene-room-card__title-row">{title}</div>
        )}
        <span className="scene-room-card__count" aria-label={t('scenes.room.countAria', { count: items.length })}>
          {items.length}
        </span>
      </div>

      <div className="scene-room-card__grid" data-tiles={tiles}>
        {items.map(({ scene, name, index }) => (
          <SceneTile
            key={scene.entity_id}
            scene={scene}
            name={name}
            index={index}
            isActive={active.has(scene.entity_id)}
            label={t('scenes.room.activateAria', { name })}
          />
        ))}
      </div>
    </Card>
  );
}
