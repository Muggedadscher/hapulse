/**
 * [fork] Tafel — the building blocks of the pages' head cards in Glas (plan docs/glas/PLAN-TAFELN.md,
 * docs/GLAS-DESIGN.md §7.34): the head (symbol in a circle 56, a small line above, the state in its ink), the figures
 * as a grid with hairlines between the cells, rings for gauges and note rows for what needs a look. Colour only for states
 * (GLAS-DESIGN §2.2): a count's symbol stays `label2`. Looks in styles/glas/tafel.css.
 */

import React from 'react';
import { ChevronRight } from 'lucide-react';
import { Ring } from '../Ring';
import { StateSpan, useStateFade } from '../StateSpan';
import type { RingTone } from '../Ring';
import { Counting } from '../Counting';
import { waits } from '../waits';
import './Tafel.css';

/** A state's colour family; `none` = no state (counts, a neutral head). */
export type TafelTone = 'none' | 'ok' | 'warn' | 'danger' | 'solar';

export const TAFEL_ICON = 15;

export interface TafelHeadProps {
  /** the symbol, 28 */
  icon?: React.ReactNode;
  /** the whole symbol circle instead of `icon` in a circle of the state's colour (scenes have colours of their own) */
  badge?: React.ReactNode;
  tone: TafelTone;
  /** small line above the state */
  kicker?: string | undefined;
  title: React.ReactNode;
  /** a line below the state */
  sub?: React.ReactNode;
  /** native tooltip of the state (e.g. the storage problem's text) */
  titleHint?: string | undefined;
  /** a short word at the end of the state's line ("Aktiv") */
  pill?: string | undefined;
}

export function TafelHead({ icon, badge, tone, kicker, title, sub, titleHint, pill }: TafelHeadProps) {
  const titleRef = useStateFade<HTMLParagraphElement>(typeof title === 'string' ? title : tone);
  const titleLine = (
    <p ref={titleRef} className="g-tafel__title" data-tone={tone} title={titleHint}>
      {title}
    </p>
  );
  return (
    <div className="g-tafel__head">
      {badge ?? (
        <StateSpan on={tone} icon className="g-tafel__badge" data-tone={tone} aria-hidden="true">
          {icon}
        </StateSpan>
      )}
      <div className="g-tafel__head-text">
        {kicker && <p className="g-tafel__kicker">{kicker}</p>}
        {pill ? (
          <div className="g-tafel__title-row">
            {titleLine}
            <span className="g-tafel__pill">{pill}</span>
          </div>
        ) : (
          titleLine
        )}
        {sub && <p className="g-tafel__sub">{sub}</p>}
      </div>
    </div>
  );
}

export interface TafelFigure {
  key: string;
  icon?: React.ReactNode;
  label: string;
  value: string;
  /** the number behind `value`: it counts to a new one instead of jumping */
  count?: { value: number; format: (value: number) => string } | undefined;
  unit?: string | undefined;
  /** `warn` and `danger` tint symbol and value; `solar` the symbol (chart colour, §2.4); `none` = `label2` */
  tone?: TafelTone | undefined;
}

interface TafelGridProps {
  items: TafelFigure[];
  /** `number`: values 28/34 600 (counts, amounts); `text`: 17/22 600 (states as words) */
  kind?: 'number' | 'text';
  /** a cell's minimum width (px) and the most columns in a row; tafel.css knows the two columns' widths for 130 and 140;
   *  88 keeps three short counts in one row on the phone (labels may wrap) */
  min?: 88 | 130 | 140;
  max?: number;
  /** the values are still on their way: their places */
  blank?: boolean | undefined;
}

/** A word that changes fades, a number may count (`count`). */
function TafelValue({ figure: f, fades, blank }: { figure: TafelFigure; fades: boolean; blank?: boolean | undefined }) {
  const words = (
    <>
      {f.count ? <Counting {...f.count} /> : f.value}
      {f.unit && <span className="g-tafel__unit">{` ${f.unit}`}</span>}
    </>
  );
  return (
    <dd ref={useStateFade<HTMLElement>(fades ? f.value : null)} className="g-tafel__value">
      {blank === undefined ? words : <span key={String(blank)} {...waits(blank)}>{words}</span>}
    </dd>
  );
}

/** The figures as a description list; hairlines between the cells (tafel.css). */
export function TafelGrid({ items, kind = 'number', min = 130, max = 4, blank }: TafelGridProps) {
  if (items.length === 0) return null;
  return (
    <dl
      className="g-tafel__grid"
      data-kind={kind}
      data-min={min}
      data-count={items.length}
      style={{ '--g-tafel-min': `${min}px`, '--g-tafel-max': max } as React.CSSProperties}
    >
      {items.map((f) => (
        <div key={f.key} className="g-tafel__cell" data-tone={f.tone ?? 'none'} data-tafel={f.key}>
          <dt className="g-tafel__label">
            {f.icon}
            <span className="g-tafel__label-text">{f.label}</span>
          </dt>
          <TafelValue figure={f} fades={kind === 'text'} blank={blank} />
        </div>
      ))}
    </dl>
  );
}

export interface TafelGauge {
  key: string;
  label: string;
  /** the text in the ring, e.g. "18 %" */
  value: string;
  /** 0–100 */
  pct: number;
  tone: RingTone;
  onOpen: () => void;
}

/** Gauges as rings (like the pool's solar ring), each opens what it shows. */
export function TafelRings({ items }: { items: TafelGauge[] }) {
  if (items.length === 0) return null;
  return (
    <div className="g-tafel__rings">
      {items.map((g) => (
        <button key={g.key} type="button" className="g-tafel__ring" data-tone={g.tone} data-tafel={g.key} aria-label={`${g.label}: ${g.value}`} onClick={g.onOpen}>
          <Ring fraction={g.pct / 100} tone={g.tone} size={72} lineWidth={7}>
            <span className="g-tafel__ring-value">{g.value}</span>
          </Ring>
          <span className="g-tafel__ring-label">{g.label}</span>
        </button>
      ))}
    </div>
  );
}

export interface TafelNote {
  key: string;
  icon: React.ReactNode;
  /** `warn`: something to do (the symbol in orange ink) */
  tone: 'none' | 'warn';
  text: string;
  sub?: string | undefined;
  onOpen: () => void;
}

/** What needs a look, below the figures: a row each that leads to its page. */
export function TafelNotes({ items }: { items: TafelNote[] }) {
  if (items.length === 0) return null;
  return (
    <ul className="g-tafel__notes">
      {items.map((n) => (
        <li key={n.key}>
          <button type="button" className="g-tafel__note" data-tone={n.tone} data-tafel={n.key} onClick={n.onOpen}>
            {n.icon}
            <span className="g-tafel__note-text">
              {n.text}
              {n.sub && <span className="g-tafel__note-sub">{n.sub}</span>}
            </span>
            <ChevronRight className="g-tafel__note-chevron" size={16} strokeWidth={2.25} aria-hidden="true" />
          </button>
        </li>
      ))}
    </ul>
  );
}
