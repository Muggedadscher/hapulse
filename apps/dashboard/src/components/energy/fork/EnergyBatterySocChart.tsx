/**
 * [fork] The battery's charge as a line (EnergyBattery.tsx: today on the card; EnergyBatteryHistory.tsx: the last 24
 * hours or 7 days in the window): the area under it, rules at 0/50/100 %, the reserve as a dashed line, the time labels
 * under it. The chart takes its box's height (CSS), so a card beside a taller one has no empty space under it; the line
 * leaves out the sensors' whole-percent steps, which a tall chart would show as teeth. Moved out of EnergyBattery.tsx.
 */

import { GreyArea } from '../../glas/Grey';
import { useEffect, useRef, useState } from 'react';
import { simplifyLine } from '@hapulse/core';
import { useLocale, useT } from '../../../i18n/useT';
import { ScrubBubble, useChartScrub } from '../../glas/ChartScrub';
import { seen } from '../../glas/seen';

/** the chart's least height (without the hour labels); it grows with the card */
const CHART_H = 96;
const LABELS_H = 22;
/** the line leaves out readings within this many percentage points of it: the sensors' whole-percent steps (core simplifyLine) */
const LINE_TOLERANCE = 1.5;
const AXIS_W = 44;
/** [fork] with a reserve: room for its word in the axis column, and a regular label closer than this (points) is left out */
const AXIS_W_RESERVE = 54;
const RESERVE_TICK_GAP = 12;

/** The reading closest in time; the readings are in order. */
function nearest<P extends { t: number }>(points: P[], ms: number): P | undefined {
  const i = points.findIndex((p) => p.t >= ms);
  const after = i < 0 ? undefined : points[i];
  const before = i < 0 ? points[points.length - 1] : points[i - 1];
  if (!after || !before) return after ?? before;
  return ms - before.t < after.t - ms ? before : after;
}

/** Local midnight today and tomorrow (23 or 25 hours apart on a DST day). */
export function dayBounds(now: Date): [number, number] {
  const y = now.getFullYear();
  const m = now.getMonth();
  const d = now.getDate();
  return [new Date(y, m, d).getTime(), new Date(y, m, d + 1).getTime()];
}

/** [fork] Another span than today (the window's history): its bounds, its time labels and its accessible name. */
export interface SocChartRange {
  start: number;
  end: number;
  ticks: { t: number; label: string }[];
  aria: string;
}

