/**
 * [fork] A battery's half year: the weekly means as a line in the ring's colour up to the charge now, dashed where
 * HAPulse calls a battery weak; weeks without a value leave a gap (core `batteryTrendLines`).
 */

import { useEffect, useRef, useState } from 'react';
import { batteryTrendLines, batteryTrendStart } from '@hapulse/core';
import type { BatteryWeek } from '@hapulse/core';
import { useLocale, useT } from '../../i18n/useT';
import type { RingTone } from '../glas/Ring';
import { seen } from '../glas/seen';
import { percentText } from './systemText';

const HEIGHT = 170;
const LABELS_H = 22;
const AXIS_W = 44;
/** the dot and half a rule's label fit above 100 % */
const TOP = 8;
const LOW = 20;

/** The first of each month, none so close to the end that its word would be cut. */
function months(start: number, end: number): number[] {
  const out: number[] = [];
  const first = new Date(start);
  for (let i = 1; ; i++) {
    const at = new Date(first.getFullYear(), first.getMonth() + i, 1).getTime();
    if (at >= end - 12 * 86_400_000) return out;
    out.push(at);
  }
}

export function BatteryTrendChart({ weeks, charge, tone }: { weeks: BatteryWeek[]; charge: number | null; tone: RingTone }) {
  const t = useT();
  const locale = useLocale();
  const box = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(0);
  useEffect(() => {
    const el = box.current;
    if (!el) return undefined;
    const ro = new ResizeObserver(() => setWidth(el.clientWidth));
    ro.observe(el);
    setWidth(el.clientWidth);
    return () => ro.disconnect();
  }, []);
  useEffect(() => seen(box.current), []); // the line draws itself once it is in view

  const now = Date.now();
  const start = batteryTrendStart(now);
  const right = Math.max(0, width - AXIS_W);
  const bottom = HEIGHT - LABELS_H;
  const x = (at: number) => (Math.max(0, at - start) / (now - start)) * right;
  const y = (v: number) => bottom - (v / 100) * (bottom - TOP);
  const lines = batteryTrendLines(weeks, charge, now).map((line) => line.map((p) => [x(p.t), y(p.v)] as const));
  const last = lines[lines.length - 1]?.slice(-1)[0];
  const path = (line: (readonly [number, number])[]) => line.map(([px, py]) => `${px.toFixed(1)},${py.toFixed(1)}`).join('L');
  const month = new Intl.DateTimeFormat(locale, { month: 'short' });

  return (
    <div ref={box} className="g-bat-trend" data-tone={tone} role="img" aria-label={t('system.batteries.chartAria')}>
      {right > 0 && (
        <svg width={width} height={HEIGHT} aria-hidden="true">
          {[0, 50, 100].map((v) => (
            <g key={v}>
              <line className="g-bat-trend__rule" data-base={v === 0 || undefined} x1={0} x2={right} y1={y(v)} y2={y(v)} />
              <text className="g-bat-trend__tick" x={right + 8} y={y(v) + 4}>{percentText(v, locale)}</text>
            </g>
          ))}
          {lines.map((line, i) => line.length > 1 && (
            <path key={i} className="g-bat-trend__area" d={`M${line[0]![0].toFixed(1)},${bottom}L${path(line)}L${line[line.length - 1]![0].toFixed(1)},${bottom}Z`} />
          ))}
          <line className="g-bat-trend__low" x1={0} x2={right} y1={y(LOW)} y2={y(LOW)} />
          {lines.map((line, i) => (line.length > 1
            ? <path key={i} className="g-bat-trend__line" d={`M${path(line)}`} />
            : <circle key={i} className="g-bat-trend__dot" cx={line[0]![0]} cy={line[0]![1]} r={2.5} />))}
          {last && <circle className="g-bat-trend__dot" cx={last[0]} cy={last[1]} r={4.5} />}
          {months(start, now).map((at) => (
            <text key={at} className="g-bat-trend__tick" x={x(at)} y={HEIGHT - 5}>{month.format(at)}</text>
          ))}
        </svg>
      )}
    </div>
  );
}
