/**
 * [fork] A page before the home has answered or its code is here (a cold start, a slow connection), as in the native app
 * (PagePlaceholder.swift): the cards, rows and tiles this page has, in grey, inside the real frame. Only the title is real,
 * and the way back. Whoever had the page open before sees it in grey as it looked then, with its name (app/PageKept.tsx);
 * the shapes here are for the first time. The overview has its own shapes (components/home/HomeStart.tsx). Looks: styles/glas/waits.css.
 */

import { Children, lazy, Suspense, useRef, type CSSProperties, type ReactNode } from 'react';
import { useLocation, useNavigate } from 'react-router';
import { ChevronLeft } from 'lucide-react';
import { useT, type TKey } from '../i18n/useT';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { HomeStart } from '../components/home/HomeStart';
import { GREY_NAMES, GreyColumns, GreyDot, GreyHead, GreyLine, GreyRing, GreyRows, GreyText, Loading } from '../components/glas/Grey';
import { leaveSubPage } from './glas/subPage';
import { lastOverview } from '../lib/lastOverview';
import { keptTitle } from '../lib/pageMemory';
import { useConnectionStore } from '../stores/connectionStore';
import { Kept, pageKey } from './PageKept';
import { useRoomGrid } from './glas/useRoomGrid';
import { useGlasImmersive } from './glas/useGlasImmersive';
import '../pages/Page.css';
import '../pages/Assistant.css';
import '../pages/Room.css';

/** From here on the settings' list stays beside the page (pages/Settings.tsx). */
const SPLIT = '(min-width: 1100px)';

const TITLES: Record<string, TKey> = {
  music: 'music.title', security: 'security.title', nvr: 'nvr.title', pool: 'pool.title', assistant: 'assistant.title', settings: 'settings.title',
  devices: 'devices.title', automations: 'automations.title', energy: 'energy.title', scenes: 'scenes.title', system: 'system.title',
};

/** The pages with a field to search in beside their title (below it on the phone). */
const SEARCHED = ['devices', 'automations'];

export function PageWaiting() {
  const t = useT();
  const navigate = useNavigate();
  const { pathname, state } = useLocation();
  const [page = '', ...rest] = pathname.split('/').filter(Boolean);
  const below = rest.length > 0;
  const demo = useConnectionStore((s) => s.demo);
  const name = below ? keptTitle(pageKey(pathname), demo) : undefined;
  if (page === 'nvr' && below) return <Camera onBack={() => leaveSubPage(navigate, state, pathname)} />;
  if (page === '') {
    return (
      <div className="page home-page">
        <div className="home-page__header">
          <div className="home-title"><GreyHead /><GreyLine width={220} height={30} /><span className="g-start-weather" /></div>
          <PageHeaderActions />
        </div>
        <HomeStart />
      </div>
    );
  }
  if (page === 'settings' && window.matchMedia(SPLIT).matches) return <Settings />;
  return (
    <div className={`page ${page}-page${page === 'settings' || (below && page !== 'room') ? ' settings-page' : ''}${below ? ' g-set-sub' : ''}${rest[0] === 'door' ? ' g-door-page' : ''}`} data-page-waiting={page}>
      {below ? (
        <div className="g-set-sub__bar">
          <button type="button" className="g-back g-set-sub__back" aria-label={t('common.back')} onClick={() => leaveSubPage(navigate, state, page === 'room' ? '/' : pathname)}>
            <ChevronLeft size={22} strokeWidth={2.25} aria-hidden="true" />
          </button>
          <h1 className="g-set-sub__title" aria-hidden={!name}>{name ?? <GreyLine width={120} height={15} />}</h1>
          {page === 'room' && <PageHeaderActions />}
        </div>
      ) : (
        <div className={`page__header-row${SEARCHED.includes(page) ? ' g-search-head' : ''}`}>
          <h1 className="page__title">{TITLES[page] && t(TITLES[page])}</h1>
          {SEARCHED.includes(page) && <span className="g-search g-grey" aria-hidden="true" />}
          <PageHeaderActions />
        </div>
      )}
      {below ? <Body>{belowOf(page, rest[0]!)}</Body> : <PageShapes page={page} />}
    </div>
  );
}

/** A settings page on a wide screen: list and page. */
function Settings() {
  const t = useT();
  const { pathname } = useLocation();
  return (
    <div className="page settings-page g-set-split" data-page-waiting="settings">
      <div className="g-set-split__list">
        <div className="page__header-row"><h1 className="page__title">{t('settings.title')}</h1><PageHeaderActions /></div>
        <Loading />
        <Kept path={pathname} column>
          <Search />
          <SettingsList row={48} />
        </Kept>
      </div>
      <div className="g-set-split__page" aria-hidden="true">
        <Kept path={pathname} column>
          <div className="g-set-split__title"><GreyLine width={120} height={15} /></div>
          <List rows={4} />
          <List rows={3} />
        </Kept>
      </div>
    </div>
  );
}

