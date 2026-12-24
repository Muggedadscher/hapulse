/**
 * [fork] A menu under a button in the page (the sources, a title's "⋯"), as the page head's "⋯" menu: its mechanics and its
 * looks (useGlasMenu, menus.css). Where there is more room above the button it opens there.
 */

import { Fragment, useCallback, useEffect, useLayoutEffect } from 'react';
import type { ReactNode, RefObject } from 'react';
import { createPortal } from 'react-dom';
import { Check } from 'lucide-react';
import { useGlasMenu } from '../../app/glas/useGlasMenu';

const GAP = 6;
const EDGE = 16;

export interface MusicMenuItem {
  key: string;
  label: string;
  icon?: ReactNode;
  /** one of several choices */
  checked?: boolean;
  /** a gap above it */
  apart?: boolean;
  onSelect: () => void;
}

interface MusicMenuProps {
  label: string;
  className: string;
  items: MusicMenuItem[];
  disabled?: boolean;
  /** opens the menu from elsewhere (a long press on the cover) */
  opener?: RefObject<(() => void) | null>;
  /** the button's content */
  children: ReactNode;
}

export function MusicMenu({ label, className, items, disabled, opener, children }: MusicMenuProps) {
  const menu = useGlasMenu();
  const { phase, open, close, buttonRef, menuRef, toggle } = menu;

  useEffect(() => {
    if (!opener) return undefined;
    opener.current = () => {
      if (!open) toggle();
    };
    return () => {
      opener.current = null;
    };
  }, [opener, open, toggle]);

  const place = useCallback(() => {
    const btn = buttonRef.current;
    const panel = menuRef.current;
    if (!btn || !panel) return;
    const r = btn.getBoundingClientRect();
    const vw = document.documentElement.clientWidth;
    const vh = window.innerHeight;
    const up = r.bottom + GAP + panel.offsetHeight > vh - EDGE && r.top > vh - r.bottom;
    const atRight = r.left + r.width / 2 > vw / 2;
    const inset = Math.max(EDGE, Math.round(atRight ? vw - r.right : r.left));
    const from = Math.round(up ? vh - r.top + GAP : r.bottom + GAP);
    Object.assign(panel.style, {
      top: up ? 'auto' : `${from}px`,
      bottom: up ? `${from}px` : 'auto',
      right: atRight ? `${inset}px` : 'auto',
      left: atRight ? 'auto' : `${inset}px`,
      transformOrigin: `${atRight ? '100%' : '0'} ${up ? '100%' : '0'}`,
    });
    const content = panel.firstElementChild as HTMLElement | null;
    if (content) content.style.maxHeight = `calc(100dvh - ${from + EDGE}px - env(safe-area-inset-${up ? 'top' : 'bottom'}, 0px))`;
  }, [buttonRef, menuRef]);

  // before the first paint of the open menu
  useLayoutEffect(() => {
    if (open) place();
  }, [open, place]);

  // the menu follows its button (once per frame)
  useEffect(() => {
    if (!open) return undefined;
    let raf = 0;
    const follow = () => {
      raf ||= requestAnimationFrame(() => {
        raf = 0;
        place();
      });
    };
    window.addEventListener('scroll', follow, { capture: true, passive: true });
    window.addEventListener('resize', follow);
    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener('scroll', follow, { capture: true });
      window.removeEventListener('resize', follow);
    };
  }, [open, place]);

  return (
    <>
      <button
        ref={buttonRef}
        type="button"
        className={className}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-label={label}
        disabled={disabled}
        onClick={toggle}
        onKeyDown={menu.onButtonKeyDown}
      >
        {children}
      </button>
      {phase !== 'closed' && createPortal(
        <div
          ref={menuRef}
          className={`g-hmenu__menu${phase === 'closing' ? ' g-hmenu__menu--closing' : ''}`}
          role="menu"
          aria-label={label}
          onKeyDown={menu.onMenuKeyDown}
          onAnimationEnd={menu.onMenuAnimationEnd}
        >
          <div className="g-hmenu__content">
            {items.map((item) => (
              <Fragment key={item.key}>
                {item.apart && <div className="g-mus-menu__gap" role="separator" />}
                <button
                  type="button"
                  role={item.checked === undefined ? 'menuitem' : 'menuitemradio'}
                  aria-checked={item.checked}
                  className="g-hmenu__item"
                  onClick={() => {
                    close(true);
                    item.onSelect();
                  }}
                >
                  {item.checked !== undefined && (
                    <span className="g-hmenu__check" aria-hidden="true">{item.checked && <Check size={18} strokeWidth={2.5} />}</span>
                  )}
                  <span className="g-hmenu__text">{item.label}</span>
                  {item.icon && <span className="g-hmenu__icon" aria-hidden="true">{item.icon}</span>}
                </button>
              </Fragment>
            ))}
          </div>
        </div>,
        document.body,
      )}
    </>
  );
}
