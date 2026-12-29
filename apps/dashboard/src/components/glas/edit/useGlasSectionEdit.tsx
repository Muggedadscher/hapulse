/**
 * [fork] Glas edit mode of a page with cards (plans docs/glas/PLAN-ETAPPE-4.md K78, PLAN-ETAPPE-5.md K96): the bar
 * above each card (EditBar), shared by the overview and the pages with a card grid.
 *
 * Only ‹ › with the focus kept on the button live here; the pages hand in their handlers for the eye, the phone and the
 * order. How large a card is, nobody sets (F148): the page fixes its columns, its height is its content's.
 */

import React, { useLayoutEffect, useRef } from 'react';
import { EditBar } from './EditBar';

interface GlasSectionEditOptions {
  /** The cards shown in edit mode, in order: ‹ › move among them. */
  visibleIds: readonly string[];
  /** Writes a new order (the page's own reorder). */
  onReorder: (ids: string[]) => void;
  /** The card's name: the bar's group. */
  nameOf: (id: string) => string;
}

/** What the bar of one card shows. */
export interface SectionBarProps {
  hidden: boolean;
  hideLabel: string;
  onToggleHidden: () => void;
  mobileHidden: boolean;
  mobileLabel: string;
  onToggleMobileHidden: () => void;
}

export interface GlasSectionEdit {
  /** The bar above a card. */
  renderBar: (id: string, bar: SectionBarProps) => React.ReactNode;
}

export function useGlasSectionEdit(o: GlasSectionEditOptions): GlasSectionEdit {
  const moveFocus = useRef<{ id: string; dir: -1 | 1 } | null>(null);

  // A moved card's DOM node can be re-inserted, which drops the focus: give it back (the other arrow at an end).
  useLayoutEffect(() => {
    const pending = moveFocus.current;
    if (!pending) return;
    moveFocus.current = null;
    const bar = document.querySelector(`.g-edit-bar[data-for="${CSS.escape(pending.id)}"]`);
    const same = bar?.querySelector<HTMLButtonElement>(`[data-move="${pending.dir}"]`);
    const other = bar?.querySelector<HTMLButtonElement>(`[data-move="${-pending.dir}"]`);
    const target = same && !same.disabled ? same : other;
    if (!target || document.activeElement === target) return;
    target.focus({ preventScroll: true });
    target.scrollIntoView({ block: 'nearest' });
  });

  // ‹ ›: one place earlier or later among the cards shown in edit mode.
  function handleMove(id: string, dir: -1 | 1, keepFocus: boolean) {
    const ids = o.visibleIds;
    const from = ids.indexOf(id);
    const to = from + dir;
    if (from < 0 || to < 0 || to >= ids.length) return;
    const next = [...ids];
    next.splice(from, 1);
    next.splice(to, 0, id);
    moveFocus.current = keepFocus ? { id, dir } : null;
    o.onReorder(next);
  }

  function renderBar(id: string, bar: SectionBarProps): React.ReactNode {
    const index = o.visibleIds.indexOf(id);
    return (
      <EditBar
        forId={id}
        name={o.nameOf(id)}
        index={index}
        first={index === 0}
        last={index === o.visibleIds.length - 1}
        onMove={(dir, keepFocus) => handleMove(id, dir, keepFocus)}
        hidden={bar.hidden}
        hideLabel={bar.hideLabel}
        onToggleHidden={bar.onToggleHidden}
        mobileHidden={bar.mobileHidden}
        mobileLabel={bar.mobileLabel}
        onToggleMobileHidden={bar.onToggleMobileHidden}
      />
    );
  }

  return { renderBar };
}
