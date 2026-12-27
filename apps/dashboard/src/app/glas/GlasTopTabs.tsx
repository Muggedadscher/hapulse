/**
 * [fork] Glas frame — the page bar on top, for a tablet held upright (GLAS-DESIGN §7.1): the wall tablet and an iPad in
 * portrait, as the native app has it there (`TabView` in regular width). All pages of the navigation as words in one
 * glass capsule; what does not fit scrolls sideways, an arrow at that end says so. It stands in for the tab bar at the
 * bottom (`.app-tabs`) while `TOP_TABS` matches; "Mehr" is not needed here.
 *
 * Glass and lens are the tab bar's (`.g-tabs__glass`, `.g-tabs__lens`, `useLens`); styles in styles/glas/toptabs.css.
 */

import { useCallback, useEffect, useRef, useState, type RefObject } from 'react';
import { NavLink, useLocation, useNavigate } from 'react-router';
import { ChevronLeft, ChevronRight } from 'lucide-react';
import { glasLinkClick } from './glasNavigate';
import { useLens } from './useLens';
import { useT, type TKey } from '../../i18n/useT';

/** Upright tablets. The least height keeps a phone held across at its tab bar, and it is low enough for an upright
 *  tablet whose window shrinks while its keyboard is open. styles/glas/toptabs.css and shell.css use the same one. */
export const TOP_TABS = '(min-width: 600px) and (max-width: 899px) and (min-height: 480px)';

export interface TopTab {
  id: string;
  labelKey: TKey;
  /** no route: the entry opens the rooms menu */
  to?: string | undefined;
  exact?: boolean | undefined;
}

interface GlasTopTabsProps {
  tabs: readonly TopTab[];
  roomsActive: boolean;
  roomsOpen: boolean;
  roomsRef: RefObject<HTMLButtonElement | null>;
  onRooms: () => void;
}

const ACTIVE = 'g-toptabs__item--active';
const itemClass = (active: boolean) => (active ? `g-toptabs__item ${ACTIVE}` : 'g-toptabs__item');

/** The route's own entry; an open rooms menu marks "Räume" as well. */
function pick(row: HTMLElement): HTMLElement | null {
  const active = [...row.querySelectorAll<HTMLElement>(`:scope > .${ACTIVE}`)];
  return active.find((el) => el.getAttribute('aria-expanded') !== 'true') ?? active[0] ?? null;
}

function glide(): ScrollBehavior {
  return window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'instant' : 'smooth';
}

export function GlasTopTabs({ tabs, roomsActive, roomsOpen, roomsRef, onRooms }: GlasTopTabsProps) {
  const t = useT();
  const navigate = useNavigate();
  const { pathname } = useLocation();
  const rowRef = useRef<HTMLDivElement>(null);
  const shownRef = useRef<HTMLElement | null>(null);
  const [more, setMore] = useState({ left: false, right: false });

  /** The shown entry gets the ink, and moves to the middle of the row when it changes. */
  const onChange = useCallback((el: HTMLElement | null, row: HTMLElement) => {
    const prev = shownRef.current;
    if (prev === el) return;
    shownRef.current = el;
    prev?.removeAttribute('data-g-tab-pick');
    if (!el) return;
    el.setAttribute('data-g-tab-pick', '');
    row.scrollTo({ left: el.offsetLeft - (row.clientWidth - el.offsetWidth) / 2, behavior: prev ? glide() : 'instant' });
  }, []);

  useLens(rowRef, { pick, onChange, insetY: 4, enabled: true });

  // which ends have more entries: after a scroll, a new width and another list
  useEffect(() => {
    const row = rowRef.current;
    if (!row) return undefined;
    const look = () => {
      const left = row.scrollLeft > 4;
      const right = row.scrollLeft < row.scrollWidth - row.clientWidth - 4;
      setMore((was) => (was.left === left && was.right === right ? was : { left, right }));
    };
    look();
    row.addEventListener('scroll', look, { passive: true });
    const ro = new ResizeObserver(look);
    ro.observe(row);
    return () => {
      row.removeEventListener('scroll', look);
      ro.disconnect();
    };
  }, [tabs.length]);

  const turn = (dir: 1 | -1) => {
    const row = rowRef.current;
    row?.scrollBy({ left: dir * row.clientWidth * 0.7, behavior: glide() });
  };

  return (
    <nav className="g-toptabs" aria-label={t('nav.mainNavigation')}>
      <div className="g-tabs__glass" aria-hidden="true" />
      <div
        ref={rowRef}
        className="g-toptabs__row"
        data-more-left={more.left || undefined}
        data-more-right={more.right || undefined}
      >
        <div className="g-tabs__lens" aria-hidden="true" />
        {tabs.map(({ id, labelKey, to, exact }) =>
          to ? (
            <NavLink
              key={id}
              to={to}
              end={exact === true}
              className={({ isActive }) => itemClass(isActive)}
              onClick={(e) => glasLinkClick(e, navigate, to, pathname)}
            >
              {t(labelKey)}
            </NavLink>
          ) : (
            <button
              key={id}
              ref={roomsRef}
              type="button"
              className={itemClass(roomsActive || roomsOpen)}
              aria-haspopup="menu"
              aria-expanded={roomsOpen}
              onClick={onRooms}
            >
              {t(labelKey)}
            </button>
          ),
        )}
      </div>
      {/* for a pointer or finger only: the keyboard and a screen reader reach every entry in the row itself */}
      {more.left && (
        <button type="button" className="g-toptabs__turn" data-end="left" tabIndex={-1} aria-hidden="true" onClick={() => turn(-1)}>
          <ChevronLeft size={20} strokeWidth={2.25} />
        </button>
      )}
      {more.right && (
        <button type="button" className="g-toptabs__turn" data-end="right" tabIndex={-1} aria-hidden="true" onClick={() => turn(1)}>
          <ChevronRight size={20} strokeWidth={2.25} />
        </button>
      )}
    </nav>
  );
}
