/**
 * [fork] The sky over the overview's top (GLAS-DESIGN §7.4, as in the native app): two colours of the time of day that
 * run out into the page's ground. It stays while the page scrolls and reaches behind the sidebar and the head row; the
 * browser's bar takes its top colour. `data-g-sky` on the root names the part of the day, for the sky and for the scroll
 * edge that lies over it (titles.css). The colours are `--g-sky-*` (glasAppearance.ts, from core `DAY_SKY`).
 */

import { useLayoutEffect } from 'react';
import { dayPart } from '@hapulse/core';
import { useNow } from '../../lib/useNow';
import { setSkyThemeColor } from '../../theme/glasAppearance';

export function HomeSky() {
  const part = dayPart(new Date(useNow(60_000, true)).getHours());
  useLayoutEffect(() => {
    const root = document.documentElement;
    root.setAttribute('data-g-sky', part);
    setSkyThemeColor(part);
    return () => {
      root.removeAttribute('data-g-sky');
      setSkyThemeColor(null);
    };
  }, [part]);
  return <div className="g-sky" aria-hidden="true" />;
}
