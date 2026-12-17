/**
 * BlindsCard — per-room blind/cover overview with selectable room controls.
 * Structure mirrors ClimateCard: controls for the selected room at top,
 * scrollable room list below.
 */
import React, { useState } from 'react';
import { ChevronRight, Blinds } from 'lucide-react'; // [fork] Blinds: Glas symbol
import { Card } from '../ui/Card';
import type { HassEntityMap, HassEntity, Room } from '@hapulse/core';
import { isGarageDoor } from '@hapulse/core'; // [fork]
import { useT } from '../../i18n/useT';
import { GlasBlindsBody } from '../glas/home/GlasBlindsBody'; // [fork]
import './BlindsCard.css';

interface BlindsCardProps {
  entities: HassEntityMap;
  rooms: Room[];
  onSeeAll?: (() => void) | undefined;
  /** [fork] Glas: a room's covers one by one (a tap on the blinds picture or the room's name). */
  onOpenRoom?: ((room: { name: string; entityIds: string[] }) => void) | undefined;
}

type BlindKey = 'open' | 'partial' | 'closed' | 'moving';

interface BlindRoomEntry {
  name: string;
  entities: HassEntity[];
  avgPosition: number; // 0–100
  anyMoving: boolean;
}

// HA position: 0 = closed, 100 = open.
// We invert so the display shows "% closed": 100 = fully closed, 0 = fully open.
function coverPosition(entity: HassEntity): number {
  const pos = entity.attributes.current_position;
  if (typeof pos === 'number') return 100 - pos;
  return entity.state === 'closed' ? 100 : 0;
}

function blindColorKey(avgPosition: number, anyMoving: boolean): BlindKey {
  if (anyMoving) return 'moving';
  if (avgPosition <= 20) return 'open';    // mostly open (blind raised)
  if (avgPosition >= 70) return 'closed';  // mostly closed (blind drawn)
  return 'partial';
}

/** Chip color based on all rooms' aggregate blind state */
function chipColorKey(entries: BlindRoomEntry[]): BlindKey {
  if (entries.some((r) => r.anyMoving)) return 'moving';
  const avg = entries.reduce((s, r) => s + r.avgPosition, 0) / entries.length;
  return blindColorKey(avg, false);
}

// ── Arc Gauge (position %) ────────────────────────────────────────────────────

// ── BlindsCard ────────────────────────────────────────────────────────────────

export function BlindsCard({ entities, rooms, onSeeAll, onOpenRoom }: BlindsCardProps) { // [fork] onOpenRoom
  const t = useT();
  // [fork] Glas: the blind symbol as everywhere else in the app (CoverCard, devices); "≡" read as a menu button
  const TitleIcon = Blinds;
  const [selectedRoomName, setSelectedRoomName] = useState<string | null>(null);

  const blindRooms: BlindRoomEntry[] = rooms.flatMap((room) => {
    const coverIds = room.domains['cover'] ?? [];
    if (coverIds.length === 0) return [];
    const roomEntities = coverIds
      .map((id) => entities[id])
      .filter((e): e is HassEntity => !!e && e.state !== 'unavailable' && !isGarageDoor(e)); // [fork] garage doors have their own views
    if (roomEntities.length === 0) return [];

    const avgPosition =
      roomEntities.reduce((s, e) => s + coverPosition(e), 0) / roomEntities.length;
    const anyMoving = roomEntities.some(
      (e) => e.state === 'opening' || e.state === 'closing'
    );

    return [{ name: room.name, entities: roomEntities, avgPosition, anyMoving }];
  });

  // All hooks must run before any conditional return (Rules of Hooks). The
  // cover set can transition between empty and non-empty across renders — e.g.
  // entities momentarily flash to `unavailable` during an HA reconnect — so the
  // early return below MUST come after these useCallbacks, never before, or the
  // hook count changes between renders and React throws error #310.
  const activeRoom =
    blindRooms.find((r) => r.name === selectedRoomName) ?? blindRooms[0];

  if (blindRooms.length === 0 || !activeRoom) {
    return (
      <Card className="blinds-card">
        <div className="blinds-card__header">
          <div className="blinds-card__title-row">
            <span className="blinds-card__icon-chip" aria-hidden="true">
              <TitleIcon size={16} strokeWidth={1.75} /* [fork] */ />
            </span>
            <span className="blinds-card__title">{t('home.blinds.title')}</span>
          </div>
          {onSeeAll && (
            <button
              className="blinds-card__link"
              type="button"
              onClick={onSeeAll}
              aria-label={t('home.blinds.seeAllAria')}
            >
              {t('home.blinds.seeAll')}
              <ChevronRight size={14} strokeWidth={2} />
            </button>
          )}
        </div>
        <div className="blinds-card__empty">
          <TitleIcon size={28} strokeWidth={1.5} className="blinds-card__empty-icon" /* [fork] */ />
          <p className="blinds-card__empty-text">{t('home.blinds.emptyTitle')}</p>
          <p className="blinds-card__empty-sub">
            {t('home.blinds.emptyDescription')}
          </p>
        </div>
      </Card>
    );
  }

  const chipKey = chipColorKey(blindRooms);

  return (
    <Card className="blinds-card">
      {/* Header */}
      <div className="blinds-card__header">
        <div className="blinds-card__title-row">
          <span className={`blinds-card__icon-chip blinds-card__icon-chip--${chipKey}`} aria-hidden="true">
            <TitleIcon size={16} strokeWidth={1.75} /* [fork] */ />
          </span>
          <span className="blinds-card__title">{t('home.blinds.title')}</span>
        </div>
        {onSeeAll && (
          <button
            className="blinds-card__link"
            type="button"
            onClick={onSeeAll}
            aria-label={t('home.blinds.seeAllAria')}
          >
            {t('home.blinds.seeAll')}
            <ChevronRight size={14} strokeWidth={2} />
          </button>
        )}
      </div>

      {/* [fork] Glas: blinds picture and rooms (phone), a row per room (desktop) */}
      <GlasBlindsBody
        room={activeRoom}
        rooms={blindRooms}
        onSelect={setSelectedRoomName}
        onOpen={
          // all the room's covers: the window filters them live (a cover that comes back while it is open shows up)
          onOpenRoom &&
          ((r) =>
            onOpenRoom({ name: r.name, entityIds: rooms.find((x) => x.name === r.name)?.domains['cover'] ?? r.entities.map((e) => e.entity_id) }))
        }
      />
    </Card>
  );
}
