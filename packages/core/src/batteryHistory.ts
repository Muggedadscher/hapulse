/**
 * [fork] The battery's past in phases (charging, discharging, resting), for the history in the battery's window: when it
 * discharged, when it reached its reserve and when it charged again (Papa, 16.12.2026: "Kann man den Zeitpunkt sehen,
 * zu welcher Zeit sich die Batterie entladen hat?"). DOM-free; tested in scripts/smoke.mjs.
 *
 * The charge sensors report whole percent and only on a change, so a reading's time is when the battery was first seen
 * at that value. A phase therefore starts when the first step away from the turn was seen and ends when its last value
 * was first seen. A turn counts only once the charge has moved `minSwing` points away from it, so a wobble of a point
 * or two is no new phase; a rest is the time between reaching a turn and leaving it, shown from `minRestMs` on.
 *
 * A move with no step for `minPauseMs` stops there and goes on as a new phase after the rest (Jannick, 28.12.2026: "Wieso
 * steht hier heute so viel geladen?" — eight days of a little sun without a discharge were one row, "72 to 88 %, today
 * until 13:13"). So the sun's charging reads day by day, since the nights part it, while a discharge past midnight stays
 * one phase. Only steps past the value reached before count, so a point lost at night and regained is no charging.
 */

import { demoBatterySoc } from './energyFlow.js';

export type BatteryPhaseKind = 'charge' | 'discharge' | 'rest';

export interface BatteryPhase {
  kind: BatteryPhaseKind;
  /** when the phase was first seen (ms) */
  from: number;
  /** when it ended (ms); null while it still lasts */
  to: number | null;
  /** the charge at its start and end (%); the same for a rest */
  fromSoc: number;
  toSoc: number;
  /** it runs from the series' first reading: it may have begun before the series (its start is not known) */
  cut: boolean;
}

export interface BatteryPhaseOptions {
  /** points the charge must move away from a turn before the turn counts (default 3) */
  minSwing?: number;
  /** the shortest rest shown (ms, default 1 h) */
  minRestMs?: number;
  /** a move without a step for this long is two phases with a rest between them (ms, default 3 h) */
  minPauseMs?: number;
}

interface Turn {
  v: number;
  /** index of the first reading at the turn's value */
  first: number;
  /** index of the last reading at the turn's value (before the charge left it) */
  last: number;
}

/** The readings where the value changes (the first one always stays). */
function changes(points: readonly { t: number; v: number }[]): { t: number; v: number }[] {
  const out: { t: number; v: number }[] = [];
  for (const p of points) {
    if (!Number.isFinite(p.v)) continue;
    const prev = out[out.length - 1];
    if (prev && p.t < prev.t) continue;
    if (!prev || prev.v !== p.v) out.push({ t: p.t, v: p.v });
  }
  return out;
}

/**
 * The phases of `points` (a charge series sorted by time) up to `now`, oldest first. The last phase lasts (`to` null)
 * unless the series ends in a rest of at least `minRestMs`, which then lasts itself. A phase of a single step has the
 * same `from` and `to`.
 */
