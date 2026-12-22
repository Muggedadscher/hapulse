/**
 * [fork] The settings' building blocks (draft 2 "Einstellungen", GLAS-DESIGN §7.30): a group = title with its line
 * symbol, a card, a footnote; the roving focus of a choice that writes. Looks in styles/glas/settings.css.
 */

import { useRef, useState } from 'react';
import type { FocusEvent, KeyboardEvent, ReactNode } from 'react';
import { useIsManaged } from '../../ha/managedHooks';
import type { TKey } from '../../i18n/useT';
import { Card } from '../ui/Card';

interface SettingsGroupProps {
  /** the title's symbol (18) */
  icon?: ReactNode;
  title?: string | undefined;
  foot?: ReactNode;
  className?: string | undefined;
  /** false: the children bring their own card(s) */
  card?: boolean;
  children: ReactNode;
}

export function SettingsGroup({ icon, title, foot, className, card = true, children }: SettingsGroupProps) {
  return (
    <section className="settings-page__section g-set-group">
      {title && <SettingsTitle icon={icon}>{title}</SettingsTitle>}
      {card ? <Card className={className ? `settings-card ${className}` : 'settings-card'}>{children}</Card> : children}
      {foot && <p className="g-set-foot">{foot}</p>}
    </section>
  );
}

export function SettingsTitle({ icon, children }: { icon?: ReactNode; children: ReactNode }) {
  return (
    <h2 className="g-set-title">
      {icon && <span className="g-set-title__icon" aria-hidden="true">{icon}</span>}
      {children}
    </h2>
  );
}

/** Whom a shared look setting reaches: everybody under the admin management, else all devices of this account. */
export function useSharedFoot(adminOnly: boolean): TKey {
  const managed = useIsManaged();
  if (managed) return 'settings.foot.everyone';
  return adminOnly ? 'settings.foot.mineAdmin' : 'settings.foot.mine';
}

/**
 * Keys of a radio group whose choice writes (as the Segment with manual activation, plan K92): one tab stop, the
 * arrows, Home and End move the focus, Space or Enter chooses.
 */
export function useRadioKeys(count: number, chosen: number) {
  const ref = useRef<HTMLDivElement>(null);
  const [cursor, setCursor] = useState<number | null>(null);
  const stop = cursor ?? Math.max(0, chosen);
  const onKeyDown = (e: KeyboardEvent) => {
    let next: number;
    if (e.key === 'ArrowRight' || e.key === 'ArrowDown') next = (stop + 1) % count;
    else if (e.key === 'ArrowLeft' || e.key === 'ArrowUp') next = (stop - 1 + count) % count;
    else if (e.key === 'Home') next = 0;
    else if (e.key === 'End') next = count - 1;
    else return;
    e.preventDefault();
    setCursor(next);
    ref.current?.querySelectorAll<HTMLElement>('[role="radio"]')[next]?.focus();
  };
  const onBlur = (e: FocusEvent) => {
    if (!e.currentTarget.contains(e.relatedTarget as Node | null)) setCursor(null);
  };
  return { group: { ref, onKeyDown, onBlur }, tabIndex: (i: number) => (i === stop ? 0 : -1) };
}
