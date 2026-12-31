/** [fork] How many columns the page's card grid has right now (the CSS decides that by the page's width). */

import { useLayoutEffect, useState } from 'react';
import type { RefObject } from 'react';

/** `shown`: the page has its grid now (else the last count stays). */
export function useGridColumns(root: RefObject<HTMLElement | null>, shown: boolean): number {
  const [columns, setColumns] = useState(1);
  useLayoutEffect(() => {
    const page = root.current;
    if (!shown || !page) return undefined;
    const read = () => {
      const grid = page.querySelector('.overview-grid');
      // columns that end on one line (app/glas/useLevelGrid.ts) are no CSS grid, and two at least
      if (grid) setColumns(grid.hasAttribute('data-g-level') ? 2 : getComputedStyle(grid).gridTemplateColumns.split(' ').length);
    };
    read();
    const ro = new ResizeObserver(read);
    ro.observe(page);
    return () => ro.disconnect();
  }, [root, shown]);
  return columns;
}
