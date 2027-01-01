import React, { useLayoutEffect, useRef, useState } from 'react';
import { dayPart, greetingName, homeName } from '@hapulse/core';
import type { DayPart, HassEntityMap } from '@hapulse/core';
import { useConnectionStore } from '../../stores/connectionStore';
import { useSettingsStore } from '../../stores/settingsStore';
import { useLocale, useT, type TKey } from '../../i18n/useT';
import { lastOverview } from '../../lib/lastOverview'; // [fork]
import { useNow } from '../../lib/useNow';
import { WeatherLine } from '../glas/WeatherLine'; // [fork]
import { GreyLine } from '../glas/Grey'; // [fork]
import './home.css';

const GREETING: Record<DayPart, TKey> = {
  morning: 'home.greeting.morning',
  day: 'home.greeting.afternoon',
  evening: 'home.greeting.evening',
};

/** How the greeting fits on its line: as it is, smaller, or without the name. */
type Fit = 'full' | 'small' | 'short';

let ruler: CanvasRenderingContext2D | null | undefined;

/** The width of `text` in the element's own font, without touching the page. */
function textWidth(el: HTMLElement, text: string, size: number): number {
  ruler ??= document.createElement('canvas').getContext('2d');
  if (!ruler) return 0;
  const style = getComputedStyle(el);
  ruler.font = `${style.fontWeight} ${size}px ${style.fontFamily}`;
  return ruler.measureText(text).width + (parseFloat(style.letterSpacing) || 0) * text.length;
}

/** [fork] The overview's head, as in the native app: the date, the greeting by the time of day and the weather. The
 *  home's name stands in the small title once the greeting has scrolled away (GlasRuntime reads `data-g-edge-title`). */
export function HomeTitle({ entities }: { entities: HassEntityMap }) {
  const t = useT();
  const locale = useLocale();
  const appName = useSettingsStore((s) => s.appName);
  const user = useConnectionStore((s) => s.currentUser);
  const now = new Date(useNow(60_000, true));
  const loaded = Object.keys(entities).length > 0;
  const greeting = t(GREETING[dayPart(now.getHours())]);
  const name = loaded ? greetingName(user, entities) : lastOverview().name; // [fork] at the start: whom it greeted last
  const full = name ? t('home.greeting.withName', { greeting, name }) : greeting;

  const ref = useRef<HTMLHeadingElement>(null);
  const [fit, setFit] = useState<Fit>('full');
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return undefined;
    const measure = () => {
      const width = el.clientWidth;
      if (width === 0) return;
      setFit(textWidth(el, full, 28) <= width ? 'full' : textWidth(el, full, 22) <= width ? 'small' : 'short');
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  }, [full]);

  return (
    <div className="home-title">
      <p className="home-title__date">
        {new Intl.DateTimeFormat(locale, { weekday: 'long', day: 'numeric', month: 'long' }).format(now)}
      </p>
      <h1
        ref={ref}
        className={`home-title__greeting${fit === 'small' ? ' home-title__greeting--small' : ''}`}
        data-g-edge-title={loaded ? homeName(entities, appName) : ''}
      >
        {fit === 'short' ? greeting : full}
      </h1>
      {loaded ? <WeatherLine /> : <span className="g-start-weather" aria-hidden="true"><GreyLine width={158} height={15} /></span>}
    </div>
  );
}
