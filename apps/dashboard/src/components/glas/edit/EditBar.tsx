/**
 * [fork] Glas edit mode of the overview and the pages with cards (plans docs/glas/PLAN-ETAPPE-4.md K78,
 * PLAN-ETAPPE-5.md K96, GLAS-DESIGN §7.32; wired by useGlasSectionEdit): the bar above each card, as in the app.
 * ‹ › to move, the eye and the phone. Below 900 px only the eye and the phone remain (a card is dragged there); the CSS
 * hides the rest. Nobody sets a card's size (F148). The group carries the card's name, so each button reads with its card.
 *
 * The eye and the phone are toggle buttons with a fixed name and `aria-pressed`; pressed = hidden, drawn inverted (CSS).
 * `data-g-nodrag` keeps presses and Space / Enter on the bar from starting the card's drag (noDrag.ts).
 */

import React from 'react';
import { ChevronLeft, ChevronRight, Eye, EyeOff, Smartphone } from 'lucide-react';
import { useT } from '../../../i18n/useT';

interface EditBarProps {
  /** The card's section id: `data-for`, so the page finds the bar again after a move. */
  forId: string;
  /** The card's name; names the group. */
  name: string;
  /** Position on the page: staggers the entrance. */
  index: number;
  first: boolean;
  last: boolean;
  /** `keepFocus`: the button had the focus, so it gets it back after the card moved. */
  onMove: (dir: -1 | 1, keepFocus: boolean) => void;
  hidden: boolean;
  hideLabel: string;
  onToggleHidden: () => void;
  mobileHidden: boolean;
  mobileLabel: string;
  onToggleMobileHidden: () => void;
}

export function EditBar({
  forId,
  name,
  index,
  first,
  last,
  onMove,
  hidden,
  hideLabel,
  onToggleHidden,
  mobileHidden,
  mobileLabel,
  onToggleMobileHidden,
}: EditBarProps) {
  const t = useT();
  const back = t('editBadge.moveLeftTitle');
  const forward = t('editBadge.moveRightTitle');

  function move(dir: -1 | 1, e: React.MouseEvent<HTMLButtonElement>) {
    onMove(dir, document.activeElement === e.currentTarget);
  }

  return (
    <div
      className="g-edit-bar"
      role="group"
      aria-label={name}
      data-g-nodrag=""
      data-for={forId}
      style={{ '--i': index } as React.CSSProperties}
    >
      <span className="g-edit-bar__space" />
      <button
        type="button"
        className="g-edit-bar__btn g-edit-bar__wide"
        data-move="-1"
        disabled={first}
        aria-label={back}
        title={back}
        onClick={(e) => move(-1, e)}
      >
        <ChevronLeft size={18} strokeWidth={2.25} aria-hidden="true" />
      </button>
      <button
        type="button"
        className="g-edit-bar__btn g-edit-bar__wide"
        data-move="1"
        disabled={last}
        aria-label={forward}
        title={forward}
        onClick={(e) => move(1, e)}
      >
        <ChevronRight size={18} strokeWidth={2.25} aria-hidden="true" />
      </button>
      <button
        type="button"
        className="g-edit-bar__btn"
        aria-pressed={hidden}
        aria-label={hideLabel}
        title={hideLabel}
        onClick={onToggleHidden}
      >
        {hidden ? <EyeOff size={17} strokeWidth={2} aria-hidden="true" /> : <Eye size={17} strokeWidth={2} aria-hidden="true" />}
      </button>
      <button
        type="button"
        className="g-edit-bar__btn"
        aria-pressed={mobileHidden}
        aria-label={mobileLabel}
        title={mobileLabel}
        onClick={onToggleMobileHidden}
      >
        <Smartphone size={16} strokeWidth={2} aria-hidden="true" />
      </button>
    </div>
  );
}
