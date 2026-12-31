/**
 * [fork] The speakers around the head: "Zonen" (every room with a speaker, one volume for all that play in it), "Player" (every
 * other speaker that answers; a tap brings it into the head) and the window with those that do not answer.
 */

import type { CSSProperties } from 'react';
import { ChevronRight, Unplug } from 'lucide-react';
import { musicCall, roomIconName, zoneLine } from '@hapulse/core';
import type { MusicZone } from '@hapulse/core';
import { useT } from '../../i18n/useT';
import { useEntityStore } from '../../stores/entityStore';
import { Modal } from '../ui/Modal';
import { RoomIcon } from '../ui/RoomIcon';
import { MusicHeading, MusicNote, MusicPlainRow, SpeakerIcon, SpeakerPicture, SpeakerRow, VolumeLine, rowPlaces } from './MusicParts';
import type { MusicModel } from './useMusic';
import { useFormatNumber, useSpeakerWords } from './words';

export function MusicZones({ music }: { music: MusicModel }) {
  const t = useT();
  const { zones } = music;
  const rows = Math.ceil(zones.length / 2);
  return (
    <section className="g-mus-section" data-music="zones">
      <MusicHeading title={t('music.zones.title')} count={t('music.zones.count', { active: zones.filter((z) => z.playing.length > 0).length, total: zones.length })} />
      {zones.length === 0 && <MusicNote>{t('music.zones.empty')}</MusicNote> /* only in edit mode */}
      <ul className="g-mus-zones" data-level="area" data-level-more={28 * rows} style={{ '--g-rows': rows } as CSSProperties}>{zones.map((zone) => <ZoneTile key={zone.roomId} zone={zone} music={music} />)}</ul>
    </section>
  );
}

function ZoneTile({ zone, music }: { zone: MusicZone; music: MusicModel }) {
  const t = useT();
  const words = useSpeakerWords();
  const room = useEntityStore((s) => s.rooms.find((r) => r.id === zone.roomId));
  const first = zone.speakers[0]!;
  const name = room?.name ?? zone.roomId;
  return (
    <li className="g-mus-zone" data-room={zone.roomId}>
      <button type="button" className="g-mus-zone__main" onClick={() => music.choose(first)}>
        {/* a television shows the room, not itself: the tile stands for the room */}
        <SpeakerPicture speaker={first} icon={<RoomIcon name={roomIconName({ name, icon: room?.icon ?? null })} size={20} />} />
        <span className="g-mus-row__text">
          <span className="g-mus-zone__name">{name}</span>
          <span className="g-mus-row__line">{zoneLine(zone, words)}</span>
        </span>
      </button>
      {zone.audible.length > 0 && (
        <VolumeLine
          volume={zone.volume}
          muted={zone.muted}
          onMute={zone.mutable.length > 0 ? () => music.send(musicCall.toggleZoneMute(zone)) : undefined}
          label={t('music.zones.roomVolume', { room: name })}
          muteLabel={t(zone.muted ? 'music.zones.unmuteRoom' : 'music.zones.muteRoom', { room: name })}
          onChange={(v) => music.send(musicCall.zoneVolume(zone, v))}
        />
      )}
    </li>
  );
}

/** `across`: a card over the whole page; so many players stand side by side in it. */
export function MusicPlayers({ music, across, onUnreachable }: { music: MusicModel; across?: number | undefined; onUnreachable: () => void }) {
  const t = useT();
  const number = useFormatNumber();
  const { players, unreachable } = music;
  const places = across ? rowPlaces(players.length + (unreachable.length > 0 ? 1 : 0), across) : [];
  return (
    <section className="g-mus-section" data-music="players">
      <MusicHeading title={t('music.players.title')} count={players.length > 0 ? number(players.length) : undefined} />
      {players.length + unreachable.length === 0 ? <MusicNote>{t('music.players.empty')}</MusicNote> /* only in edit mode */ : (
        <ul className="g-mus-list" aria-label={t('music.players.listAria')} data-across={across ? '' : undefined} data-level={across ? undefined : 'spread'}>
          {players.map((s, i) => <SpeakerRow key={s.id} place={places[i]} speaker={s} send={music.send} onChoose={() => music.choose(s)} />)}
          {unreachable.length > 0 && (
            <MusicPlainRow
              place={places[players.length]}
              icon={<Unplug size={20} strokeWidth={1.75} aria-hidden="true" />}
              name={t('music.state.unreachable')}
              value={number(unreachable.length)}
              end={<ChevronRight size={18} strokeWidth={2} aria-hidden="true" />}
              onOpen={onUnreachable}
            />
          )}
        </ul>
      )}
    </section>
  );
}

/** The speakers Home Assistant knows but cannot reach, with their rooms. */
export function MusicUnreachableWindow({ music, open, onClose }: { music: MusicModel; open: boolean; onClose: () => void }) {
  const t = useT();
  const rooms = useEntityStore((s) => s.rooms);
  return (
    <Modal open={open} onClose={onClose} title={t('music.state.unreachable')} className="g-mus-window">
      <ul className="g-mus-list">
        {music.unreachable.map((s) => (
          <MusicPlainRow key={s.id} icon={<SpeakerIcon speaker={s} size={20} />} name={s.name} sub={rooms.find((r) => r.id === s.roomId)?.name ?? t('music.noRoom')} />
        ))}
      </ul>
    </Modal>
  );
}
