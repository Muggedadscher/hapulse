/**
 * [fork] The music page, as in the native app: what plays, the rooms, the other speakers, what comes next, the library.
 * One column on the phone, two that end on one line where there is room. A search takes the page for itself. An admin hides
 * and shows the cards with "Bearbeiten"; their places are fixed. "/music/album" is all of one kind, a page behind this one,
 * "/music/album/found" what the search found of it. Looks in styles/glas/music.css.
 */

import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import type { ReactNode } from 'react';
import { ChevronLeft, Music2 } from 'lucide-react';
import { useLocation, useNavigate } from 'react-router';
import { MA_MEDIA_TYPES } from '@hapulse/core';
import type { MAMediaType } from '@hapulse/core';
import { leaveSubPage, openSubPage } from '../app/glas/subPage';
import { useLevelGrid } from '../app/glas/useLevelGrid';
import { LevelCards } from '../components/glas/LevelCards';
import { SearchField } from '../components/glas/SearchField';
import { MusicHead } from '../components/music/MusicHead';
import { MusicAll, MusicFound, MusicLibrary, MusicLibraryHead } from '../components/music/MusicLibrary';
import { MusicPlacesWindow } from '../components/music/MusicPlaces';
import { MusicQueueWindow, MusicUpNext } from '../components/music/MusicQueue';
import { MusicPlayers, MusicUnreachableWindow, MusicZones } from '../components/music/MusicSpeakers';
import { MUSIC_AHEAD, useMusic } from '../components/music/useMusic';
import { EditBadge } from '../components/ui/EditBadge';
import { EditToggle } from '../components/ui/EditToggle';
import { EmptyState } from '../components/ui/EmptyState';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { useT } from '../i18n/useT';
import type { TKey } from '../i18n/useT';
import { useMediaQuery } from '../lib/useMediaQuery';
import { useSettingsStore } from '../stores/settingsStore';
import { useUIStore } from '../stores/uiStore';
import './Page.css';

const HOME = '/music';

/** Each card with the name its texts have; the ids stand in the settings. */
const SECTIONS = { now_playing: 'nowPlaying', zones: 'zones', other_players: 'otherPlayers', queue: 'queue', library: 'library' } as const;
type SectionId = keyof typeof SECTIONS;

type Layout = 'column' | 'portrait' | 'side';
type MusicWindow = 'places' | 'queue' | 'unreachable';

/** By the room the page has, not the window's: beside an open sidebar there is less. */
function useLayout(): [(el: HTMLElement | null) => void, Layout, number] {
  const [el, setEl] = useState<HTMLElement | null>(null);
  const [layout, setLayout] = useState<Layout>('column');
  const [width, setWidth] = useState(0);
  useLayoutEffect(() => {
    if (!el) return undefined;
    const read = () => {
      const width = el.clientWidth;
      setWidth(width);
      setLayout(width >= 1000 && window.innerWidth >= window.innerHeight ? 'side' : width >= 700 ? 'portrait' : 'column');
    };
    read();
    const seen = new ResizeObserver(read);
    seen.observe(el);
    return () => seen.disconnect();
  }, [el]);
  return [setEl, layout, width];
}

function allPage(pathname: string): { kind: MAMediaType; found: boolean } | null {
  const [, , kind, found] = pathname.split('/');
  return (MA_MEDIA_TYPES as readonly string[]).includes(kind ?? '') ? { kind: kind as MAMediaType, found: found === 'found' } : null;
}