/** The NVR page's own grey page; its code comes with the page's. */
const NvrStart = lazy(() => import('../nvr/NvrStart').then((m) => ({ default: m.NvrStart }), () => ({ default: NvrShapes })));

const NvrShapes = () => <Grid columns={2} first="wide"><Tafel figures={4} /><Picture /><List rows={5} sub /></Grid>;

const SettingsList = ({ row }: { row?: number }) => (
  <div className="g-grey-stack" aria-hidden="true"><Tafel figures={4} third max={2} />{[4, 3, 3].map((rows, i) => <List key={i} rows={rows} height={row} />)}</div>
);

/** What stands below a page's own head. */
export const PageShapes = ({ page, text }: { page: string; text?: string }) => <Body text={text}>{SHAPES[page]?.()}</Body>;

const Body = ({ text, children }: { text?: string | undefined; children: ReactNode }) => {
  const { pathname } = useLocation();
  return (
    <>
      <Loading text={text} />
      <div className="g-wait-body" aria-hidden="true"><Kept path={pathname}>{children}</Kept></div>
    </>
  );
};

/** The page below another one: a room, the front door, a list. */
function belowOf(page: string, name: string): ReactNode {
  if (page === 'room') return <RoomShapes />;
  if (name === 'door') return <DoorShapes />;
  return <div className="g-grey-stack"><List rows={4} /><List rows={3} /></div>;
}

/** A room: the tiles are placed by the rule of the real ones (useRoomGrid). */
function RoomShapes() {
  const ref = useRef<HTMLDivElement>(null);
  useRoomGrid(ref, true, [0]);
  return (
    <div className="g-wait-room" ref={ref}>
      <div className="room-page__glance"><div className="g-glance">{[86, 76].map((width) => <span key={width} className="g-glance__chip"><GreyLine width={width - 30} /></span>)}</div></div>
      <div className="overview-grid room-page__sections">
        {[3, 3, 2, 2].map((count, s) => (
          <section key={s} className="room-page__section" data-section={s}>
            <GreyHead />
            <div className="room-page__card-grid g-wait-tiles">{Array.from({ length: count }, (_, i) => <Tile key={i} index={i} />)}</div>
          </section>
        ))}
      </div>
    </div>
  );
}

/** The front door: with the picture's place if there was one the last time (pages/Door.tsx). */
const DoorShapes = () => {
  const camera = lastOverview().doorCamera;
  return (
    <div className="g-grey-stack">
      <section className={`card g-tafel g-door-hero${camera ? '' : ' g-door-hero--nocam'}`}>
        {camera && <span className="g-door-hero__pic g-grey" />}
        <div className="g-door-hero__body">
          <TafelTop />
          <Figures count={2} min={140} max={2} words />
          <div className="g-door-hero__actions"><span className="g-door-btn g-grey" /></div>
        </div>
      </section>
      <div className="g-door-cols">
        <div className="g-door-col"><List rows={5} sub /></div>
        <div className="g-door-col g-door-col--people"><List rows={2} sub /><List rows={3} sub /></div>
        <div className="g-door-col g-door-col--more"><List rows={2} /></div>
      </div>
    </div>
  );
};

const SHAPES: Record<string, () => ReactNode> = {
  devices: () => <Grid columns={4} first="wide"><Tafel figures={4} />{[4, 3, 5].map((rows) => <List key={rows} rows={rows} sub />)}</Grid>,
  automations: () => <Grid columns={4} first="wide"><Tafel figures={4} third day />{[4, 3, 5].map((rows) => <List key={rows} rows={rows} sub />)}</Grid>,
  scenes: () => <Grid columns={3} first="wide"><Tafel figures={3} third min={88} />{[4, 4].map((count, i) => <Headed key={i}><Tiles count={count} height={84} /></Headed>)}<List rows={3} /></Grid>,
  system: () => <Grid columns={2}><Tafel rings /><List rows={5} sub /><List rows={4} /><List rows={4} sub /></Grid>,
  security: () => <Grid columns={2}><Tafel people figures={6} words /><List rows={5} /><Picture /><List rows={3} sub /></Grid>,
  energy: () => <Grid columns={2}><EnergyTafel /><Chart /><Chart /><List rows={4} /></Grid>,
  nvr: () => <Suspense fallback={<NvrShapes />}><NvrStart /></Suspense>,
  pool: () => <Grid columns={2} first="wide"><Tafel today /><Gauge /><Headed><div className="g-grey-card"><div className="g-wait-stack"><GreyLine width={220} /><Pill /></div><Stepped /></div></Headed><List rows={4} /></Grid>,
  music: () => (
    <div className="g-wait-grid" data-columns={2}>
      <Player />
      <div className="g-grey-stack"><div className="g-wait-rooms"><GreyHead /><Tiles count={4} height={64} /></div><List rows={4} sub /><List rows={3} sub /></div>
    </div>
  ),
  assistant: () => (
    <div className="g-wait-intro">
      <GreyDot size={56} />
      <GreyLine width={190} height={20} />
      <GreyLine width={300} />
      <GreyLine width={250} />
      {[210, 250, 180].map((width) => <span key={width} className="g-grey g-wait-pill" style={{ width }} />)}
    </div>
  ),
  settings: () => <SettingsList />,
};

