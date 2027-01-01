/**
 * [fork] The overview while the home is on its way, as in the native app (OverviewStart.swift): the page's shape in grey
 * where the weather, the chips and the cards come, as they stood here the last time; the greeting above is the real one. A light runs through
 * them (components/glas/Grey.tsx). Looks: styles/glas/home-start.css.
 */

import { useEffect, useLayoutEffect, useRef, useState, type RefObject } from 'react';
import { useT } from '../../i18n/useT';
import { Kept } from '../../app/PageKept';
import { GreyDot, GreyHead, GreyLine, GreyRows } from '../glas/Grey';

/** The words' widths in a chip; enough chips for the widest screen, the row is cut at its edge. */
const CHIPS = Array.from({ length: 12 }, (_, i) => [53, 40, 58, 46][i % 4]!);

/** Where the shapes still fade away over the page that has just come (`.g-start--leaving`, state.css): the
 *  place they stood at, or null. */
export function useStartLeaving(page: RefObject<HTMLElement | null>, started: boolean): number | null {
  const [gone, setGone] = useState(started);
  const top = useRef<number | null>(null);
  useLayoutEffect(() => {
    const shapes = started ? null : page.current?.querySelector('.g-start');
    if (shapes) top.current = shapes.getBoundingClientRect().top - page.current!.getBoundingClientRect().top;
  });
  useEffect(() => {
    if (!started) {
      setGone(false);
      return undefined;
    }
    const timer = window.setTimeout(() => setGone(true), FADE_MS);
    return () => window.clearTimeout(timer);
  }, [started]);
  return started && !gone ? top.current : null;
}

/** a little longer than the fade, which starts with the page's first frame */
const FADE_MS = 400;

/** `leaving`: the place it stood at, while it fades away over the page. */
export function HomeStart({ leaving = null }: { leaving?: number | null }) {
  const t = useT();
  return (
    <div
      className={leaving === null ? 'g-start' : 'g-start g-start--leaving'}
      {...(leaving === null ? { role: 'status', 'aria-label': t('onboarding.connecting') } : { 'aria-hidden': true, style: { top: leaving } })}
    >
      <div aria-hidden="true"><Kept path="/">
        <div className="g-start__chips">
          {CHIPS.map((width, i) => (
            <span key={i} className="g-start__chip">
              <GreyDot size={40} />
              <span className="g-start__words">
                <GreyLine width={width} height={9} />
                <GreyLine width={width - 17} height={9} />
              </span>
            </span>
          ))}
        </div>
        <div className="overview-grid">
          {[0, 1, 2, 3].map((i) => (
            <div key={i} className="overview-grid__cell g-start__cell">
              <div>
                <GreyHead />
                <GreyRows count={3} height={50} />
              </div>
            </div>
          ))}
        </div>
      </Kept></div>
    </div>
  );
}
