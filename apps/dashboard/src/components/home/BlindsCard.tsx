/**
 * [fork] The overview's "Blinds" as in the native app (`BlindsOverviewCard`, GLAS-DESIGN §7.12): the chosen room's window
 * with its blind to pull, how far it is open, and Open, Stop, Close for all of the room's blinds; below the rooms as a
 * strip. A house with blinds in one room only sees the single blinds there. The title and the room's name open the
 * blinds window.
 */
import { useEffect, useRef, useState } from 'react';
import { Blinds, ChevronRight } from 'lucide-react';
import { blindsStandAt, blindsSummary, stripRoomName } from '@hapulse/core';
import type { HassEntityMap, Room } from '@hapulse/core';
import { Card } from '../ui/Card';
import { HomeCardHead } from '../glas/home/HomeCardHead';
import { BlindButtons } from '../glas/home/BlindButtons';
import { BlindPicture, BlindWindow } from '../glas/home/BlindPicture';
import { RoomStrip } from '../glas/home/RoomStrip';
import { blindRooms, useBlindWords } from '../glas/home/blinds';
import type { BlindRoom } from '../glas/home/blinds';
import { callService } from '../../ha/service';
import { useSunEntity } from '../../ha/hooks';
import { useT } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName';
import { useSettingsStore } from '../../stores/settingsStore';
import { useUIStore } from '../../stores/uiStore';
import './BlindsCard.css';

interface BlindsCardProps {
  entities: HassEntityMap;
  rooms: Room[];
  onSeeAll: () => void;
}

/** Where the blind was let go stays in the picture this long, unless the blinds are on their way. */
const HOLD_MS = 4000;

export function BlindsCard({ entities, rooms, onSeeAll }: BlindsCardProps) {
  const t = useT();
  const words = useBlindWords();
  const nameOf = useEntityName();
  const overrides = useSettingsStore((s) => s.customization.entityOverrides);
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  const [chosen, setChosen] = useState<string | null>(null);
  const list = blindRooms(rooms, entities);
  const room = list.find((r) => r.id === chosen) ?? list[0];

  if (!room) {
    return (
      <Card className="blinds-card">
        <HomeCardHead title={t('home.blinds.title')} onOpen={onSeeAll} dialog />
        <div className="blinds-card__empty">
          <Blinds size={28} strokeWidth={1.5} className="blinds-card__empty-icon" />
          <p className="blinds-card__empty-text">{t('home.blinds.emptyTitle')}</p>
          <p className="blinds-card__empty-sub">{t('home.blinds.emptyDescription')}</p>
        </div>
      </Card>
    );
  }

  const chip = (name: string, state: string, open: number) => (
    <>
      <BlindWindow open={open} />
      <span className="g-strip__text">
        <span className="g-strip__name">{name}</span>
        <span className="g-strip__value">{state}</span>
      </span>
    </>
  );

  return (
    <Card className="blinds-card card--scroll-body">
      <HomeCardHead title={t('home.blinds.title')} onOpen={onSeeAll} dialog />
      <div className="card-scroll-body card-scroll-wrap">
        {/* a new room is a new window, not a moving blind */}
        <BlindControl key={room.id} room={room} onOpen={onSeeAll} />
        {list.length > 1 ? (
          <RoomStrip
            label={t('glas.blinds.pickAria')}
            selected={room.id}
            onPick={setChosen}
            chips={list.map((r) => {
              const s = blindsSummary(r.covers);
              return { id: r.id, face: chip(r.name, words.state(s), s.open) };
            })}
          />
        ) : room.covers.length > 1 ? (
          <RoomStrip
            label={t('home.blinds.title')}
            onPick={openEntityDetail}
            chips={room.covers.map((e) => ({
              id: e.entity_id,
              face: chip(overrides[e.entity_id]?.name || stripRoomName(nameOf(e), room.name), words.stateOf([e]), blindsSummary([e]).open),
            }))}
          />
        ) : null}
      </div>
    </Card>
  );
}

/** A room's blinds as one: the window to pull, its state and the three buttons. */
function BlindControl({ room, onOpen }: { room: BlindRoom; onOpen: () => void }) {
  const t = useT();
  const words = useBlindWords();
  const night = useSunEntity()?.state === 'below_horizon';
  const summary = blindsSummary(room.covers);
  const moving = summary.state === 'moving';
  const [pulled, setPulled] = useState<number | null>(null);
  /** Where it was let go: shown until the blinds have arrived there, or did not move at all. */
  const [target, setTarget] = useState<number | null>(null);
  const hold = useRef<number | undefined>(undefined);
  const movingNow = useRef(moving);
  useEffect(() => () => window.clearTimeout(hold.current), []);
  useEffect(() => {
    // arrived, or stopped on the way: what the blinds report counts again
    if (movingNow.current && !moving) setTarget(null);
    movingNow.current = moving;
  }, [moving]);

  const move = (position: number) => {
    // a blind still on its way elsewhere is sent back, even to where it was last reported
    if (target === null && blindsStandAt(room.covers, position)) return;
    setTarget(position);
    window.clearTimeout(hold.current);
    hold.current = window.setTimeout(() => {
      if (!movingNow.current) setTarget(null);
    }, HOLD_MS);
    callService('cover', 'set_cover_position', { position }, { entity_id: summary.positionable }).catch(() => setTarget(null));
  };

  return (
    <div className="g-octl g-octl--blinds">
      <BlindPicture
        open={pulled ?? target ?? summary.open}
        night={night}
        pulls={summary.positionable.length > 0}
        onChange={setPulled}
        onCommit={(v) => {
          setPulled(null);
          move(v);
        }}
        onCancel={() => setPulled(null)}
      />
      <div className="g-octl__side">
        <button type="button" className="g-octl__open" aria-haspopup="dialog" aria-label={t('glas.blinds.openRoomAria', { room: room.name })} onClick={onOpen}>
          <span className="g-octl__name">{room.name}</span>
          <ChevronRight size={16} strokeWidth={2.25} aria-hidden="true" />
        </button>
        <span className="g-octl__big">{pulled === null ? words.state(summary) : words.at(pulled)}</span>
        <span className="g-octl__note">{t('glas.blinds.count', { count: room.covers.length })}</span>
        <BlindButtons
          canOpen={summary.canOpen}
          canClose={summary.canClose}
          label={t('glas.blinds.roomAria', { room: room.name })}
          onRun={(service) => {
            window.clearTimeout(hold.current);
            setTarget(null);
            void callService('cover', service, {}, { entity_id: room.covers.map((e) => e.entity_id) });
          }}
        />
      </div>
    </div>
  );
}
