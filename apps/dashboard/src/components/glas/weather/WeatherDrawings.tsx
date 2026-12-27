/**
 * [fork] The pictures of the weather window (the native app's `WeatherParts.swift`). Each stands beside the same facts in
 * words, so a screen reader skips the drawing. They draw themselves once when they appear (styles/glas/weather.css).
 */

import { useEffect, useId, useRef } from 'react';
import type { CSSProperties } from 'react';
import type { SunTimes, WeatherBar } from '@hapulse/core';

const vars = (v: Record<`--${string}`, string | number>) => v as CSSProperties;

// ---- Hours ----

/** The width of an hour's column, also in weather.css. */
const COLUMN = 52;
const CURVE = 46;

/** The temperature as one soft line through the middle of each column; the dot is the running hour. */
export function HoursCurve({ values }: { values: readonly number[] }) {
  const lo = Math.min(...values);
  const hi = Math.max(...values);
  // at least three degrees high, so that half a degree does not look like a mountain
  const span = Math.max(hi - lo, 3);
  const top = (hi + lo + span) / 2;
  const points = values.map((v, i) => [(i + 0.5) * COLUMN, 7 + ((top - v) / span) * (CURVE - 14)] as const);
  const [first] = points;
  if (!first) return null;
  const line = points.slice(1).reduce((d, [x, y], i) => {
    const [px, py] = points[i]!;
    const mid = (px + x) / 2;
    return `${d}C${mid} ${py.toFixed(1)} ${mid} ${y.toFixed(1)} ${x} ${y.toFixed(1)}`;
  }, `M${first[0]} ${first[1].toFixed(1)}`);
  return (
    <svg className="g-wx-curve" width={values.length * COLUMN} height={CURVE} aria-hidden="true">
      <path d={line} pathLength={1} />
      <circle cx={first[0]} cy={first[1]} r={5.5} />
    </svg>
  );
}

// ---- Days ----

/** A day's lowest to highest temperature on the span of all days, cool to warm; the dot is the temperature now. */
export function TemperatureBar({ bar, index }: { bar: WeatherBar; index: number }) {
  return (
    <span className="g-wx-bar" style={vars({ '--from': bar.from, '--to': bar.to, '--i': index })} aria-hidden="true">
      <span className="g-wx-bar__range" />
      {bar.now !== null && <span className="g-wx-bar__now" style={vars({ '--at': bar.now })} />}
    </span>
  );
}

// ---- Sun ----

const DAY_MS = 86_400_000;
const ARC = 104;

/** The sun's way over the day: a wave, yellow while it is above the horizon, with the sun where it stands now. */
export function SunArc({ sun, now }: { sun: SunTimes; now: number }) {
  const id = useId();
  const dot = useRef<HTMLSpanElement>(null);
  const start = new Date(now).setHours(0, 0, 0, 0);
  const next = new Date(start);
  next.setDate(next.getDate() + 1);
  // the day the clocks change has 23 or 25 hours
  const day = next.getTime() - start || DAY_MS;
  const share = (at: number) => (at - start) / day;
  const rise = share(sun.rise);
  const set = share(sun.set);
  const at = share(now);
  const y = (t: number) => ARC / 2 - (ARC / 2 - 10) * Math.cos((t - (rise + set) / 2) * 2 * Math.PI);
  const wave = Array.from({ length: 97 }, (_, i) => `${i === 0 ? 'M' : 'L'}${((i / 96) * 1000).toFixed(1)} ${y(i / 96).toFixed(2)}`).join('');
  const horizon = y(rise);
  const up = at >= rise && at <= set;
  const place = (t: number) => ({ left: `${t * 100}%`, top: `${y(t)}px` });

  // by day the sun runs along the wave from its rise to where it stands, once
  useEffect(() => {
    if (!up || window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const steps = Array.from({ length: 25 }, (_, i) => place(rise + ((at - rise) * i) / 24));
    dot.current?.animate(steps, { duration: 1200, easing: 'ease-out' });
    // eslint-disable-next-line react-hooks/exhaustive-deps -- once, when the drawing appears
  }, []);

  return (
    <div className="g-wx-sun" aria-hidden="true">
      <svg viewBox={`0 0 1000 ${ARC}`} preserveAspectRatio="none">
        <clipPath id={id}><rect width="1000" height={horizon} /></clipPath>
        <path className="g-wx-sun__night" d={wave} />
        <path className="g-wx-sun__day" d={wave} clipPath={`url(#${id})`} />
      </svg>
      <span className="g-wx-sun__horizon" style={{ top: horizon }} />
      <span ref={dot} className="g-wx-sun__dot" data-up={up || undefined} style={place(at)} />
    </div>
  );
}

// ---- Wind ----

/** A compass with an arrow the way the wind blows; `letters`: north, east, south, west. */
export function Compass({ bearing, letters }: { bearing: number; letters: readonly string[] }) {
  return (
    <svg className="g-wx-compass" width="66" height="66" viewBox="-33 -33 66 66" aria-hidden="true">
      <circle r="31.5" />
      {letters.map((letter, i) => (
        <text key={i} x={Math.sin((i * Math.PI) / 2) * 20} y={-Math.cos((i * Math.PI) / 2) * 20}>{letter}</text>
      ))}
      {/* head and tail at the rim, open in the middle where the letters stand */}
      <g style={vars({ '--turn': `${bearing + 180}deg` })}>
        <path d="M0-26 4.5-16H1.25v10h-2.5v-10H-4.5Z" />
        <rect x="-1.25" y="7" width="2.5" height="18" rx="1.25" />
      </g>
    </svg>
  );
}

// ---- UV ----

/** The UV index on its scale from green to purple, 0…11 and more. */
export function UvScale({ index }: { index: number }) {
  return <span className="g-wx-uv" style={vars({ '--at': Math.min(1, Math.max(0, index / 11)) })} aria-hidden="true"><span /></span>;
}
