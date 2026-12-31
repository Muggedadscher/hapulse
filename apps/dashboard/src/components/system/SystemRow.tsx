/**
 * [fork] The system page's lists, on its cards and its own pages alike: rows on one surface, each with a symbol or a
 * ring in front, its name with a line below, a value and a chevron. A tap opens what the row stands for. Looks in
 * styles/glas/system.css.
 */

import type { ReactNode } from 'react';
import { ChevronRight } from 'lucide-react';

/** `least`: beside other cards it shows as many rows as end on their line, at least so many (app/glas/useLevelGrid.ts);
 *  `spread`: all of them, a little higher. */
export function SystemList({ label, least, spread, children }: { label?: string | undefined; least?: number | undefined; spread?: boolean; children: ReactNode }) {
  return (
    <ul className="g-sys-list" aria-label={label} data-level={least ? 'rows' : spread ? 'spread' : undefined} data-level-least={least}>
      {children}
    </ul>
  );
}

interface SystemRowProps {
  /** a symbol (20), alone or in a circle 32 (then 18), or a ring (36) before the name */
  icon?: ReactNode;
  round?: boolean;
  /** the circle in the colour of what the thing does now */
  tone?: string | undefined;
  ring?: ReactNode;
  name: string;
  sub?: string | undefined;
  subTone?: 'warn' | undefined;
  value?: string | undefined;
  valueTone?: 'warn' | 'danger' | undefined;
  /** the value said in words where it is a sign only */
  valueLabel?: string | undefined;
  /** below name and value */
  bar?: ReactNode;
  /** the row leads to a page or a window of its own (a value's detail has none) */
  chevron?: boolean;
  /** stepped back: it does not answer, or is hidden */
  faded?: 'gone' | 'hidden' | undefined;
  /** its window is open beside the page */
  selected?: boolean;
  /** "5 weitere anzeigen" */
  action?: boolean;
  id?: string;
  /** stays below however many rows of the list fit */
  keep?: boolean;
  /** new while the list is on screen: the row glows for a moment, again with every other text */
  glow?: string | undefined;
  onOpen: () => void;
}

export function SystemRow({ icon, round, tone, ring, name, sub, subTone, value, valueTone, valueLabel, bar, chevron, faded, selected, action, id, keep, glow, onOpen }: SystemRowProps) {
  return (
    <li className="g-sys-item" data-level-keep={keep ? '' : undefined} data-lead={ring ? 'ring' : icon ? (round ? 'round' : 'icon') : undefined}>
      <button
        type="button"
        className={action ? 'g-sys-row g-sys-row--action' : 'g-sys-row'}
        data-id={id}
        data-faded={faded}
        data-selected={selected || undefined}
        aria-expanded={selected || undefined}
        onClick={onOpen}
      >
        {glow && <span key={glow} className="g-sys-row__glow" aria-hidden="true" />}
        <span className="g-sys-row__line">
          {ring}
          {icon && <span className="g-sys-row__icon" data-round={round || undefined} data-tone={tone} aria-hidden="true">{icon}</span>}
          <span className="g-sys-row__text">
            <span className="g-sys-row__name">{name}</span>
            {sub && <span className="g-sys-row__sub" data-tone={subTone}>{sub}</span>}
          </span>
          {value !== undefined && (
            <span className="g-sys-row__value" data-tone={valueTone}>
              {valueLabel ? <span role="img" aria-label={valueLabel}>{value}</span> : value}
            </span>
          )}
          {chevron && <ChevronRight className="g-sys-row__chevron" size={16} strokeWidth={2.25} aria-hidden="true" />}
        </span>
        {bar}
      </button>
    </li>
  );
}

/** A card's title that leads to its page. */
export function SystemCardTitle({ block, icon, title, onOpen }: { block: string; icon: ReactNode; title: string; onOpen: () => void }) {
  return (
    <div className={`${block}__header`}>
      <button type="button" className={`${block}__title-row g-sys-link`} onClick={onOpen}>
        <span className={`${block}__icon-chip`} aria-hidden="true">{icon}</span>
        <span className={`${block}__title`}>{title}</span>
        <ChevronRight className="g-sys-link__chevron" size={18} strokeWidth={2.25} aria-hidden="true" />
      </button>
    </div>
  );
}
