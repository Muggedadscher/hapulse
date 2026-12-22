/**
 * [fork] The settings' head card (draft 2): who is signed in and whether the home is connected (leads to "Konto und
 * Verbindung"), below it rooms, devices, version and what is new, each a way to its page. The numbers roll up when the
 * settings open for the first time, not on every way back; the dot pulses once when connected and is yellow, with the
 * words, while the connection is gone. A long press (or right click) on the version offers "Kopieren".
 */

import { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react';
import type { AnimationEvent, CSSProperties, ReactNode, RefObject } from 'react';
import ReactDOM from 'react-dom';
import { Copy, Cpu, Info, LayoutGrid, Sparkles } from 'lucide-react';
import { CURRENT_FORK_VERSION, CURRENT_VERSION, forkLabel, formatNumber } from '@hapulse/core';
import { useGlasMenu } from '../../app/glas/useGlasMenu';
import { useCanEdit, useCurrentUserAvatar } from '../../ha/hooks';
import { useLocale, useT } from '../../i18n/useT';
import { useLongPress } from '../../lib/useLongPress';
import { useConnectionStore } from '../../stores/connectionStore';
import { ForkChangelogModal } from '../changelog/ForkChangelogModal';
import { Card } from '../ui/Card';
import { UserAvatar } from '../ui/UserAvatar';
import { SettingsLink } from './SettingsLink';
import type { SettingsPageId } from './settingsNav';
import { statusDot, statusText } from './connectionStatus';
import { useHomeName } from './useHomeName';
import { copyVersion, newReleases } from './version';

/** The numbers have rolled up since HAPulse was opened. */
let rolled = false;

/** A number whose digits roll up to it once. The digits themselves are the text; the rolling strip is drawn in CSS. */
function CountUp({ text }: { text: string }) {
  const [rolling, setRolling] = useState(!rolled);
  // the last digit to land ends it for all: text again, and no roll on the way back to this page
  const digits = [...text].filter((c) => /\d/.test(c)).length;
  const landed = useRef(0);
  const onEnd = (e: AnimationEvent) => {
    if (e.animationName !== 'g-count-up') return;
    landed.current += 1;
    if (landed.current < digits) return;
    rolled = true;
    setRolling(false);
  };
  if (!rolling) return <>{text}</>;
  let i = 0;
  return (
    <span className="g-count" onAnimationEnd={onEnd}>
      {[...text].map((c, n) =>
        /\d/.test(c) ? (
          <span key={n} className="g-count__digit" style={{ '--g-digit': c, '--g-i': i++ } as CSSProperties}>{c}</span>
        ) : (
          <span key={n}>{c}</span>
        ),
      )}
    </span>
  );
}

interface SettingsTafelProps {
  rooms: number;
  devices: number;
  pages: readonly SettingsPageId[];
  selected: SettingsPageId | null;
}

export function SettingsTafel({ rooms, devices, pages, selected }: SettingsTafelProps) {
  const t = useT();
  const locale = useLocale();
  const admin = useCanEdit();
  const avatar = useCurrentUserAvatar();
  const home = useHomeName();
  const status = useConnectionStore((s) => s.status);
  const demo = useConnectionStore((s) => s.demo || s.mode === 'demo');
  const [newsOpen, setNewsOpen] = useState(false);

  const name = demo ? t('settings.connection.demoUser') : (avatar?.name ?? 'Home Assistant');
  const word = statusText(status, false, t);
  const state = word.charAt(0).toLocaleLowerCase(locale) + word.slice(1); // after the name: "Schleer · verbunden"
  const fresh = newReleases();

  const count = (page: SettingsPageId, icon: ReactNode, label: string, value: number) => {
    const body = (
      <>
        <span className="g-tafel__label">{icon}<span className="g-tafel__label-text">{label}</span></span>
        <span className="g-tafel__value">{value > 0 ? <CountUp text={formatNumber(value, locale)} /> : formatNumber(value, locale)}</span>
      </>
    );
    return pages.includes(page) ? (
      <SettingsLink page={page} className="g-tafel__cell" data-tafel={page}>{body}</SettingsLink>
    ) : (
      <div className="g-tafel__cell" data-tafel={page}>{body}</div>
    );
  };

  return (
    <Card className="g-tafel g-set-tafel">
      <SettingsLink page="account" className="g-set-tafel__head" aria-current={selected === 'account' ? 'page' : undefined}>
        <UserAvatar name={name} pictureUrl={avatar?.pictureUrl ?? null} initial={demo ? name.charAt(0) : (avatar?.initial ?? 'H')} interactive={false} />
        <span className="g-tafel__head-text">
          <span className="g-tafel__kicker">{t(admin ? 'settings.tafel.asAdmin' : 'settings.tafel.asUser')}</span>
          <span className="g-tafel__title">{name}</span>
          <span className="g-tafel__sub g-set-tafel__state" data-tone={statusDot(status)}>
            <span className="g-set-dot" data-tone={statusDot(status)} data-pulse="" aria-hidden="true" />
            <span>{`${home} · ${state}`}</span>
          </span>
        </span>
      </SettingsLink>
      <div className="g-tafel__grid g-set-tafel__grid">
        {count('rooms', <LayoutGrid size={15} strokeWidth={2} aria-hidden="true" />, t('nav.rooms'), rooms)}
        {count('devices', <Cpu size={15} strokeWidth={2} aria-hidden="true" />, t('nav.devices'), devices)}
        <VersionCell />
        <button type="button" className="g-tafel__cell" data-tafel="news" aria-haspopup="dialog" onClick={() => setNewsOpen(true)}>
          <span className="g-tafel__label"><Sparkles size={15} strokeWidth={2} aria-hidden="true" /><span className="g-tafel__label-text">{t('settings.about.whatsNew')}</span></span>
          <span className="g-tafel__value g-set-tafel__news">
            {fresh > 0 ? <CountUp text={t('settings.tafel.newCount', { count: formatNumber(fresh, locale) })} /> : t('settings.tafel.newAll')}
          </span>
        </button>
      </div>
      <ForkChangelogModal open={newsOpen} onClose={() => setNewsOpen(false)} mode="history" />
    </Card>
  );
}

function VersionCell() {
  const t = useT();
  const menu = useGlasMenu();
  const { phase, open, close, toggle, buttonRef, menuRef } = menu;
  const cell = buttonRef as unknown as RefObject<HTMLAnchorElement | null>;
  const [copied, setCopied] = useState(false);
  const openNow = useRef(false);
  useEffect(() => {
    openNow.current = open;
  }, [open]);
  const show = useCallback(() => {
    if (!openNow.current) toggle();
  }, [toggle]);
  const press = useLongPress(show, { ignoreInteractiveChildren: false });

  // under the cell, before the first paint of the open menu
  useLayoutEffect(() => {
    const panel = menuRef.current;
    const r = cell.current?.getBoundingClientRect();
    if (!open || !panel || !r) return;
    panel.style.top = `${Math.round(r.bottom + 4)}px`;
    panel.style.left = `${Math.round(r.left)}px`;
    panel.style.right = 'auto';
    panel.style.transformOrigin = '40px -30px';
  }, [open, cell, menuRef]);

  // the menu hangs at the cell: a scroll takes it away
  useEffect(() => {
    if (!open) return undefined;
    const away = () => close(false);
    window.addEventListener('scroll', away, { capture: true, passive: true });
    return () => window.removeEventListener('scroll', away, { capture: true });
  }, [open, close]);

  useEffect(() => {
    if (!copied) return undefined;
    const id = window.setTimeout(() => setCopied(false), 2000);
    return () => window.clearTimeout(id);
  }, [copied]);

  return (
    <>
      <SettingsLink
        ref={cell}
        page="about"
        className="g-tafel__cell g-set-tafel__version"
        data-tafel="version"
        {...press}
        onContextMenu={(e) => {
          e.preventDefault();
          show();
        }}
      >
        <span className="g-tafel__label"><Info size={15} strokeWidth={2} aria-hidden="true" /><span className="g-tafel__label-text">{t('settings.tafel.version')}</span></span>
        <span className="g-tafel__value" role="status">
          {copied ? <span className="g-set-tafel__copied">{t('settings.version.copied')}</span> : (
            <>{CURRENT_VERSION}<span className="g-tafel__unit">{` · ${forkLabel(CURRENT_FORK_VERSION)}`}</span></>
          )}
        </span>
      </SettingsLink>
      {phase !== 'closed' && ReactDOM.createPortal(
        <div
          ref={menuRef}
          className={`g-hmenu__menu${phase === 'closing' ? ' g-hmenu__menu--closing' : ''}`}
          role="menu"
          aria-label={t('settings.tafel.version')}
          onKeyDown={menu.onMenuKeyDown}
          onAnimationEnd={menu.onMenuAnimationEnd}
        >
          <div className="g-hmenu__content">
            <button
              type="button"
              role="menuitem"
              className="g-hmenu__item"
              onClick={() => {
                close(true);
                void copyVersion().then(setCopied);
              }}
            >
              <span className="g-hmenu__text">{t('settings.version.copy')}</span>
              <span className="g-hmenu__icon" aria-hidden="true"><Copy size={20} strokeWidth={1.75} /></span>
            </button>
          </div>
        </div>,
        document.body,
      )}
    </>
  );
}
