/**
 * [fork] Music Assistant's library: a shelf per kind instead of a switch between them, what a search finds in every kind at
 * once, and "Alle", a page behind the music page (/music/album) with all of one kind. A tap plays on the page's one target;
 * "⋯", a long press or a right click has the other ways to play. Looks in styles/glas/music.css.
 */

import { useCallback, useEffect, useRef, useState } from 'react';
import type { MouseEvent, ReactNode } from 'react';
import { Ellipsis, ListEnd, ListMusic, ListStart, Music2, Play, Radio, RefreshCw, Star, UserRound } from 'lucide-react';
import type { MAMediaItem, MAMediaType } from '@hapulse/core';
import { readLibrary } from '../../ha/music';
import type { MusicFinds } from '../../ha/music';
import { useT } from '../../i18n/useT';
import { useLongPress } from '../../lib/useLongPress';
import { Cover, useCoverOf } from './Cover';
import { MusicMenu } from './MusicMenu';
import { MusicHeading, MusicMore, MusicNote } from './MusicParts';
import { waits } from '../glas/waits';
import { lastShelves } from './useMusic';
import type { LoadPhase, MusicModel } from './useMusic';

const LIBRARY_ORDER: readonly MAMediaType[] = ['playlist', 'album', 'artist', 'track', 'radio'];
const FOUND_ORDER: readonly MAMediaType[] = ['artist', 'album', 'track', 'playlist', 'radio'];
/** titles of a shelf; the other kinds show all they have, side by side */
const TITLES = 5;
/** entries a page of "Alle" reads at once */
const STEP = 36;

const ICONS = { artist: UserRound, radio: Radio, playlist: ListMusic, album: Music2, track: Music2 } as const;

type OpenAll = (kind: MAMediaType, found: boolean) => void;

export function MusicLibraryHead({ music }: { music: MusicModel }) {
  const t = useT();
  const { target, head, favorites } = music;
  const note = !target ? t('music.noPlayer') : target.id !== head?.id ? t('music.toast.play', { player: target.name }) : null;
  return (
    <div className="g-mus-libhead">
      <MusicHeading title={t('music.library.title')}>
        <button type="button" className="g-mus-star" aria-label={t('music.library.favoritesAria')} aria-pressed={favorites} onClick={() => music.setFavorites(!favorites)}>
          <Star size={18} strokeWidth={2} fill={favorites ? 'currentColor' : 'none'} aria-hidden="true" />
        </button>
      </MusicHeading>
      {note && <p className="g-mus-libhead__note">{note}</p>}
    </div>
  );
}

export function MusicLibrary({ music, onAll }: { music: MusicModel; onAll: OpenAll }) {
  const t = useT();
  const { libraryPhase, favorites } = music;
  // while the first answer is on its way, what the library showed the last time
  const shelves = music.shelves ?? (favorites ? null : lastShelves(music.configEntryId));
  if (shelves && LIBRARY_ORDER.some((k) => shelves[k].length > 0)) return <Shelves order={LIBRARY_ORDER} lists={shelves} music={music} onAll={(k) => onAll(k, false)} />;
  if (libraryPhase === 'loading') return <Waiting kinds={['playlist', 'album']} />;
  if (libraryPhase === 'failed') return <Failed onRetry={music.retry} />;
  return <MusicNote>{t(favorites ? 'music.library.emptySearch' : 'music.library.empty')}</MusicNote>;
}

/** What the search found, artists first. */
export function MusicFound({ music, onAll }: { music: MusicModel; onAll: OpenAll }) {
  const t = useT();
  const { found, foundFor, searchPhase } = music;
  const query = music.query.trim();
  if (searchPhase === 'failed') return <Failed onRetry={music.retry} />;
  if (found && FOUND_ORDER.some((k) => found[k].length > 0)) return <Shelves order={FOUND_ORDER} lists={found} music={music} onAll={(k) => onAll(k, true)} />;
  // the first answer; while a longer word is searched the last one stays
  if (foundFor !== query) return <Waiting kinds={['artist', 'album']} />;
  return <div role="status"><MusicNote>{t('music.search.none', { query })}</MusicNote></div>;
}

const Said = () => <p className="g-waits-said" role="status">{useT()('common.loading')}</p>;

/** Shelves that are still to come: their headings and covers in grey. */
function Waiting({ kinds }: { kinds: readonly MAMediaType[] }) {
  return (
    <>
      <Said />
      <div className="g-mus-shelves g-waits-shape" aria-hidden="true">
        {kinds.map((kind) => (
          <div key={kind} className="g-mus-section">
            <div className="g-mus-heading"><span className="g-waits-line" style={{ width: 110, height: 18 }} /></div>
            <ul className="g-mus-shelf" data-kind={kind}><GreyTiles kind={kind} count={12} /></ul>
          </div>
        ))}
      </div>
    </>
  );
}