export function Music() {
  const t = useT();
  const navigate = useNavigate();
  const { pathname, state } = useLocation();
  const editMode = useUIStore((s) => s.editMode);
  const setEditMode = useUIStore((s) => s.setEditMode);
  const hidden = useSettingsStore((s) => s.customization.hiddenMusicSections);
  const mobileHidden = useSettingsStore((s) => s.customization.mobileHiddenMusicSections);
  const updateCustomization = useSettingsStore((s) => s.updateCustomization);
  const phone = useMediaQuery('(max-width: 899px)');
  const [setPage, layout, width] = useLayout();
  const [open, setOpen] = useState<MusicWindow | null>(null);
  const [typing, setTyping] = useState(false);

  const isShown = (id: SectionId) => editMode || !(hidden.includes(id) || (phone && mobileHidden.includes(id)));
  const music = useMusic({ library: isShown('library'), queue: isShown('queue') });
  const { head, library, query, setQuery } = music;
  const searched = query.trim() !== '';
  // on the phone the field stands in the page, and the page is its own as soon as it is touched
  const searching = library && !editMode && (searched || (phone && typing));

  // nothing is searched while editing: typing ends it, and it ends a search
  useEffect(() => {
    if (searched) setEditMode(false);
  }, [searched, setEditMode]);
  useEffect(() => {
    if (editMode) setQuery('');
  }, [editMode, setQuery]);
  const was = useRef(searching);
  useEffect(() => {
    if (was.current !== searching) window.scrollTo({ top: 0 });
    was.current = searching;
  }, [searching]);

  const close = () => setOpen(null);
  const windows = (
    <>
      <MusicPlacesWindow music={music} open={open === 'places'} onClose={close} />
      <MusicQueueWindow music={music} open={open === 'queue'} onClose={close} />
      <MusicUnreachableWindow music={music} open={open === 'unreachable'} onClose={close} />
    </>
  );

  const all = allPage(pathname);
  if (all) {
    return (
      <div key={pathname} className="page settings-page g-set-sub g-mus-all stagger-rise">
        <div className="g-set-sub__bar">
          <button type="button" className="g-back g-set-sub__back" aria-label={t('common.back')} onClick={() => leaveSubPage(navigate, state, `${HOME}/${all.kind}`)}>
            <ChevronLeft size={22} strokeWidth={2} />
          </button>
          <h1 className="g-set-sub__title">{t(`music.library.type.${all.kind}`)}</h1>
        </div>
        <MusicAll kind={all.kind} found={all.found} music={music} />
      </div>
    );
  }

  const searchText = t('music.library.searchPlaceholder');
  const field = library && !editMode && (
    <SearchField key="search" value={query} onChange={setQuery} placeholder={searchText} label={searchText} clearLabel={t('music.search.clear')} onTyping={setTyping} />
  );
  const header = (
    <div key="header" className="page__header-row g-search-head">
      <h1 className="page__title">{t('music.title')}</h1>
      {!phone && field}
      <PageHeaderActions>{head && <EditToggle />}</PageHeaderActions>
    </div>
  );
  if (!head) {
    return (
      <div className="page music-page stagger-rise">
        {header}
        <EmptyState icon={<Music2 size={40} strokeWidth={1.5} />} title={t('music.empty.title')} description={t('music.empty.description')} />
      </div>
    );
  }

  const toggle = (list: string[], id: SectionId) => (list.includes(id) ? list.filter((s) => s !== id) : [...list, id]);
  const card = (id: SectionId, content: ReactNode) => {
    if (!editMode) return content;
    const off = hidden.includes(id);
    const offOnPhone = mobileHidden.includes(id);
    const words = (what: string) => t(`music.section.${what}.${SECTIONS[id]}` as TKey);
    return (
      <div className={`edit-entity-wrap edit-entity-wrap--editing${off ? ' edit-entity-wrap--hidden' : ''}`} data-section={id}>
        <div className="edit-item-outline">{content}</div>
        <EditBadge
          hidden={off}
          toggleLabel={words(off ? 'show' : 'hide')}
          onToggleHidden={() => updateCustomization({ hiddenMusicSections: toggle(hidden, id) })}
          mobileHidden={offOnPhone}
          onToggleMobileHidden={() => updateCustomization({ mobileHiddenMusicSections: toggle(mobileHidden, id) })}
          mobileToggleLabel={words(offOnPhone ? 'showMobile' : 'hideMobile')}
        />
      </div>
    );
  };

  const openAll = (kind: MAMediaType, found: boolean) => openSubPage(navigate, `${HOME}/${kind}${found ? '/found' : ''}`, HOME);
  // while editing an empty card stands there too, with a line instead of its rows: it can be hidden all the same
  const { zones, players, unreachable, queue } = music;
  const playing = isShown('now_playing') && card('now_playing', <MusicHead speaker={head} music={music} onPlaces={() => setOpen('places')} />);
  const rooms = isShown('zones') && (editMode || zones.length > 0) && card('zones', <MusicZones music={music} />);
  // without Music Assistant there is no queue; while it is read its place stands there
  const upNext = isShown('queue') && (editMode ? music.configEntryId !== null : music.coming > 0 || queue.upNext.length > 0)
    && card('queue', <MusicUpNext music={music} count={layout === 'column' ? 3 : editMode ? 4 : MUSIC_AHEAD} coming={editMode ? 0 : music.coming} onAll={() => setOpen('queue')} />);
  // without a queue the other players are a row across, side by side
  const across = !editMode && layout !== 'column' && rooms && !upNext ? Math.max(1, Math.floor(width / 300)) : undefined;
  const others = isShown('other_players') && (editMode || players.length + unreachable.length > 0)
    && card('other_players', <MusicPlayers music={music} across={across} onUnreachable={() => setOpen('unreachable')} />);
  // beside the cover the controls need their room
  const beside = layout === 'portrait' || (layout === 'side' && (editMode || width >= 1300));

  return (
    <div className="page music-page stagger-rise" data-layout={layout} data-beside={beside || undefined} ref={setPage}>
      {header}
      {!searching && <Cards key="cards" layout={layout} editing={editMode} playing={playing} rooms={rooms} others={others} upNext={upNext} />}
      {!searching && library && !editMode && <MusicLibraryHead key="libhead" music={music} />}
      {phone && field}
      {searching ? searched && <MusicFound key="found" music={music} onAll={openAll} /> : library && (
        editMode ? card('library', <div className="g-mus-section"><MusicLibraryHead music={music} /><MusicLibrary music={music} onAll={openAll} /></div>)
          : <MusicLibrary key="library" music={music} onAll={openAll} />
      )}
      {windows}
    </div>
  );
}

interface CardsProps {
  layout: Layout;
  editing: boolean;
  playing: ReactNode;
  rooms: ReactNode;
  others: ReactNode;
  upNext: ReactNode;
}

/** Two columns that end on one line, except while editing: there each card stands under its own badges. */
function Cards({ layout, editing, playing, rooms, others, upNext }: CardsProps) {
  const ref = useRef<HTMLDivElement>(null);
  const level = !editing && layout !== 'column';
  const across = rooms && !upNext;
  useLevelGrid(ref, level, [level, layout, !!playing, !!upNext, !!rooms, !!others], {
    most: 2,
    from: 0,
    span: (id) => ((id === 'playing' && layout === 'portrait') || (id === 'others' && across) ? 2 : 1),
  });
  if (level) return <div ref={ref}><LevelCards cards={{ playing, upNext, rooms, others }} /></div>;
  if (layout === 'column') return <div className="g-mus-col">{playing}{rooms}{others}{upNext}</div>;
  return (
    <div className="g-mus-cards">
      <div className="g-mus-col">{playing}{upNext}</div>
      {(rooms || others) && <div className="g-mus-col g-mus-col--speakers">{rooms}{others}</div>}
    </div>
  );
}
