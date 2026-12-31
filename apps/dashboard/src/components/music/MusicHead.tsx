/**
 * [fork] What plays now: the big cover on its own colours, title, time, the controls, the volume and below the speaker, which
 * opens "Wo soll es spielen?", and its sources. The cover shrinks in a pause, as in Apple Music. A speaker without a title,
 * or with the television's sound, gets the small head. What is used here keeps its speaker in the head. Looks in
 * styles/glas/music.css.
 */

import { useEffect, useRef, useState } from 'react';
import type { CSSProperties, ReactNode } from 'react';
import { ChevronDown, ChevronsUpDown, Pause, Play, Repeat, Repeat1, Shuffle, SkipBack, SkipForward, Star } from 'lucide-react';
import {
  backdropOpacity, musicCall, musicCompanions, musicPosition, musicRemaining, musicTime, speakerAlbum, speakerArtist, speakerAvailable,
  speakerCan, speakerPlaying, speakerRepeat, speakerShowsCover, speakerShuffle, speakerSource,
  speakerSources, speakerState, speakerTitle,
} from '@hapulse/core';
import type { Speaker, SpeakerCall } from '@hapulse/core';
import { useT } from '../../i18n/useT';
import { Card } from '../ui/Card';
import { Cover, useCoverExtremes, useLoadedCover, useSpeakerCover } from './Cover';
import { LineSlider } from './LineSlider';
import { MusicMenu } from './MusicMenu';
import { DeviceIcon, SpeakerVolume } from './MusicParts';
import type { MusicModel } from './useMusic';
import { useFormatNumber, useSpeakerWords } from './words';

interface HeadProps {
  speaker: Speaker;
  music: MusicModel;
  onPlaces: () => void;
}

export function MusicHead({ speaker, music, onPlaces }: HeadProps) {
  const big = speakerTitle(speaker) !== null && speakerShowsCover(speaker);
  const act = (calls: SpeakerCall | readonly SpeakerCall[]) => {
    music.hold(speaker);
    music.send(calls);
  };
  const Head = big ? PlayingHead : QuietHead;
  const pills = <HeadPills speaker={speaker} music={music} act={act} onPlaces={onPlaces} />;
  return <Head speaker={speaker} act={act} pills={pills} />;
}

interface PartProps {
  speaker: Speaker;
  act: (calls: SpeakerCall | readonly SpeakerCall[]) => void;
  pills: ReactNode;
}

function PlayingHead({ speaker, act, pills }: PartProps) {
  const { url, backup } = useSpeakerCover(speaker);
  const cover = useLoadedCover(url, backup);
  const { darkest, lightest } = useCoverExtremes(cover);
  const title = speakerTitle(speaker) ?? '';
  const album = speakerAlbum(speaker);
  const under = [speakerArtist(speaker), album === title ? null : album].filter(Boolean).join(' · ');
  const strength = {
    '--g-mus-backdrop-light': backdropOpacity(darkest, lightest, false),
    '--g-mus-backdrop-dark': backdropOpacity(darkest, lightest, true),
  } as CSSProperties;
  return (
    <Card className="g-mus-head" data-level="area" data-level-more={28} data-big data-playing={speakerPlaying(speaker) || undefined}>
      <div className="g-mus-head__backdrop" style={strength} aria-hidden="true">
        {cover && <img key={cover} src={cover} alt="" />}
      </div>
      <div className="g-mus-head__cover">
        <Cover url={null} size={72} className="g-mus-cover--head">
          {cover && <img key={cover} src={cover} alt="" draggable={false} />}
        </Cover>
      </div>
      <div className="g-mus-head__controls">
        <h2 className="g-mus-head__title" key={title}>{title}</h2>
        {under && <p className="g-mus-head__under">{under}</p>}
        <HeadTime key={speaker.id} speaker={speaker} act={act} />
        <Transport speaker={speaker} act={act} />
        <SpeakerVolume speaker={speaker} send={act} />
        {pills}
      </div>
    </Card>
  );
}

function QuietHead({ speaker, act, pills }: PartProps) {
  const words = useSpeakerWords();
  return (
    <Card className="g-mus-head" data-level="area" data-level-more={28}>
      <div className="g-mus-head__quiet">
        <span className="g-mus-head__icon"><DeviceIcon speaker={speaker} size={26} /></span>
        <div className="g-mus-head__words">
          <h2 className="g-mus-head__title">{speaker.name}</h2>
          <p className="g-mus-head__state">{speakerState(speaker, words)}</p>
        </div>
        {speakerAvailable(speaker) && <BigPlay speaker={speaker} act={act} />}
      </div>
      <SpeakerVolume speaker={speaker} send={act} />
      {pills}
    </Card>
  );
}

/** The one accented control. */
function BigPlay({ speaker, act }: Omit<PartProps, 'pills'>) {
  const t = useT();
  const plays = speakerPlaying(speaker);
  const Sign = plays ? Pause : Play;
  return (
    <button type="button" className="g-mus-bigplay" aria-label={t(plays ? 'music.control.pause' : 'music.control.play')} onClick={() => act(musicCall.playPause(speaker))}>
      <Sign key={String(plays)} size={28} fill="currentColor" strokeWidth={1.5} aria-hidden="true" />
    </button>
  );
}

