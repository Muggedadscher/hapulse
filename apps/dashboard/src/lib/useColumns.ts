/** [fork] How many columns of at least 290 fit beside each other, four at most; taller than wide (a tablet upright) two. */

import { useLayoutEffect, useState } from 'react';
import type { RefObject } from 'react';

const NARROWEST = 290;
const GAP = 20;

export function useColumns(ref: RefObject<HTMLElement | null>): number {
  const [columns, setColumns] = useState(1);
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return undefined;
    const read = () => {
      const fit = Math.floor((el.clientWidth + GAP) / (NARROWEST + GAP));
      setColumns(Math.max(1, Math.min(fit, window.innerHeight > window.innerWidth ? 2 : 4)));
    };
    read();
    const ro = new ResizeObserver(read);
    ro.observe(el);
    return () => ro.disconnect();
  }, [ref]);
  return columns;
}
