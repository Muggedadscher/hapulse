/**
 * [fork] A window with its blind (GLAS-DESIGN §7.12). `BlindWindow` is the small one of the chips and the window's rows
 * (the native app's `HPBlindWindow`); `BlindPicture` is the overview's big one (`HPBlindPicture`): the sky by day or
 * night, slats, and a grip to pull where the blinds take a position. Both are pictures only, their state stands beside
 * them in words and the buttons too. Looks in styles/glas/overview-controls.css.
 */

import { useRef } from 'react';
import type { CSSProperties } from 'react';
import { useGrip } from '../useGrip';

const closed = (open: number) => ({ '--g-closed': 100 - open }) as CSSProperties;

export function BlindWindow({ open }: { open: number }) {
  return (
    <span className="g-blindw" style={closed(open)} aria-hidden="true">
      <span className="g-blindw__shade" />
    </span>
  );
}

interface BlindPictureProps {
  /** 0 (down) … 100 (up). */
  open: number;
  night: boolean;
  /** The blinds take a position; without it there is no grip. */
  pulls: boolean;
  onChange: (open: number) => void;
  onCommit: (open: number) => void;
  onCancel: () => void;
}

/** An open blind keeps its rail in sight (px). */
const RAIL = 8;

export function BlindPicture({ open, night, pulls, onChange, onCommit, onCancel }: BlindPictureProps) {
  const area = useRef<HTMLDivElement>(null);
  const grip = useGrip({
    area,
    enabled: pulls,
    value: open,
    place: (box) => ({ x: 0, y: Math.max(RAIL, (box.height * (100 - open)) / 100) }),
    read: (p, box) => (p.y <= RAIL ? 100 : Math.max(0, Math.min(100, Math.round(100 - (p.y / box.height) * 100)))),
    onChange,
    onCommit,
    onCancel,
  });
  return (
    <div
      ref={area}
      className="g-blindp"
      style={closed(open)}
      data-night={night || undefined}
      data-touching={grip.touching || undefined}
      aria-hidden="true"
    >
      <span className="g-blindp__pane">
        <span className="g-blindp__shade" />
      </span>
      {/* under the rail; near the sill on the blind */}
      {pulls && <span className="g-blindp__grip" data-low={open <= 14 || undefined} {...grip.handlers} />}
    </div>
  );
}
