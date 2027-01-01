/**
 * [fork] A page before the home has answered or its code is here (a cold start, a slow connection), as in the native app
 * (PagePlaceholder.swift): the cards, rows and tiles this page has, in grey, inside the real frame. Only the title is real,
 * and the way back. The overview has its own shapes (components/home/HomeStart.tsx). Looks: styles/glas/waits.css.
 */

import type { ReactNode } from 'react';
import { useLocation, useNavigate } from 'react-router';
import { ChevronLeft } from 'lucide-react';
import { useT, type TKey } from '../i18n/useT';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { HomeStart } from '../components/home/HomeStart';
import { GREY_NAMES, GreyColumns, GreyDot, GreyHead, GreyLine, GreyRing, GreyRows, Loading } from '../components/glas/Grey';
import { leaveSubPage } from './glas/subPage';
import { useGlasImmersive } from './glas/useGlasImmersive';
import '../pages/Page.css';
import '../pages/Assistant.css';

/** From here on the settings' list stays beside the page (pages/Settings.tsx). */
const SPLIT = '(min-width: 1100px)';

const TITLES: Record<string, TKey> = {
  music: 'music.title', security: 'security.title', nvr: 'nvr.title', pool: 'pool.title', assistant: 'assistant.title', settings: 'settings.title',
  devices: 'devices.title', automations: 'automations.title', energy: 'energy.title', scenes: 'scenes.title', system: 'system.title',
};

