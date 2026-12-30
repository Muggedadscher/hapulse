/** [fork] What the music page, its windows and the window "Medien" share: headings, rows, volume. Looks in styles/glas/music.css. */

import type { ReactNode } from 'react';
import { ChevronRight, Pause, Play, Speaker as SpeakerSign, Tv, Volume1, Volume2, VolumeX } from 'lucide-react';
import { musicCall, roomIconName, speakerCan, speakerIsTV, speakerIsTelevision, speakerLine, speakerMuted, speakerPlaying, speakerVolume } from '@hapulse/core';
import type { Speaker, SpeakerCall } from '@hapulse/core';
import { useFormatNumber, useSpeakerWords } from './words';
import { useT } from '../../i18n/useT';
import { useEntityStore } from '../../stores/entityStore';
import { RoomIcon } from '../ui/RoomIcon';
import { Cover, useSpeakerCover } from './Cover';
import { LineSlider } from './LineSlider';

export type SendMusic = (calls: SpeakerCall | readonly SpeakerCall[]) => void;

/** A section's title, on the right a count or a way on. */
export function MusicHeading({ title, count, children }: { title: string; count?: string | undefined; children?: ReactNode }) {
  return (
    <div className="g-mus-heading">
      <h2 className="g-mus-heading__title">{title}</h2>
      {count !== undefined && <span className="g-mus-heading__count">{count}</span>}
      {children}
    </div>
  );
}

/** "Alle ›" on the right of a heading. */
export function MusicMore({ text, label, onOpen }: { text: string; label: string; onOpen: () => void }) {
  return (
    <button type="button" className="g-mus-more" aria-label={label} onClick={onOpen}>
      {text}
      <ChevronRight size={16} strokeWidth={2.25} aria-hidden="true" />
    </button>
  );
}

export function MusicNote({ children }: { children: ReactNode }) {
  return <p className="g-mus-note">{children}</p>;
}

/** Three bars that move while something plays. */
export function MusicBars() {
  return <span className="g-mus-bars"><i /><i /><i /></span>;
}

/** What the device is, not where it stands. */
export function DeviceIcon({ speaker, size }: { speaker: Speaker; size: number }) {
  const Icon = speakerIsTelevision(speaker) ? Tv : SpeakerSign;
  return <Icon size={size} strokeWidth={1.75} aria-hidden="true" />;
}

/** A television, else its room's symbol, else a speaker. */
export function SpeakerIcon({ speaker, size }: { speaker: Speaker; size: number }) {
  const room = useEntityStore((s) => (speaker.roomId ? s.rooms.find((r) => r.id === speaker.roomId) : undefined));
  if (!room || speakerIsTelevision(speaker)) return <DeviceIcon speaker={speaker} size={size} />;
  return <RoomIcon name={roomIconName({ name: room.name, icon: room.icon ?? null })} size={size} />;
}

/** The small picture of a speaker: its cover with moving bars while it plays, else its symbol. */
export function SpeakerPicture({ speaker, icon }: { speaker: Speaker; icon?: ReactNode }) {
  const { url, backup } = useSpeakerCover(speaker);
  return (
    <Cover url={url} backup={backup} icon={icon ?? <SpeakerIcon speaker={speaker} size={20} />} className="g-mus-cover--speaker">
      {(url || backup) && speakerPlaying(speaker) && !speakerIsTV(speaker) && <MusicBars />}
    </Cover>
  );
}

/** Play and pause of a row. */
export function PlayButton({ speaker, send }: { speaker: Speaker; send: SendMusic }) {
  const t = useT();
  const plays = speakerPlaying(speaker);
  const Sign = plays ? Pause : Play;
  return (
    <button
      type="button"
      className="g-mus-play"
      aria-label={t(plays ? 'music.player.pauseNamed' : 'music.player.playNamed', { name: speaker.name })}
      onClick={() => send(musicCall.playPause(speaker))}
    >
      <span className="g-mus-play__disc"><Sign key={String(plays)} size={18} fill="currentColor" strokeWidth={1.5} aria-hidden="true" /></span>
    </button>
  );
}

interface VolumeLineProps {
  /** 0…1, 0 while muted */
  volume: number;
  muted: boolean;
  /** missing: it cannot be muted */
  onMute?: (() => void) | undefined;
  label: string;
  muteLabel: string;
  onChange: (volume: number) => void;
}