export function batteryPhases(points: readonly { t: number; v: number }[], now: number, opts: BatteryPhaseOptions = {}): BatteryPhase[] {
  const swing = opts.minSwing ?? 3;
  const minRest = opts.minRestMs ?? 3_600_000;
  const minPause = opts.minPauseMs ?? 3 * 3_600_000;
  const pts = changes(points);
  if (pts.length === 0) return [];
  const p0 = pts[0]!;
  const lastIdx = pts.length - 1;
  const lastV = pts[lastIdx]!.v;
  const turns: Turn[] = [];
  let hi: Turn = { v: p0.v, first: 0, last: 0 };
  let lo: Turn = { v: p0.v, first: 0, last: 0 };
  let dir = 0;
  for (let i = 1; i < pts.length; i++) {
    const v = pts[i]!.v;
    if (dir >= 0) {
      if (v > hi.v) hi = { v, first: i, last: i };
      else if (v === hi.v) hi.last = i;
    }
    if (dir <= 0) {
      if (v < lo.v) lo = { v, first: i, last: i };
      else if (v === lo.v) lo.last = i;
    }
    if (dir >= 0 && v <= hi.v - swing) {
      turns.push(hi);
      dir = -1;
      lo = { v, first: i, last: i };
    } else if (dir <= 0 && v >= lo.v + swing) {
      turns.push(lo);
      dir = 1;
      hi = { v, first: i, last: i };
    }
  }
  if (dir === 0) {
    // no turn in the whole series: at its first value again it is one rest, else the little it moved is the move
    if (lastV === p0.v) return now - p0.t >= minRest ? [{ kind: 'rest', from: p0.t, to: null, fromSoc: p0.v, toSoc: p0.v, cut: true }] : [];
    turns.push({ v: p0.v, first: 0, last: 0 });
    dir = lastV > p0.v ? 1 : -1;
  }
  turns.push(dir > 0 ? hi : lo);

  const out: BatteryPhase[] = [];
  const rest = (from: number, to: number | null, v: number, cut = false) => {
    if ((to ?? now) - from >= minRest) out.push({ kind: 'rest', from, to, fromSoc: v, toSoc: v, cut });
  };
  // the series begins with a rest; without one the first move may have begun before it
  const first = turns[0]!;
  rest(p0.t, pts[first.last + 1]!.t, first.v, true);
  const cutMove = out.length === 0 && first.last === 0;
  for (let k = 0; k + 1 < turns.length; k++) {
    const a = turns[k]!;
    const b = turns[k + 1]!;
    const up = b.v > a.v;
    const kind: BatteryPhaseKind = up ? 'charge' : 'discharge';
    // the move from a to b, a new phase after every pause
    let phase: BatteryPhase | null = null;
    let at = 0;
    let v = a.v;
    for (let i = a.last + 1; i <= b.first; i++) {
      const p = pts[i]!;
      if (up ? p.v <= v : p.v >= v) continue;
      if (phase && p.t - at >= minPause) {
        phase.to = at;
        rest(at, p.t, v);
        phase = null;
      }
      if (!phase) {
        phase = { kind, from: p.t, to: null, fromSoc: v, toSoc: p.v, cut: cutMove && out.length === 0 };
        out.push(phase);
      }
      phase.toSoc = p.v;
      at = p.t;
      v = p.v;
    }
    const left = b.last < lastIdx ? pts[b.last + 1]!.t : null;
    if (k + 1 < turns.length - 1) {
      phase!.to = at;
      rest(at, left, b.v);
    } else if (left !== null && now - pts[lastIdx]!.t < minRest) {
      // it has just left the last turn by less than minSwing: a rest there, and the move that runs now
      phase!.to = at;
      rest(at, left, b.v);
      out.push({ kind: lastV > b.v ? 'charge' : 'discharge', from: left, to: null, fromSoc: b.v, toSoc: lastV, cut: false });
    } else if (now - at >= minRest) {
      // it rests, also when it lost or gained a point or two since: at the charge it has now
      phase!.to = at;
      rest(at, null, lastV);
    }
  }
  return out;
}

/**
 * The demo's last days for the history: each past day down overnight from 48 % to 20 % at 09:00, charged by the sun to
 * a peak between 88 and 95 % at 13:00, then down to 48 % at midnight; today as the card's day (core demoBatterySoc), up
 * to `nowSoc`. Deterministic; a point every 5 min.
 */
export function demoBatteryDays(start: number, now: number, nowSoc: number): { t: number; v: number }[] {
  const d = new Date(now);
  const today = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const out: { t: number; v: number }[] = [];
  const line = (t: number, t0: number, v0: number, t1: number, v1: number) => v0 + ((v1 - v0) * (t - t0)) / Math.max(1, t1 - t0);
  for (let t = start; t < Math.min(today, now); t += 300_000) {
    const x = new Date(t);
    const at = (h: number) => new Date(x.getFullYear(), x.getMonth(), x.getDate(), h).getTime();
    const peak = 88 + (x.getDate() * 5) % 8;
    const v = t <= at(9) ? line(t, at(0), 48, at(9), 20) : t <= at(13) ? line(t, at(9), 20, at(13), peak) : line(t, at(13), peak, at(24), 48);
    out.push({ t, v: Math.round(v) });
  }
  if (now > today) {
    // today's 15-minute points every 5 minutes along their line (whole percent, as a real sensor reports)
    const day = demoBatterySoc(today, now, nowSoc);
    let j = 0;
    for (let t = today; t < now; t += 300_000) {
      while (j + 1 < day.length && day[j + 1]!.t <= t) j++;
      const a = day[j]!;
      const b = day[j + 1] ?? a;
      if (t >= start) out.push({ t, v: Math.round(line(t, a.t, a.v, b.t, b.v)) });
    }
    out.push({ t: now, v: nowSoc });
  }
  return out;
}