// ---- cards ----

/** Cards in columns. In two each stands right below the one above it, as on the real page; on the phone they keep their order. */
function Grid({ columns, first, children }: { columns: number; first?: 'wide'; children: ReactNode }) {
  const cards = Children.toArray(children);
  const head = first ? cards.splice(0, 1) : [];
  return (
    <div className="g-wait-grid" data-columns={columns} data-first={first}>
      {head}
      {columns !== 2 ? cards : [0, 1].map((side) => (
        <div key={side} className="g-wait-col">
          {cards.map((card, i) => i % 2 === side && <div key={i} style={{ order: i + 1 }}>{card}</div>)}
        </div>
      ))}
    </div>
  );
}

const Headed = ({ children }: { children: ReactNode }) => <div><GreyHead />{children}</div>;

const List = ({ rows, sub, height = sub ? 58 : 52 }: { rows: number; sub?: boolean; height?: number | undefined }) => (
  <Headed><GreyRows count={rows} sub={sub ?? false} height={height} /></Headed>
);

/** The field to search in, above the settings' list. */
const Search = () => <span className="g-grey g-wait-search" />;

const Pill = () => <span className="g-grey g-wait-pill" />;

/** A name and its stepper. */
const Stepped = () => <div className="g-grey-row" style={{ minHeight: 60 }}><span className="g-grey-words"><GreyLine width={120} /></span><span className="g-grey g-wait-step" /></div>;

interface TafelShape {
  figures?: number;
  /** The figures are words, a size smaller. */
  words?: boolean;
  /** The narrowest column of the figures, as in the real card. */
  min?: 88 | 130;
  /** A line below the state. */
  third?: boolean;
  people?: boolean;
  /** The day's runs as columns. */
  day?: boolean;
  rings?: boolean;
  /** The pool: today's hours and the mode. */
  today?: boolean;
  /** At most so many figures beside each other. */
  max?: number;
}

/** The symbol, the line above, the state. */
const TafelTop = ({ third, today }: { third?: boolean | undefined; today?: boolean | undefined }) => (
  <div className="g-tafel__head">
    <GreyDot size={56} />
    <div className="g-tafel__head-text">
      <p className="g-tafel__kicker"><GreyText width={84} /></p>
      <p className="g-tafel__title"><GreyText width={164} /></p>
      {third && <p className="g-tafel__sub"><GreyText width={112} /></p>}
    </div>
    {today && <div className="g-tafel__head-text g-wait-today"><p className="g-tafel__kicker"><GreyText width={36} /></p><p className="g-tafel__title"><GreyText width={54} /></p></div>}
  </div>
);

/** A page's head (components/glas/tafel/Tafel.tsx): the real card's parts, so it is as large at every width. */
function Tafel({ figures = 0, words, min = 130, third, people, day, rings, today, max }: TafelShape) {
  const head = <TafelTop third={third} today={today} />;
  return (
    <section className="card g-tafel">
      {day ? (
        <div className="g-auto-top">
          {head}
          <div className="g-auto-day">
            <p className="g-auto-day__head"><span><GreyText width={40} /></span><strong><GreyText width={118} /></strong></p>
            <div className="g-hours"><div className="g-hours__bars" style={{ height: 56 }}><GreyColumns count={24} gap={3} radius={2} /></div><div className="g-hours__marks"><GreyText width={16} /></div></div>
          </div>
        </div>
      ) : head}
      {people && <div className="g-wait-people"><GreyDot size={32} /><GreyDot size={32} /><GreyLine width={126} /></div>}
      {rings && (
        <div className="g-tafel__rings">
          {[28, 30, 56].map((width) => <div key={width} className="g-tafel__ring"><GreyRing size={72} line={8} /><span className="g-tafel__ring-label"><GreyText width={width} /></span></div>)}
        </div>
      )}
      {figures > 0 && <Figures count={figures} min={min} max={max} words={words} />}
      {today && <Pill />}
    </section>
  );
}

