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
 *
 * A battery only estimates its charge and sometimes sets the estimate right in one go, mostly near full (Jannick,
 * 30.12.2026: "Stimmt das wirklich dass der Akku in dieser kurzen Zeit so viel geladen hat" — 88 to 96 % in seven minutes,
 * while the energy counter saw 0.02 of the 0.41 kWh that would take). With the battery's energy counters (`energy`) such a
 * jump is a phase of its own, `correct`. In doubt it stays charging or discharging: without a capacity, without the
 * counters' values around the jump, or when at least half of the energy was counted.
 */

import { demoBatterySoc } from './energyFlow.js';
import type { StatisticsMap } from './energy.js';

export type BatteryPhaseKind = 'charge' | 'discharge' | 'rest' | 'correct';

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
  /** what the battery's counters measured: finds the jumps that are no charging or discharging */
  energy?: BatteryEnergy | null;
}

/**
 * The energy counted into and out of the batteries (kWh) per 5 minutes, by the slot's start (ms). A slot missing here was
 * not measured (Home Assistant was off, the battery out of reach): nothing is claimed about it.
 */
export interface BatteryEnergy {
  /** all batteries together (kWh) */
  capacity: number;
  charged: ReadonlyMap<number, number>;
  discharged: ReadonlyMap<number, number>;
}

/** Home Assistant's short-term statistics: a row per 5 minutes, at whole 5 minutes. */
const SLOT = 300_000;
/** the smallest jump that is looked at (points) */
const MIN_JUMP = 3;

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

/** A quick move of the charge: from the step at index `a` to the one at `b`, in the slots `s0` to `s1`. */
interface Jump {
  a: number;
  b: number;
  up: boolean;
  s0: number;
  s1: number;
}

/**
 * The quick moves of `pts` (changes only) that the counted energy does not explain; without `energy` all quick moves, as
 * if nothing had been counted. Slot by slot, the steps that go beyond the energy counted then by more than 0.6 points
 * belong together while they go the same way with at most one empty slot between them.
 */
function jumps(pts: readonly { t: number; v: number }[], energy: BatteryEnergy | null): Jump[] {
  const point = energy ? energy.capacity / 100 : 1;
  if (!(point > 0)) return [];
  const counted = (slot: number, up: boolean) => (energy ? (up ? energy.charged : energy.discharged).get(slot) : 0);
  const out: Jump[] = [];
  const add = (slot: number, a: number, b: number) => {
    const d = pts[b]!.v - pts[a - 1]!.v;
    if (d === 0) return;
    const up = d > 0;
    const kwh = counted(slot, up);
    if (kwh === undefined || Math.abs(d) * point - kwh <= 0.6 * point) return;
    const prev = out[out.length - 1];
    if (prev && prev.up === up && slot - prev.s1 <= 2 * SLOT) {
      prev.s1 = slot;
      prev.b = b;
    } else out.push({ a, b, up, s0: slot, s1: slot });
  };
  let from = 1;
  for (let i = 1; i < pts.length; i++) {
    const slot = Math.floor(pts[i]!.t / SLOT) * SLOT;
    if (i + 1 < pts.length && Math.floor(pts[i + 1]!.t / SLOT) * SLOT === slot) continue;
    add(slot, from, i);
    from = i + 1;
  }
  const quick = out.filter((j) => Math.abs(pts[j.b]!.v - pts[j.a - 1]!.v) >= MIN_JUMP);
  if (!energy) return quick;
  return quick.filter((j) => {
    // over the jump and a slot on either side (a counter may report a little later than the charge): less than half of
    // the energy that the charge says, and at least 2.5 points missing
    let kwh = 0;
    for (let slot = j.s0 - SLOT; slot <= j.s1 + SLOT; slot += SLOT) {
      const c = counted(slot, j.up);
      if (c === undefined) return false;
      kwh += c;
    }
    let a = j.a - 1;
    while (a > 0 && pts[a]!.t >= j.s0 - SLOT) a--;
    let b = j.b;
    while (b + 1 < pts.length && pts[b + 1]!.t < j.s1 + 2 * SLOT) b++;
    const said = Math.abs(pts[b]!.v - pts[a]!.v) * point;
    return kwh < said / 2 && said - kwh >= 2.5 * point;
  });
}

/**
 * The time (ms) whose counted energy tells whether the quick moves of `points` were real, null when there are none: only
 * then, and only for this time, the statistics are worth asking for.
 */
export function batteryJumpSpan(points: readonly { t: number; v: number }[]): { start: number; end: number } | null {
  const all = jumps(changes(points), null);
  if (all.length === 0) return null;
  return { start: all[0]!.s0 - SLOT, end: all[all.length - 1]!.s1 + 2 * SLOT };
}