/** All of one kind before its first page. */
function WaitingAll({ kind }: { kind: MAMediaType }) {
  return (
    <>
      <Said />
      {kind === 'track' ? (
        <ul className="g-mus-list g-waits-shape" aria-hidden="true">
          {[150, 118, 176, 132, 158, 124, 170, 140].map((width) => (
            <li key={width} className="g-mus-title">
              <span className="g-mus-cover" />
              <span className="g-waits-line" style={{ width }} />
            </li>
          ))}
        </ul>
      ) : <ul className="g-mus-grid g-waits-shape" data-kind={kind} aria-hidden="true"><GreyTiles kind={kind} count={12} /></ul>}
    </>
  );
}

const GreyTiles = ({ kind, count }: { kind: MAMediaType; count: number }) => Array.from({ length: count }, (_, i) => (
  <li key={i} className="g-mus-tile" data-kind={kind}>
    <span className="g-mus-tile__play">
      <span className="g-mus-cover" />
      <span className="g-mus-tile__name"><span {...waits(true)}>{'0'.repeat(9)}</span></span>
      {kind !== 'artist' && <span className="g-mus-row__line"><span {...waits(true)}>{'0'.repeat(6)}</span></span>}
    </span>
  </li>
));

function Failed({ onRetry }: { onRetry: () => void }) {
  const t = useT();
  return (
    <div className="g-mus-failed" role="status">
      <MusicNote>{t('music.library.error')}</MusicNote>
      <button type="button" onClick={onRetry}>{t('music.library.retry')}</button>
    </div>
  );
}

function Shelves({ order, lists, music, onAll }: { order: readonly MAMediaType[]; lists: MusicFinds; music: MusicModel; onAll: (kind: MAMediaType) => void }) {
  const t = useT();
  return (
    <div className="g-mus-shelves">
      {order.filter((kind) => lists[kind].length > 0).map((kind) => {
        const items = lists[kind];
        const title = t(`music.library.type.${kind}`);
        return (
          <section key={kind} className="g-mus-section" data-music={kind}>
            <MusicHeading title={title}>
              {items.length > (kind === 'track' ? TITLES : 3) && <MusicMore text={t('music.all')} label={`${t('music.all')}, ${title}`} onOpen={() => onAll(kind)} />}
            </MusicHeading>
            {kind === 'track' ? <TitleList items={items.slice(0, TITLES)} music={music} /> : (
              <ul className="g-mus-shelf" data-kind={kind}>{items.map((item) => <MusicTile key={item.uri} item={item} kind={kind} music={music} />)}</ul>
            )}
          </section>
        );
      })}
    </div>
  );
}

const TitleList = ({ items, music }: { items: MAMediaItem[]; music: MusicModel }) => (
  <ul className="g-mus-list">{items.map((item) => <LibraryTitle key={item.uri} item={item} music={music} />)}</ul>
);

/** The ways to play an entry, opened by its "⋯" and by a long press or a right click on it. */
function useItemMenu(item: MAMediaItem, music: MusicModel): { press: object; menu: (className: string) => ReactNode } {
  const t = useT();
  const opener = useRef<(() => void) | null>(null);
  const on = music.target !== null;
  const hold = useLongPress(() => {
    if (on) opener.current?.();
  }, { ignoreInteractiveChildren: false });
  const entry = (key: 'play' | 'next' | 'add' | 'replace', label: string, icon: ReactNode) => ({ key, label, icon, apart: key === 'replace', onSelect: () => music.play(item, key) });
  const size = { size: 18, strokeWidth: 1.75 };
  return {
    press: {
      ...hold,
      onContextMenu: (e: MouseEvent) => {
        e.preventDefault();
        if (on) opener.current?.();
      },
    },
    menu: (className) => (
      <MusicMenu
        label={t('music.library.itemMenuAria', { name: item.name })}
        className={className}
        disabled={!on}
        opener={opener}
        items={[
          entry('play', t('music.library.playNow'), <Play {...size} />),
          entry('next', t('music.library.playNext'), <ListStart {...size} />),
          entry('add', t('music.library.addQueue'), <ListEnd {...size} />),
          entry('replace', t('music.library.replaceQueue'), <RefreshCw {...size} />),
        ]}
      >
        <Ellipsis size={18} strokeWidth={2.25} aria-hidden="true" />
      </MusicMenu>
    ),
  };
}

function MusicTile({ item, kind, music }: { item: MAMediaItem; kind: MAMediaType; music: MusicModel }) {
  const t = useT();
  const coverOf = useCoverOf();
  const { press, menu } = useItemMenu(item, music);
  const Icon = ICONS[kind];
  const artist = kind === 'artist';
  const label = [t('music.library.playAria', { name: item.name }), item.subtitle, item.favorite ? t('music.library.favorites') : null].filter(Boolean).join(', ');
  return (
    <li className="g-mus-tile" data-kind={kind} {...press}>
      <button type="button" className="g-mus-tile__play" aria-label={label} disabled={!music.target} onClick={() => music.play(item)}>
        <Cover url={coverOf(item.image, item.name)} icon={<Icon size={34} strokeWidth={1.5} />}>
          {!artist && item.favorite && <Star className="g-mus-tile__star" size={16} fill="currentColor" strokeWidth={1.5} />}
          {!artist && <span className="g-mus-tile__sign"><Play size={16} fill="currentColor" strokeWidth={1.5} /></span>}
        </Cover>
        <span className="g-mus-tile__name">{item.name}</span>
        {!artist && item.subtitle && <span className="g-mus-row__line">{item.subtitle}</span>}
      </button>
      {menu('g-mus-tile__more')}
    </li>
  );
}