/** The energy page's head: the period, the home's consumption with its lines, the amounts in pairs. */
const EnergyTafel = () => (
  <section className="card g-tafel g-tafel--energy">
    <div className="g-tafel__bar g-wait-seg"><span className="g-grey g-wait-pill" /></div>
    <div className="g-tafel__total">
      <span className="g-tafel__total-label"><GreyText width={108} /></span>
      <span className="g-tafel__total-value"><GreyText width={152} /></span>
      <span className="g-tafel__pv"><GreyText width={168} /></span>
      <span className="g-tafel__compare"><GreyText width={114} /></span>
    </div>
    <Figures count={5} max={2} />
  </section>
);

const Figures = ({ count, min = 130, max = 4, words }: { count: number; min?: number; max?: number | undefined; words?: boolean | undefined }) => (
  <div className="g-tafel__grid" data-min={min} data-count={count} data-kind={words ? 'text' : undefined} style={{ '--g-tafel-min': `${min}px`, '--g-tafel-max': max } as CSSProperties}>
    {Array.from({ length: count }, (_, i) => (
      <div key={i} className="g-tafel__cell">
        <span className="g-tafel__label"><GreyText width={[68, 54, 76, 60][i % 4]!} /></span>
        <span className="g-tafel__value"><GreyText width={words ? 92 : 48} /></span>
      </div>
    ))}
  </div>
);

const Chart = () => (
  <Headed>
    <div className="g-grey-card g-wait-stack">
      <GreyLine width={108} height={22} />
      <div className="g-wait-chart"><GreyColumns count={24} gap={4} widest={26} /></div>
    </div>
  </Headed>
);

const Picture = () => <Headed><span className="g-grey g-wait-picture" /></Headed>;

const Gauge = () => (
  <Headed>
    <div className="g-grey-card">
      <div className="g-wait-stack g-wait-gauge">
        <GreyRing size={128} line={11} />
        <span className="g-grey-words"><GreyLine width={92} height={20} /><GreyLine width={116} /><span className="g-grey g-wait-step" /></span>
      </div>
      <Stepped />
    </div>
  </Headed>
);

const Tile = ({ index, height }: { index: number; height?: number | undefined }) => (
  <div className="g-wait-tile" style={{ minHeight: height }}>
    <GreyDot size={36} />
    <span className="g-grey-words"><GreyLine width={GREY_NAMES[index % 4]! / 2} height={11} /><GreyLine width={40} height={9} /></span>
  </div>
);

const Tiles = ({ count, height }: { count: number; height: number }) => (
  <div className="g-wait-tiles">{Array.from({ length: count }, (_, i) => <Tile key={i} index={i} height={height} />)}</div>
);

/** What plays (components/music/MusicHead.tsx), as large as the real card. */
const Player = () => (
  <div className="g-grey-card g-wait-player">
    <span className="g-grey g-wait-cover" />
    <div className="g-wait-controls">
      <span className="g-wait-controls__title"><GreyText width={190} /></span>
      <span className="g-wait-controls__under"><GreyText width={128} /></span>
      <span className="g-wait-controls__time"><GreyLine width="100%" height={5} /></span>
      <div className="g-wait-buttons">{[22, 28, 68, 28, 22].map((size, i) => <GreyDot key={i} size={size} />)}</div>
      <span className="g-wait-controls__volume"><GreyLine width="100%" height={5} /></span>
      <Pill />
    </div>
  </div>
);

/** A camera: dark, without the frame, picture and timeline as on the page that comes. The way back works. */
function Camera({ onBack }: { onBack: () => void }) {
  const t = useT();
  useGlasImmersive(true);
  return (
    <div className="page nvr-page g-wait-camera">
      <Loading />
      <div className="g-wait-camera__head">
        <button type="button" className="g-wait-camera__back" aria-label={t('common.back')} onClick={onBack}><ChevronLeft size={22} strokeWidth={2} aria-hidden="true" /></button>
        <GreyLine width={140} height={17} />
      </div>
      <span className="g-grey g-wait-camera__stage" aria-hidden="true" />
      <div className="g-wait-camera__side" aria-hidden="true">
        <span className="g-grey g-wait-pill" />
        {[0, 1, 2, 3, 4].map((i) => (
          <div key={i} className="g-wait-camera__row"><GreyLine width={34} height={9} /><GreyDot size={22} /><span className="g-grey g-wait-camera__thumb" /></div>
        ))}
      </div>
    </div>
  );
}