function Transport({ speaker, act }: Omit<PartProps, 'pills'>) {
  const t = useT();
  const shuffle = speakerShuffle(speaker);
  const repeat = speakerRepeat(speaker);
  const mode = t(repeat === 'one' ? 'music.repeat.single' : `music.repeat.${repeat}`);
  const RepeatSign = repeat === 'one' ? Repeat1 : Repeat;
  return (
    <div className="g-mus-transport">
      <button type="button" className="g-mus-transport__side" aria-label={t('music.control.shuffle')} aria-pressed={shuffle}
        disabled={!speakerCan(speaker, 'shuffle')} onClick={() => act(musicCall.toggleShuffle(speaker))}>
        <Shuffle size={20} strokeWidth={2} aria-hidden="true" />
      </button>
      <button type="button" className="g-mus-transport__skip" aria-label={t('music.control.previous')}
        disabled={!speakerCan(speaker, 'previous')} onClick={() => act(musicCall.previous(speaker))}>
        <SkipBack size={24} fill="currentColor" strokeWidth={2} aria-hidden="true" />
      </button>
      <BigPlay speaker={speaker} act={act} />
      <button type="button" className="g-mus-transport__skip" aria-label={t('music.control.next')}
        disabled={!speakerCan(speaker, 'next')} onClick={() => act(musicCall.next(speaker))}>
        <SkipForward size={24} fill="currentColor" strokeWidth={2} aria-hidden="true" />
      </button>
      <button type="button" className="g-mus-transport__side" aria-label={t('music.control.repeatAria', { mode })} aria-pressed={repeat !== 'off'}
        disabled={!speakerCan(speaker, 'repeat')} onClick={() => act(musicCall.nextRepeat(speaker))}>
        <RepeatSign size={20} strokeWidth={2} aria-hidden="true" />
      </button>
    </div>
  );
}

/** How far the title is: the line, the time played and the time left. It moves every second while it plays. */
function HeadTime({ speaker, act }: Omit<PartProps, 'pills'>) {
  const t = useT();
  const { entity } = speaker.lead;
  const length = Number(entity.attributes['media_duration'] ?? 0);
  const plays = speakerPlaying(speaker);
  const title = speakerTitle(speaker);
  const [, tick] = useState(0);
  const [held, setHeld] = useState<number | null>(null);
  /** the title the drag began with */
  const dragged = useRef<string | null>(null);
  useEffect(() => {
    if (!plays) return undefined;
    const timer = setInterval(() => tick((n) => n + 1), 1000);
    return () => clearInterval(timer);
  }, [plays]);
  if (!(length > 0)) return null;
  const position = musicPosition(entity, Date.now());
  const shown = held ?? position;
  return (
    <div className="g-mus-time">
      <LineSlider
        value={position}
        max={length}
        keyStep={10}
        label={t('music.control.position')}
        valueText={(v) => t('music.control.positionOf', { position: musicTime(v), length: musicTime(length) })}
        disabled={!speakerCan(speaker, 'seek')}
        report={`${String(entity.attributes['media_position_updated_at'])} ${title}`}
        onStart={() => {
          dragged.current = title;
        }}
        onCommit={(v) => {
          // another title began under the finger: its place is not meant
          if (dragged.current === title) act(musicCall.seek(speaker, v));
        }}
        onShown={setHeld}
      />
      <div className="g-mus-time__words" aria-hidden="true">
        <span>{musicTime(shown)}</span>
        <span>{musicRemaining(shown, length)}</span>
      </div>
    </div>
  );
}

function HeadPills({ speaker, music, act, onPlaces }: { speaker: Speaker; music: MusicModel; act: PartProps['act']; onPlaces: () => void }) {
  const t = useT();
  const number = useFormatNumber();
  const along = musicCompanions(speaker, music.all).filter((c) => c.joined).length;
  const sources = speakerSources(speaker);
  const playing = speakerSource(speaker);
  // Sonos lists its favourites as sources
  const favourites = speaker.members.filter((m) => m.platform === 'sonos').map((m) => m.entity.entity_id);
  return (
    <div className="g-mus-pills">
      <button
        type="button"
        className="g-mus-pill g-mus-pill--place"
        aria-haspopup="dialog"
        aria-label={t('music.place.aria', { name: speaker.name })}
        onClick={() => {
          music.hold(speaker);
          onPlaces();
        }}
      >
        <DeviceIcon speaker={speaker} size={17} />
        <span className="g-mus-pill__text">{along > 0 ? `${speaker.name} + ${number(along)}` : speaker.name}</span>
        <ChevronsUpDown size={15} strokeWidth={2} aria-hidden="true" />
      </button>
      {sources.length > 0 && (
        <MusicMenu
          label={t('music.control.source')}
          className="g-mus-pill"
          items={sources.map((source) => ({
            key: `${source.entityId} ${source.name}`,
            label: source.name,
            checked: source.name === playing,
            icon: favourites.includes(source.entityId) ? <Star size={18} strokeWidth={1.75} /> : undefined,
            onSelect: () => {
              // choosing what plays would start it anew
              if (source.name !== playing) act(musicCall.select(source));
            },
          }))}
        >
          <span className="g-mus-pill__text">{t('music.control.source')}</span>
          <ChevronDown size={15} strokeWidth={2} aria-hidden="true" />
        </MusicMenu>
      )}
    </div>
  );
}