export function SocChart({
  points,
  nowSoc,
  now,
  reserve,
  range,
  className,
  waits = false,
}: {
  points: { t: number; v: number }[];
  nowSoc: number | null;
  now: number;
  reserve: number | null;
  range?: SocChartRange;
  className?: string;
  /** the readings are still to come: a grey area in the line's place, up to now */
  waits?: boolean;
}) {
  const t = useT();
  const locale = useLocale();
  const box = useRef<HTMLDivElement>(null);
  const [size, setSize] = useState({ width: 0, height: 0 });
  useEffect(() => {
    const el = box.current;
    if (!el) return undefined;
    // the box takes the card's free height (CSS); the drawing sits on it, so it never makes the box grow
    const read = () => setSize((cur) => (cur.width === el.clientWidth && cur.height === el.clientHeight ? cur : { width: el.clientWidth, height: el.clientHeight }));
    read();
    const ro = new ResizeObserver(read);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  useEffect(() => seen(box.current), []); // the line draws itself once it is in view
  const { width } = size;
  const chartH = Math.max(CHART_H, size.height - LABELS_H);
  const [start, end] = range ? [range.start, range.end] : dayBounds(new Date(now));
  // today only (or the range): after midnight the last load is yesterday's until the next one
  const today = points.filter((p) => p.t >= start && p.t < now);
  const all = nowSoc === null ? today : [...today, { t: now, v: nowSoc }];
  // the reserve's label sits in the axis column, which needs a little more room for the word
  const axisW = reserve === null ? AXIS_W : AXIS_W_RESERVE;
  const cw = Math.max(0, width - axisW);
  const x = (ms: number) => ((ms - start) / (end - start)) * cw;
  const y = (v: number) => chartH - (Math.max(0, Math.min(100, v)) / 100) * chartH;
  const pct = (v: number) => new Intl.NumberFormat(locale, { style: 'percent', maximumFractionDigits: 0 }).format(v / 100);
  const hour = new Intl.DateTimeFormat(locale, { hour: 'numeric' });
  const day = new Date(start);
  const ticks = range?.ticks ?? [0, 6, 12, 18].map((h) => {
    const ms = new Date(day.getFullYear(), day.getMonth(), day.getDate(), h).getTime();
    return { t: ms, label: hour.format(ms) };
  });
  const last = waits ? undefined : all[all.length - 1];
  const drawn = simplifyLine(all, LINE_TOLERANCE);
  const line = drawn.map((p) => `${x(p.t).toFixed(1)},${y(p.v).toFixed(1)}`);
  // the reading under the finger or the mouse
  const { x: over, handlers } = useChartScrub();
  const hit = waits || over === null || cw === 0 ? undefined : nearest(all, start + (Math.min(over, cw) / cw) * (end - start));
  const moment = new Intl.DateTimeFormat(locale, {
    hour: '2-digit',
    minute: '2-digit',
    ...(end - start > 26 * 3_600_000 ? { weekday: 'short' as const } : {}),
  });
  const label = range ? range.aria : last ? t('energy.battery.chartAria', { value: pct(last.v) }) : t('energy.battery.noData');
  return (
    <div ref={box} className={className ? `en-bat__chart g-scrub ${className}` : 'en-bat__chart g-scrub'} {...(range ? {} : { 'data-level': 'area', 'data-level-more': 40 })} {...handlers} role="img" aria-label={label}>
      {width > axisW && (
        <svg width={width} height={chartH + LABELS_H} aria-hidden="true">
          {[0, 50, 100].map((p) => (
            <g key={p}>
              <line className={p ? 'en-bat__rule' : 'en-bat__rule en-bat__rule--base'} x1={0} x2={cw} y1={y(p)} y2={y(p)} />
              {p > 0 && (reserve === null || Math.abs(p - reserve) >= RESERVE_TICK_GAP) && (
                <text className="en-bat__tick" x={cw + 6} y={y(p) + 4}>
                  {pct(p)}
                </text>
              )}
            </g>
          ))}
          {reserve !== null && (
            <g className="en-bat__reserve">
              <line className="en-bat__reserve-line" x1={0} x2={cw} y1={y(reserve)} y2={y(reserve)} />
              {/* in the axis column like the other lines' labels */}
              <text className="en-bat__reserve-label" x={cw + 6} y={y(reserve) + 4}>
                {t('energy.battery.reserveLine')}
              </text>
            </g>
          )}
          {last && line.length > 1 && (
            <>
              <path className="en-bat__area" d={`M${x(drawn[0]!.t)},${chartH}L${line.join('L')}L${x(last.t)},${chartH}Z`} />
              <path className="en-bat__line" d={`M${line.join('L')}`} />
            </>
          )}
          {last && x(last.t) + 4 < cw && (
            <line className="en-bat__rest" x1={x(last.t) + 4} x2={cw} y1={chartH - 1.5} y2={chartH - 1.5} />
          )}
          {last && <circle className="en-bat__dot" cx={x(last.t)} cy={y(last.v)} r={4} />}
          {hit && (
            <>
              <line className="en-bat__hit" x1={x(hit.t)} x2={x(hit.t)} y1={0} y2={chartH} />
              <circle className="en-bat__hit-dot" cx={x(hit.t)} cy={y(hit.v)} r={5} />
            </>
          )}
          {ticks.map((tick) => (
            <text key={tick.t} className="en-bat__tick" x={x(tick.t)} y={chartH + 18}>
              {tick.label}
            </text>
          ))}
        </svg>
      )}
      {waits && cw > 0 && <div className="en-bat__wait" style={{ width: Math.min(cw, x(now)), height: chartH }}><GreyArea /></div>}
      {hit && <ScrubBubble x={x(hit.t)} width={width} when={moment.format(hit.t)} value={pct(Math.round(hit.v))} />}
    </div>
  );
}