/** The counted energy out of 5-minute statistics (`change` in kWh); a slot counts only when every battery has it. */
export function batteryEnergy(stats: StatisticsMap, ids: { charged: readonly string[]; discharged: readonly string[] }, capacities: readonly number[] | null): BatteryEnergy | null {
  if (!capacities || capacities.length === 0 || ids.charged.length === 0 || ids.discharged.length === 0) return null;
  const sum = (list: readonly string[]) => {
    const found = new Map<number, { kwh: number; n: number }>();
    for (const id of list) {
      for (const row of stats[id] ?? []) {
        if (typeof row.change !== 'number' || !Number.isFinite(row.change) || row.change < 0) continue;
        const e = found.get(row.start) ?? { kwh: 0, n: 0 };
        found.set(row.start, { kwh: e.kwh + row.change, n: e.n + 1 });
      }
    }
    const out = new Map<number, number>();
    for (const [slot, e] of found) if (e.n === list.length) out.set(slot, e.kwh);
    return out;
  };
  return { capacity: capacities.reduce((a, b) => a + b, 0), charged: sum(ids.charged), discharged: sum(ids.discharged) };
}

/**
 * The phases of `points` (a charge series sorted by time) up to `now`, oldest first. The last phase lasts (`to` null)
 * unless the series ends in a rest of at least `minRestMs`, which then lasts itself. A phase of a single step has the
 * same `from` and `to`. A correction never lasts: it is known only once it is over.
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

  const fixes = opts.energy ? jumps(pts, opts.energy) : [];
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
    // the move from a to b, a new phase after every pause and where a correction begins or ends
    let phase: BatteryPhase | null = null;
    let at = 0;
    let v = a.v;
    for (let i = a.last + 1; i <= b.first; i++) {
      const p = pts[i]!;
      if (up ? p.v <= v : p.v >= v) continue;
      const kind: BatteryPhaseKind = fixes.some((j) => j.up === up && i >= j.a && i <= j.b) ? 'correct' : up ? 'charge' : 'discharge';
      if (phase && (phase.kind !== kind || p.t - at >= minPause)) {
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
    } else if (phase!.kind === 'correct') {
      phase!.to = at;
    }
  }
  return out;
}

const DEMO_JUMP_MS = 600_000;

/**
 * The demo battery's counters as 5-minute statistics (kWh): what demoBatteryDays charged and discharged; of yesterday's
 * correction nothing was counted. `now` and `nowSoc` as there, `capacity` in kWh.
 */
export function demoBatteryStatistics(ids: readonly string[], start: number, end: number, now: number, nowSoc: number, capacity: number): StatisticsMap {
  const d = new Date(now);
  const peak = new Date(d.getFullYear(), d.getMonth(), d.getDate() - 1, 13).getTime();
  const first = Math.floor(start / SLOT) * SLOT;
  const pts = demoBatteryDays(first - SLOT, now, nowSoc);
  const rows = new Map<number, { up: number; down: number }>();
  for (let slot = first; slot < end && slot + SLOT <= now; slot += SLOT) rows.set(slot, { up: 0, down: 0 });
  for (let i = 1; i < pts.length; i++) {
    const row = rows.get(Math.floor(pts[i]!.t / SLOT) * SLOT);
    if (!row || (pts[i]!.t > peak - DEMO_JUMP_MS && pts[i]!.t <= peak)) continue;
    const kwh = ((pts[i]!.v - pts[i - 1]!.v) * capacity) / 100;
    if (kwh > 0) row.up += kwh;
    else row.down -= kwh;
  }
  const out: StatisticsMap = {};
  for (const id of ids) out[id] = [...rows].map(([slot, r]) => ({ start: slot, end: slot + SLOT, change: id.endsWith('_in') ? r.up : r.down }));
  return out;
}

/**
 * The demo's last days for the history: each past day down overnight from 48 % to 20 % at 09:00, charged by the sun to
 * a peak between 88 and 95 % at 13:00, then down to 48 % at midnight; today as the card's day (core demoBatterySoc), up
 * to `nowSoc`. Yesterday the last 9 points up to the peak came as a correction, from 12:50 on. Deterministic; a point
 * every 5 min.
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
    const jump = at(24) === today ? at(13) - DEMO_JUMP_MS : at(13);
    const before = at(24) === today ? peak - 9 : peak;
    const v =
      t <= at(9) ? line(t, at(0), 48, at(9), 20)
      : t <= jump ? line(t, at(9), 20, jump, before)
      : t <= at(13) ? line(t, jump, before, at(13), peak)
      : line(t, at(13), peak, at(24), 48);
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
