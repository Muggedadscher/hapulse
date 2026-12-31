/**
 * [fork] The last line of a list that shows only as many rows as fit beside the other cards (app/glas/useLevelGrid.ts):
 * how many are left, a tap shows them all. It stands right after the list (`data-level="rows"` with `data-level-rest`) and
 * is seen only while rows are left out (styles/glas/level.css), so never where the page has one column.
 */

import { useLayoutEffect, useRef, useState } from 'react';
import { flushSync } from 'react-dom';
import { useT } from '../../i18n/useT';

/** Its height, the same as in level.css: the hook counts with it before it is seen. */
export const LEVEL_REST = 50;

export function LevelRest({ count, onAll }: { count: number; onAll: () => void }) {
  const t = useT();
  const ref = useRef<HTMLButtonElement>(null);
  const [shown, setShown] = useState(count);
  useLayoutEffect(() => {
    const list = ref.current?.previousElementSibling as HTMLElement | null | undefined;
    if (!list) return undefined;
    const read = () => Number(list.dataset.gRows ?? Infinity);
    setShown(read());
    // before the paint, so the number never stands there wrong
    const mo = new MutationObserver(() => flushSync(() => setShown(read())));
    mo.observe(list, { attributes: true, attributeFilter: ['data-g-rows'] });
    return () => mo.disconnect();
  }, []);
  return (
    <button ref={ref} type="button" className="g-level-rest" onClick={onAll}>
      {t('system.batteries.more', { count: Math.max(0, count - shown) })}
    </button>
  );
}