export function PageWaiting() {
  const t = useT();
  const navigate = useNavigate();
  const { pathname, state } = useLocation();
  const [page = '', ...rest] = pathname.split('/').filter(Boolean);
  const below = rest.length > 0;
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
    <div className={`page ${page}-page${page === 'settings' || (below && page !== 'room') ? ' settings-page' : ''}${below ? ' g-set-sub' : ''}`} data-page-waiting={page}>
      {below ? (
        <div className="g-set-sub__bar">
          <button type="button" className="g-back g-set-sub__back" aria-label={t('common.back')} onClick={() => leaveSubPage(navigate, state, page === 'room' ? '/' : pathname)}>
            <ChevronLeft size={22} strokeWidth={2.25} aria-hidden="true" />
          </button>
          <h1 className="g-set-sub__title" aria-hidden="true"><GreyLine width={120} height={15} /></h1>
          {page === 'room' && <PageHeaderActions />}
        </div>
      ) : (
        <div className="page__header-row">
          <h1 className="page__title">{TITLES[page] && t(TITLES[page])}</h1>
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
  return (
    <div className="page settings-page g-set-split" data-page-waiting="settings">
      <div className="g-set-split__list">
        <div className="page__header-row"><h1 className="page__title">{t('settings.title')}</h1><PageHeaderActions /></div>
        <Loading />
        <Search />
        {SHAPES['settings']!()}
      </div>
      <div className="g-set-split__page" aria-hidden="true">
        <div className="g-set-split__title"><GreyLine width={120} height={15} /></div>
        <List rows={4} />
        <List rows={3} />
      </div>
    </div>
  );
}

/** What stands below a page's own head. */
export const PageShapes = ({ page, text }: { page: string; text?: string }) => <Body text={text}>{SHAPES[page]?.()}</Body>;

const Body = ({ text, children }: { text?: string | undefined; children: ReactNode }) => (
  <>
    <Loading text={text} />
    <div className="g-wait-body" aria-hidden="true">{children}</div>
  </>
);

/** The page below another one: a room, the front door, a list. */
function belowOf(page: string, name: string): ReactNode {
  if (page === 'room') {
    return (
      <div className="g-grey-stack">
        <div className="g-wait-glance"><GreyLine width={88} height={15} /><GreyLine width={64} height={15} /></div>
        {[4, 2, 4].map((count, i) => <Headed key={i}><Tiles count={count} wide /></Headed>)}
      </div>
    );
  }
  if (name === 'door') return <Grid columns={2} first="wide"><Tafel figures={2} button /><List rows={5} sub /><List rows={2} sub /></Grid>;
  return <div className="g-grey-stack"><List rows={4} /><List rows={3} /></div>;
}

const SHAPES: Record<string, () => ReactNode> = {
  devices: () => <><Search /><Grid columns={4} first="wide"><Tafel figures={4} /><List rows={4} /><List rows={3} /><List rows={5} /></Grid></>,
  automations: () => <><Search /><Grid columns={4} first="wide"><Tafel figures={4} /><List rows={4} /><List rows={3} /><List rows={3} /></Grid></>,
  scenes: () => <Grid columns={3} first="wide"><Tafel figures={3} /><Headed><Tiles count={4} /></Headed><Headed><Tiles count={4} /></Headed><List rows={3} /></Grid>,
  system: () => <Grid columns={2}><Rings /><List rows={5} /><List rows={4} /><List rows={4} /></Grid>,
  security: () => <Grid columns={2}><Tafel figures={6} /><List rows={3} /><Picture /><List rows={3} /></Grid>,
  energy: () => <Grid columns={2}><Tafel figures={4} /><Chart /><Chart /><List rows={4} /></Grid>,
  nvr: () => <Grid columns={2} first="wide"><Tafel figures={4} /><Picture /><Picture /><Chart /></Grid>,
  pool: () => <Grid columns={2} first="wide"><Tafel /><Gauge /><List rows={2} /><List rows={4} /></Grid>,
  music: () => (
    <div className="g-grey-stack">
      <div className="g-wait-grid" data-columns={2}>
        <div className="g-grey-card g-wait-player"><span className="g-grey g-wait-cover" /><Player /></div>
        <div className="g-grey-stack"><List rows={3} /><List rows={3} /></div>
      </div>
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
  settings: () => (
    <div className="g-grey-stack" aria-hidden="true"><Tafel figures={4} /><List rows={4} /><List rows={6} /></div>
  ),
};

// ---- cards ----

const Grid = ({ columns, first, children }: { columns: number; first?: 'wide'; children: ReactNode }) => (
  <div className="g-wait-grid" data-columns={columns} data-first={first}>{children}</div>
);

const Headed = ({ children }: { children: ReactNode }) => <div><GreyHead />{children}</div>;

const List = ({ rows, sub }: { rows: number; sub?: boolean }) => <Headed><GreyRows count={rows} sub={sub ?? false} height={sub ? 58 : 52} /></Headed>;

const Title = ({ circle }: { circle: number }) => (
  <div className="g-wait-title">
    <GreyDot size={circle} />
    <span className="g-grey-words"><GreyLine width={84} height={10} /><GreyLine width={164} height={17} /></span>
  </div>
);

/** The field to search in, above the cards. */
const Search = () => <span className="g-grey g-wait-search" />;

const Tafel = ({ figures = 0, button }: { figures?: number; button?: boolean }) => (
  <div className="g-grey-card g-wait-stack">
    <Title circle={52} />
    {figures > 0 && (
      <div className="g-wait-figures" data-three={figures === 3 || undefined}>
        {Array.from({ length: figures }, (_, i) => (
          <span key={i} className="g-grey-words"><GreyLine width={[68, 54, 76, 60][i % 4]!} height={9} /><GreyLine width={44} height={16} /></span>
        ))}
      </div>
    )}
    {button && <span className="g-grey g-wait-pill" />}
  </div>
);

const Rings = () => (
  <div className="g-grey-card g-wait-stack">
    <Title circle={48} />
    <div className="g-wait-rings">{[0, 1, 2].map((i) => <GreyRing key={i} size={72} line={8} />)}</div>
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
    <div className="g-grey-card g-wait-stack g-wait-gauge">
      <GreyRing size={128} line={11} />
      <span className="g-grey-words"><GreyLine width={92} /><GreyLine width={124} /><GreyLine width={76} /></span>
    </div>
  </Headed>
);

const Tiles = ({ count, wide }: { count: number; wide?: boolean }) => (
  <div className="g-wait-tiles" data-wide={wide || undefined}>
    {Array.from({ length: count }, (_, i) => (
      <div key={i} className="g-wait-tile">
        <GreyDot size={36} />
        <span className="g-grey-words"><GreyLine width={GREY_NAMES[i % 4]! / 2} height={11} /><GreyLine width={40} height={9} /></span>
      </div>
    ))}
  </div>
);

const Player = () => (
  <div className="g-grey-stack">
    <span className="g-grey-words"><GreyLine width={190} height={18} /><GreyLine width={120} /></span>
    <GreyLine width="100%" height={5} />
    <div className="g-wait-buttons"><GreyDot size={32} /><GreyDot size={68} /><GreyDot size={32} /></div>
    <GreyLine width="100%" height={5} />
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
