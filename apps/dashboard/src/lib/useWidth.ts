/** [fork] How wide an element is inside, known before the first paint. `shown`: it is in the document now. */

import { useLayoutEffect, useState } from 'react';
import type { RefObject } from 'react';

export function useWidth(ref: RefObject<HTMLElement | null>, shown = true): number {
  const [width, setWidth] = useState(0);
  useLayoutEffect(() => {
    const el = ref.current;
    if (!shown || !el) return undefined;
    const read = () => {
      const { paddingLeft, paddingRight } = getComputedStyle(el);
      setWidth(el.clientWidth - (parseFloat(paddingLeft) || 0) - (parseFloat(paddingRight) || 0));
    };
    read();
    const ro = new ResizeObserver(read);
    ro.observe(el);
    return () => ro.disconnect();
  }, [ref, shown]);
  return width;
}
