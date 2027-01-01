/**
 * [fork] The grey shapes of what is still loading, with a light running through them, as in the native app (Grey.swift,
 * PagePlaceholder.swift). A text that is known stands there for real, a value keeps its place with `waits()`; a whole page
 * that is still to come: app/PageWaiting.tsx. Looks: styles/glas/waits.css.
 */

import type { CSSProperties } from 'react';
import { useT } from '../../i18n/useT';

/** Of a chart's height; the app has the same row (`HPGreyColumns.heights`). */
export const GREY_COLUMNS = [0.42, 0.64, 0.5, 0.78, 0.58, 0.34, 0.7];
/** The widths of names in a list. */
export const GREY_NAMES = [150, 118, 176, 132];
/** The height of an area below its line, from left to right; the app has the same (`HPGreyArea`). */
export const GREY_AREA = [0.44, 0.52, 0.7, 0.62, 0.48, 0.58, 0.8, 0.72, 0.6];

const areaPath = (() => {
  const points: string[] = [];
  const steps = 6, last = GREY_AREA.length - 1;
  for (let i = 0; i <= last * steps; i++) {
    const at = Math.min(last - 1, Math.floor(i / steps)), part = i / steps - at;
    const eased = part * part * (3 - 2 * part);
    const height = GREY_AREA[at]! + (GREY_AREA[at + 1]! - GREY_AREA[at]!) * eased;
    points.push(`${((i / (last * steps)) * 100).toFixed(2)}% ${((1 - height) * 100).toFixed(2)}%`);
  }
  return `polygon(0 100%, ${points.join(', ')}, 100% 100%)`;
})();

/** What is loading, for those who hear the page. */
export const Loading = ({ text }: { text?: string | undefined }) => {
  const t = useT();
  return <p className="g-waits-said" role="status">{text ?? t('common.loading')}</p>;
};

/** A line of text. */
export const GreyLine = ({ width, height = 12 }: { width?: number | string; height?: number }) => (
  <span className="g-grey g-grey--line" style={{ width, height }} aria-hidden="true" />
);

/** A line of text that is as high as its place's own font makes it. */
export const GreyText = ({ width }: { width: number | string }) => (
  <span className="g-grey g-grey--text" style={{ width }} aria-hidden="true" />
);

/** A symbol or a picture of a person. */
export const GreyDot = ({ size = 34 }: { size?: number }) => (
  <span className="g-grey g-grey--dot" style={{ width: size, height: size }} aria-hidden="true" />
);

export const GreyRing = ({ size, line }: { size: number; line: number }) => (
  <span className="g-grey g-grey--ring" style={{ width: size, height: size, '--g-grey-line': `${line}px` } as CSSProperties} aria-hidden="true" />
);

/** A section's heading. */
export const GreyHead = () => <div className="g-grey-head" aria-hidden="true"><GreyLine width={120} height={18} /></div>;

/** The area below the line of a chart. */
export const GreyArea = ({ height = '100%' }: { height?: number | string }) => (
  <span className="g-grey g-grey--area" style={{ height, clipPath: areaPath }} aria-hidden="true" />
);

/** The columns of a chart: fills the place it lies in. */
export const GreyColumns = ({ count, gap, widest, radius = 4 }: { count: number; gap: number; widest?: number; radius?: number }) => (
  <span className="g-grey-columns" style={{ gap }} aria-hidden="true">
    {Array.from({ length: count }, (_, i) => (
      <span key={i}>
        <span className="g-grey" style={{ height: `${GREY_COLUMNS[i % GREY_COLUMNS.length]! * 100}%`, maxWidth: widest, borderRadius: `${radius}px ${radius}px 0 0` }} />
      </span>
    ))}
  </span>
);

/** The rows of a list: symbol, name, value. `bare`: in a card that stands there already. */
export function GreyRows({ count, height = 52, sub, bare, dot = 32, value = true }: {
  count: number; height?: number; sub?: boolean; bare?: boolean; dot?: number; value?: boolean;
}) {
  return (
    <div className={bare ? 'g-grey-rows' : 'g-grey-rows g-grey-card'} aria-hidden="true">
      {Array.from({ length: count }, (_, i) => (
        <div key={i} className="g-grey-row" style={{ minHeight: height }}>
          {dot > 0 && <GreyDot size={dot} />}
          <span className="g-grey-words">
            <GreyLine width={GREY_NAMES[i % 4]!} />
            {sub && <GreyLine width={GREY_NAMES[(i + 1) % 4]! * 0.6} height={9} />}
          </span>
          {value && <GreyLine width={40} />}
        </div>
      ))}
    </div>
  );
}