/** Mute on the left, the line, the loud sign on the right. */
export function VolumeLine({ volume, muted, onMute, label, muteLabel, onChange }: VolumeLineProps) {
  const number = useFormatNumber();
  const Sign = muted ? VolumeX : Volume1;
  const sign = <Sign size={18} strokeWidth={1.75} aria-hidden="true" />;
  return (
    <div className="g-mus-volume">
      {onMute
        ? <button type="button" className="g-mus-volume__mute" aria-label={muteLabel} aria-pressed={muted} onClick={onMute}>{sign}</button>
        : sign}
      <LineSlider value={volume * 100} max={100} keyStep={5} label={label} valueText={(v) => `${number(Math.round(v))} %`} onCommit={(v) => onChange(v / 100)} />
      <Volume2 size={18} strokeWidth={1.75} aria-hidden="true" />
    </div>
  );
}

/** The volume of one speaker. */
export function SpeakerVolume({ speaker, send }: { speaker: Speaker; send: SendMusic }) {
  const t = useT();
  if (!speakerCan(speaker, 'volume')) return null;
  const muted = speakerMuted(speaker);
  return (
    <VolumeLine
      key={speaker.id} // a line belongs to its speaker: what is held must not go over to another one
      volume={speakerVolume(speaker)}
      muted={muted}
      onMute={speakerCan(speaker, 'mute') ? () => send(musicCall.toggleMute(speaker)) : undefined}
      label={`${t('music.control.volume')}, ${speaker.name}`}
      muteLabel={`${t(muted ? 'music.control.unmute' : 'music.control.mute')}, ${speaker.name}`}
      onChange={(v) => send(musicCall.volume(speaker, v))}
    />
  );
}

/** Picture, name and a line; the same in every list of speakers. */
export function SpeakerWords({ speaker, line, icon }: { speaker: Speaker; line?: string | undefined; icon?: ReactNode }) {
  const words = useSpeakerWords();
  return (
    <>
      <SpeakerPicture speaker={speaker} icon={icon} />
      <span className="g-mus-row__text">
        <span className="g-mus-row__name">{speaker.name}</span>
        <span className="g-mus-row__line">{line ?? speakerLine(speaker, words)}</span>
      </span>
    </>
  );
}

/** Where a row stands in a card over the whole page (`MusicPlayers`). */
export interface RowPlace {
  share: number;
  first: boolean;
  top: boolean;
}

/** `count` places in rows of at most `most`, as even as they go, the fuller rows first (the app's `Music.evenRows`). */
export function rowPlaces(count: number, most: number): RowPlace[] {
  const rows = Math.ceil(count / Math.max(1, most));
  return Array.from({ length: rows }, (_, r) => {
    const n = Math.floor(count / rows) + (r < count % rows ? 1 : 0);
    return Array.from({ length: n }, (__, i) => ({ share: 100 / n, first: i === 0, top: r === 0 }));
  }).flat();
}

const placed = (place: RowPlace | undefined) =>
  place && { style: { flexBasis: `${place.share}%` }, 'data-first': place.first || undefined, 'data-top': place.top || undefined };

/** A speaker's row: picture, name and what it does, play or pause; with `volume` also its line while it plays. */
export function SpeakerRow({ speaker, send, volume, place, onChoose }: { speaker: Speaker; send: SendMusic; volume?: boolean; place?: RowPlace | undefined; onChoose?: () => void }) {
  return (
    <li className="g-mus-row" data-speaker={speaker.id} {...placed(place)}>
      <div className="g-mus-row__top">
        {onChoose
          ? <button type="button" className="g-mus-row__main" onClick={onChoose}><SpeakerWords speaker={speaker} /></button>
          : <div className="g-mus-row__main"><SpeakerWords speaker={speaker} /></div>}
        <PlayButton speaker={speaker} send={send} />
      </div>
      {volume && speakerPlaying(speaker) && <SpeakerVolume speaker={speaker} send={send} />}
    </li>
  );
}

/** A row with a symbol, a name and what it leads to. */
export function MusicPlainRow({ icon, name, sub, value, end, place, onOpen }: {
  icon: ReactNode; name: string; sub?: string | undefined; value?: string | undefined; end?: ReactNode; place?: RowPlace | undefined; onOpen?: () => void;
}) {
  const body = (
    <>
      <span className="g-mus-plain__icon">{icon}</span>
      <span className="g-mus-row__text">
        <span className="g-mus-plain__name">{name}</span>
        {sub && <span className="g-mus-row__line">{sub}</span>}
      </span>
      {value !== undefined && <span className="g-mus-plain__value">{value}</span>}
      {end && <span className="g-mus-plain__end">{end}</span>}
    </>
  );
  return <li className="g-mus-plain" {...placed(place)}>{onOpen ? <button type="button" className="g-mus-plain__row" onClick={onOpen}>{body}</button> : <div className="g-mus-plain__row">{body}</div>}</li>;
}
