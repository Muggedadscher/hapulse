/**
 * [fork] The parts the pool page, its windows and the chip's window share, after the native app (`PoolParts.swift`): a
 * card with its title above the surface and a footnote below it, and a line of a card with its control at the end.
 */

import type { ReactNode } from 'react';
import { ChevronRight } from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import { Card } from '../ui/Card';
import './pool.css';

interface PoolCardProps {
  className?: string;
  icon: LucideIcon;
  title: string;
  /** The link at the end of the title row, with what it opens as its accessible name. */
  link?: { text: string; label: string; onClick: () => void } | undefined;
  /** Footnotes below the surface. */
  notes?: readonly (string | false | null | undefined)[];
  /** A list: its rows give a little room so that the page's columns end on one line. */
  spread?: boolean;
  children: ReactNode;
}

export function PoolCard({ className, icon: Icon, title, link, notes = [], spread, children }: PoolCardProps) {
  return (
    <section className="pool-block">
      <Card className={`pool-card${className ? ` ${className}` : ''}`}>
        <div className="pool-card__head">
          <span className="pool-card__icon" aria-hidden="true">
            <Icon size={18} strokeWidth={2} />
          </span>
          <h2 className="pool-card__title">{title}</h2>
          {link && (
            <button type="button" className="pool-card__link" aria-haspopup="dialog" aria-label={link.label} onClick={link.onClick}>
              {link.text}
              <ChevronRight size={14} strokeWidth={2} aria-hidden="true" />
            </button>
          )}
        </div>
        <div className="pool-card__body" data-level={spread ? 'spread' : undefined}>{children}</div>
      </Card>
      {notes.map((note) => note && <PoolNote key={note}>{note}</PoolNote>)}
    </section>
  );
}

export function PoolNote({ children }: { children: ReactNode }) {
  return <p className="pool-note">{children}</p>;
}

interface PoolLineProps {
  title: string;
  detail?: string | undefined;
  children: ReactNode;
}

export function PoolLine({ title, detail, children }: PoolLineProps) {
  return (
    <div className="pool-line">
      <div className="pool-line__text">
        <span className="pool-line__title">{title}</span>
        {detail && <span className="pool-line__detail">{detail}</span>}
      </div>
      {children}
    </div>
  );
}
