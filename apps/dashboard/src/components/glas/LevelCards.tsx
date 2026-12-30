/** [fork] Cards in columns that end on one line, on a page without sections to edit (app/glas/useLevelGrid.ts places them). */

import type { ReactNode } from 'react';

/** By name, in the page's order; what is null is left out. */
export function LevelCards({ cards }: { cards: Record<string, ReactNode> }) {
  return (
    <div className="overview-grid">
      {Object.entries(cards).map(([id, card]) => card && <div key={id} className="overview-grid__cell" data-section={id}>{card}</div>)}
    </div>
  );
}
