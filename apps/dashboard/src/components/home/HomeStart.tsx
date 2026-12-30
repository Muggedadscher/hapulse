/**
 * [fork] The overview while the home is on its way, as in the native app (OverviewStart.swift): the page's shape in grey
 * where the weather, the chips and the cards come; the greeting above is the real one. It breathes a little, with
 * reduced motion it stands still. Looks: styles/glas/home-start.css.
 */

import { useEffect, useLayoutEffect, useRef, useState, type RefObject } from 'react';
import { ChevronRight } from 'lucide-react';
import { useT } from '../../i18n/useT';
import { lastOverview } from '../../lib/lastOverview';

/** The words' widths in a chip; enough chips for the widest screen, the row is cut at its edge. */
const CHIPS = Array.from({ length: 12 }, (_, i) => [53, 40, 58, 46][i % 4]!);

function Bar({ width, height }: { width?: number; height: number }) {
  return <span className="g-start__bar" style={{ width, height }} />;
}

/** The heading above a card: the main room's from the last time, the others grey. */
function Head({ title }: { title?: string | undefined }) {
  return (
    <div className="g-card-head g-card-head--home">
      <span className="g-card-head__title g-start__title">
        {title ? (
          <span className="g-start__name">
            <span className="g-card-head__text">{title}</span>
            <ChevronRight className="g-card-head__chevron" size={16} strokeWidth={2.5} />
          </span>
        ) : (
          <Bar width={120} height={18} />
        )}
      </span>
    </div>
  );
}

function Rows() {
  return (
    <div className="g-start__card">
      {[150, 118, 136].map((width) => (
        <div key={width} className="g-start__line">
          <span className="g-start__dot g-start__dot--row" />
          <Bar width={width} height={12} />
          <Bar width={44} height={12} />
        </div>
      ))}
    </div>
  );
}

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

/** `heroClass`: the main room as wide as it will be, so the page does not jump. `leaving`: the place
 *  it stood at, while it fades away over the page. */
export function HomeStart({ heroClass, leaving = null }: { heroClass: string; leaving?: number | null }) {
  const t = useT();
  const { room } = lastOverview();
  return (
    <div
      className={leaving === null ? 'g-start' : 'g-start g-start--leaving'}
      {...(leaving === null ? { role: 'status', 'aria-label': t('onboarding.connecting') } : { 'aria-hidden': true, style: { top: leaving } })}
    >
      <div className="g-start__shapes" aria-hidden="true">
        <div className="g-start__chips">
          {CHIPS.map((width, i) => (
            <span key={i} className="g-start__chip">
              <span className="g-start__dot" />
              <span className="g-start__words">
                <Bar width={width} height={9} />
                <Bar width={width - 17} height={9} />
              </span>
            </span>
          ))}
        </div>
        <div className="overview-grid">
          <div className={`overview-grid__cell ${heroClass}`}>
            <div>
              <Head title={room} />
              <div className="g-start__card">
                <div className="g-start__line g-start__line--about">
                  <Bar width={142} height={12} />
                  <Bar width={82} height={32} />
                  <Bar width={80} height={32} />
                </div>
                <div className="g-start__line g-start__line--controls">
                  <Bar width={130} height={44} />
                  <Bar width={138} height={44} />
                  <Bar width={44} height={44} />
                </div>
              </div>
            </div>
          </div>
          {[0, 1, 2, 3].map((i) => (
            <div key={i} className="overview-grid__cell g-start__cell">
              <div>
                <Head />
                <Rows />
              </div>
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}