function LibraryTitle({ item, music }: { item: MAMediaItem; music: MusicModel }) {
  const t = useT();
  const coverOf = useCoverOf();
  const { press, menu } = useItemMenu(item, music);
  const under = [item.subtitle, item.album].filter(Boolean).join(' · ');
  return (
    <li className="g-mus-title g-mus-title--library" {...press}>
      <button type="button" className="g-mus-title__play" aria-label={[t('music.library.playAria', { name: item.name }), under].filter(Boolean).join(', ')} disabled={!music.target} onClick={() => music.play(item)}>
        <Cover url={coverOf(item.image, item.name)} />
        <span className="g-mus-row__text">
          <span className="g-mus-title__name">{item.name}</span>
          {under && <span className="g-mus-row__line">{under}</span>}
        </span>
      </button>
      {menu('g-mus-title__more')}
    </li>
  );
}

const Entries = ({ kind, items, music }: { kind: MAMediaType; items: MAMediaItem[]; music: MusicModel }) => (kind === 'track'
  ? <TitleList items={items} music={music} />
  : <ul className="g-mus-grid" data-kind={kind}>{items.map((item) => <MusicTile key={item.uri} item={item} kind={kind} music={music} />)}</ul>);

/** All of one kind: what the search found of it, or the library, read on while it is scrolled. */
export function MusicAll({ kind, found, music }: { kind: MAMediaType; found: boolean; music: MusicModel }) {
  if (found && music.found) return <Entries kind={kind} items={music.found[kind]} music={music} />;
  return <AllOfLibrary kind={kind} music={music} />;
}

interface Read {
  items: MAMediaItem[];
  /** of the next page */
  offset: number;
  complete: boolean;
  phase: LoadPhase;
}
const UNREAD: Read = { items: [], offset: 0, complete: false, phase: 'loading' };

function AllOfLibrary({ kind, music }: { kind: MAMediaType; music: MusicModel }) {
  const t = useT();
  const { configEntryId } = music;
  const [favorite, setFavorite] = useState(music.favorites);
  const [attempt, setAttempt] = useState(0);
  const [read, setRead] = useState<Read>(UNREAD);
  const now = useRef(read);
  const show = useCallback((next: Read) => {
    now.current = next;
    setRead(next);
  }, []);

  /** Reads the page after `from`; what comes for another list is dropped. */
  const readOn = useCallback(async (from: Read) => {
    if (!configEntryId) return;
    const page = await readLibrary(configEntryId, kind, { offset: from.offset, limit: STEP, favorite });
    if (now.current !== from) return;
    if (!page) {
      if (from.offset === 0) show({ ...from, phase: 'failed' });
      return;
    }
    // an entry that moved between two pages stands there once
    const known = new Set(from.items.map((i) => i.uri));
    show({ items: [...from.items, ...page.filter((i) => !known.has(i.uri))], offset: from.offset + STEP, complete: page.length < STEP, phase: 'ready' });
  }, [configEntryId, kind, favorite, show]);

  useEffect(() => {
    const first = { ...UNREAD };
    show(first);
    void readOn(first);
  }, [readOn, show, attempt]);

  // the shelf's entries are the page's first ones
  const items = read.phase === 'loading' && !favorite ? lastShelves(configEntryId)?.[kind] ?? [] : read.items;

  const end = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!end.current || read.phase !== 'ready' || read.complete) return undefined;
    let asked = false;
    const seen = new IntersectionObserver((entries) => {
      if (asked || !entries.some((e) => e.isIntersecting)) return;
      asked = true;
      void readOn(read);
    }, { rootMargin: '600px' });
    seen.observe(end.current);
    return () => seen.disconnect();
  }, [read, readOn]);

  return (
    <>
      <div className="g-mus-choice" role="group">
        <button type="button" className="g-mus-chip" aria-pressed={!favorite} onClick={() => setFavorite(false)}>{t('music.all')}</button>
        <button type="button" className="g-mus-chip" aria-pressed={favorite} onClick={() => setFavorite(true)}>{t('music.library.favorites')}</button>
      </div>
      {items.length > 0 ? <Entries kind={kind} items={items} music={music} />
        : read.phase === 'loading' ? <WaitingAll kind={kind} />
          : read.phase === 'failed' ? <Failed onRetry={() => setAttempt((n) => n + 1)} />
            : <MusicNote>{t(favorite ? 'music.library.emptySearch' : 'music.library.empty')}</MusicNote>}
      <div ref={end} />
    </>
  );
}
