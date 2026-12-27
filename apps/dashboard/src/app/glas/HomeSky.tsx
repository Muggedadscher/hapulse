/**
 * [fork] The sky over the overview's top (GLAS-DESIGN §7.4, as in the native app): two colours of the time of day that
 * run out into the page's ground. It stays while the page scrolls and reaches behind the sidebar and the head row; the
 * browser's bar takes its top colour. The colours are `--g-sky-*` (glasAppearance.ts, from core `DAY_SKY`).
 */

import { useLayoutEffect } from 'react';
import { dayPart } from '@hapulse/core';
import { useNow } from '../../lib/useNow';
import { setSkyThemeColor } from '../../theme/glasAppearance';

export function HomeSky() {
  const part = dayPart(new Date(useNow(60_000, true)).getHours());
  useLayoutEffect(() => {
    setSkyThemeColor(part);
    return () => setSkyThemeColor(null);
  }, [part]);
  return <div className="g-sky" data-part={part} aria-hidden="true" />;
}
