/**
 * [fork] The energy page's card "Battery" after draft v5 (plan glas/energie-neu/umsetzung/PLAN.md): how full the home
 * battery is (ring and figure), what it does right now (charging, with "full at about" when every capacity is known;
 * discharging, full, idle, not reachable) and its charge today. Everything comes from Home Assistant's energy settings
 * (`stat_soc`, `stat_rate`, `capacity` per battery; core `energyBatteryIds`); several batteries count as one, weighted by
 * capacity (core `combinedSoc`). With one battery of a known integration also its charge limit, reserve and mode
 * (plan PLAN-E4-AKKU.md, core `findBatteryDetails` over the entity registry): "full" at the limit, "reserve reached",
 * "lasts until about" and the reserve in the chart; "Details" opens the battery's window, where everyone can also set the
 * three (E5, EnergyBatteryWindow.tsx). The chart takes the card's free height, so a card beside a taller one has no
 * empty space under it; the line leaves out the sensors' whole-percent steps, which a tall chart would show as teeth.
 * The charge and power are read only here (narrow store selectors). The look in
 * EnergyBattery.css and styles/glas/energy.css.
 */

import React, { useEffect, useMemo, useRef, useState } from 'react';
import { Battery, ChevronRight, CircleAlert, Zap } from 'lucide-react';
import { useShallow } from 'zustand/react/shallow';
import {
  batteryControls,
  batteryDetails,
  batteryModeKey,
  batteryPlanMismatch,
  batteryStatus,
  batterySteer,
  combinedSoc,
  combinedSocSeries,
  energyBatteryIds,
  findBatteryDetails,
  formatNumber,
  powerWatts,
} from '@hapulse/core';
import type {
  BatteryControls,
  BatteryDetailIds,
  BatteryDetails,
  BatteryStatus,
  BatterySteer,
  EnergyBatteryIds,
  EnergyPreferences,
  HassEntity,
  HassEntityMap,
} from '@hapulse/core';
import { Card } from '../../ui/Card';
import { useEntityStore } from '../../../stores/entityStore';
import { useConnectionStore } from '../../../stores/connectionStore';
import { getHistory } from '../../../ha/history';
import { useLocale, useT } from '../../../i18n/useT';
import { CardHead } from './EnergyOrigin';
import { BATTERY_STATE_KEY, BatteryRing, formatBatteryPower, formatBatteryTime, fullAtToday, lastsUntilText } from './EnergyBatteryParts';
import { EnergyBatteryWindow } from './EnergyBatteryWindow';
import { dayBounds, SocChart } from './EnergyBatterySocChart';
import './EnergyNow.css';
import './EnergyBattery.css';

const STEP = 5 * 60_000;
const RELOAD = 5 * 60_000;

type Point = { t: number; v: number };

/**
 * Today's combined charge: the day's history on mount, then every 5 minutes only what came since (a charge sensor can
 * write every few seconds), from scratch at midnight and when the batteries change.
 */
function useSocToday(soc: string[], capacities: number[] | null): Point[] | null {
  const status = useConnectionStore((s) => s.status);
  const [series, setSeries] = useState<Point[] | null>(null);
  const [tick, setTick] = useState(0);
  const loaded = useRef<{ key: string; start: number; until: number; raw: Point[][] } | null>(null);
  const key = soc.join(',');
  useEffect(() => {
    if (status !== 'connected') return undefined;
    let cancelled = false;
    const now = Date.now();
    const [start, end] = dayBounds(new Date(now));
    const prev = loaded.current && loaded.current.key === key && loaded.current.start === start ? loaded.current : null;
    const from = prev ? prev.until : start;
    Promise.all(soc.map((id) => getHistory(id, from, now))).then(
      (fresh) => {
        if (cancelled) return;
        const raw = fresh.map((pts, i) => [...(prev?.raw[i] ?? []), ...pts]);
        loaded.current = { key, start, until: now, raw };
        setSeries(combinedSocSeries(raw, capacities, start, now, STEP));
      },
      (err: unknown) => {
        console.warn('[HAPulse] battery history failed:', err);
        if (!cancelled) setSeries((cur) => cur ?? []); // only the reading of now
      },
    );
    // the next load in 5 minutes, or just after midnight for the new day
    const timer = window.setTimeout(() => setTick((n) => n + 1), Math.min(RELOAD, end - now + 1000));
    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
    // the ids by value; capacities belong to them
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [status, key, tick]);
  return series;
}

export interface BatteryNow {
  ids: EnergyBatteryIds;
  /** the one battery's entities of a known integration (core findBatteryDetails), null without */
  detailIds: BatteryDetailIds | null;
  /** charge limit, reserve and mode of the one battery, each null when unknown */
  details: BatteryDetails;
  /** the same three with what the window needs to set them */
  controls: BatteryControls;
  /** combined charge (%), null when a battery's charge is unknown */
  soc: number | null;
  /** combined power (W, + = discharging), null without a reading of every battery */
  power: number | null;
  /** combined capacity (kWh), null unless every battery names one */
  capacity: number | null;
  status: BatteryStatus | null;
  /** the state word is certain: there is power to tell it, or the battery is full or at its reserve */
  showState: boolean;
  /** [fork] E5b: the power setpoint and HAPulse's plan, null without a setpoint entity */
  steer: BatterySteer | null;
  /** the names of other schedules that set the same setpoint */
  rivalNames: string[];
  /** the plan runs and the setpoint has not had the running time's value for a while (MISMATCH_MS) */
  mismatch: boolean;
}

/** How long the setpoint may differ from the running time before the card and the window say so: the battery takes a
 *  new value within seconds, the integration retries a failed write for up to half a minute. */
const MISMATCH_MS = 45_000;

const NO_SCHEDULES: HassEntityMap = {};

/** The scheduler's schedules (`switch.schedule_*`): HAPulse's plan and other schedules that may set the setpoint. */
function scheduleEntities(switches: readonly HassEntity[] = []): HassEntityMap {
  const out: HassEntityMap = {};
  for (const e of switches) if (e.entity_id.startsWith('switch.schedule_')) out[e.entity_id] = e;
  return out;
}

/** True once `flag` has held MISMATCH_MS after `since` (ms); renders again when that time comes. */
function useLastingSince(flag: boolean, since: number): boolean {
  const [, setTick] = useState(0);
  const left = since + MISMATCH_MS - Date.now();
  const waiting = flag && left > 0;
  useEffect(() => {
    if (!waiting) return undefined;
    const timer = window.setTimeout(() => setTick((n) => n + 1), left + 100);
    return () => window.clearTimeout(timer);
    // `left` only while waiting: a new render must not restart the timer
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [waiting, since]);
  return flag && !waiting;
}

/**
 * The batteries right now from Home Assistant's energy settings; null without a charge sensor that is an entity (an
 * external statistic has none), as the energy page decides (sections.ts).
 */
export function useBatteryNow(prefs: EnergyPreferences | null): BatteryNow | null {
  const ids = useMemo(() => energyBatteryIds(prefs), [prefs]);
  const registries = useEntityStore((s) => s.registries);
  const detailIds = useMemo(() => findBatteryDetails(registries, ids?.soc, ids?.power), [registries, ids]);
  const extra = useMemo(
    () => (detailIds ? [detailIds.chargeLimit, detailIds.reserve, detailIds.mode, detailIds.setpoint].filter((id): id is string => !!id) : []),
    [detailIds],
  );
  const all = useMemo(() => (ids ? [...ids.soc, ...ids.power, ...extra] : []), [ids, extra]);
  const states = useEntityStore(useShallow((s) => all.map((id) => s.entities[id])));
  // [fork] E5b: the schedules only with a setpoint to steer (a shallow map: a change elsewhere renders nothing)
  const setpointId = detailIds?.setpoint ?? null;
  const schedules = useEntityStore(useShallow((s) => (setpointId ? scheduleEntities(s.byDomain['switch']) : NO_SCHEDULES)));
  const steerMap = useMemo(() => {
    const m: HassEntityMap = { ...schedules };
    all.forEach((id, i) => {
      const e = states[i];
      if (e) m[id] = e;
    });
    return m;
  }, [schedules, all, states]);
  const steer = useMemo(() => batterySteer(setpointId, steerMap), [setpointId, steerMap]);
  // the mismatch counts from the later change of the setpoint and the plan (a new slot), so it shows at once when the
  // window opens long after
  const planEntity = steer?.plan ? steerMap[steer.plan.entityId] : undefined;
  const setpointEntity = setpointId ? steerMap[setpointId] : undefined;
  const since = Math.max(Date.parse(setpointEntity?.last_updated ?? '') || 0, Date.parse(planEntity?.last_updated ?? '') || 0);
  // only in the manual mode: in another the battery's own steering rests the setpoint (the window says the plan runs)
  const modeKey = useMemo(() => batteryModeKey(batteryControls(detailIds, steerMap)), [detailIds, steerMap]);
  const mismatch = useLastingSince(batteryPlanMismatch(steer, modeKey), since);
  if (!ids || ids.soc.some((_, i) => !states[i])) return null;
  const map: HassEntityMap = {};
  all.forEach((id, i) => {
    const e = states[i];
    if (e) map[id] = e;
  });
  const socs = ids.soc.map((id) => {
    const v = parseFloat(map[id]?.state ?? '');
    return Number.isFinite(v) ? v : null;
  });
  const soc = combinedSoc(socs, ids.capacities);
  const powers = ids.power.map((id) => powerWatts(map, id));
  const power = powers.length > 0 && powers.every((p) => p !== null) ? (powers as number[]).reduce((a, b) => a + b, 0) : null;
  const now = new Date();
  const capacity = ids.capacities ? ids.capacities.reduce((a, b) => a + b, 0) : null;
  const details = batteryDetails(detailIds, map);
  const controls = batteryControls(detailIds, map);
  const status = soc === null ? null : batteryStatus(soc, power, capacity, now, { full: details.chargeLimit, reserve: details.reserve });
  // without a power sensor only "full" and "reserve reached" are certain; the card does not claim "idle"
  const showState = !!status && (power !== null || status.state === 'full' || status.state === 'reserve');
  const rivalNames = (steer?.rivals ?? []).map((id) => {
    const name = steerMap[id]?.attributes['friendly_name'];
    return typeof name === 'string' && name ? name : id;
  });
  return { ids, detailIds, details, controls, soc, power, capacity, status, showState, steer, rivalNames, mismatch };
}

/** The card "Battery"; renders nothing without a charge sensor in Home Assistant's energy settings. */
export function EnergyBatteryCard({ prefs }: { prefs: EnergyPreferences | null }) {
  const t = useT();
  const locale = useLocale();
  const battery = useBatteryNow(prefs);
  const series = useSocToday(battery?.ids.soc ?? [], battery?.ids.capacities ?? null);
  // the window; a new key per opening starts its drafts from Home Assistant's values, `open` lets it leave animated
  const [win, setWin] = useState({ key: 0, open: false });
  if (!battery) return null;
  const { soc, status, showState, details, controls, steer, mismatch, power } = battery;
  const now = new Date();
  const moving = status && (status.state === 'charging' || status.state === 'discharging') && power !== null;
  const fullAt = status ? fullAtToday(status.at, now) : null;
  const until = status && status.until !== null ? lastsUntilText(status.until, now, locale) : null;
  const hasDetails = !!(controls.mode || controls.chargeLimit || controls.reserve || steer);
  const openWindow = () => setWin((w) => ({ key: w.key + 1, open: true }));

  return (
    <Card className="energy-battery en-card en-card--battery">
      <CardHead
        icon={<Battery size={16} strokeWidth={1.75} />}
        title={t('energy.battery.title')}
        action={
          hasDetails ? (
            <button type="button" className="en-bat__more" aria-label={t('energy.battery.detailsAria')} onClick={openWindow}>
              {t('energy.battery.details')}
              <ChevronRight size={14} strokeWidth={2} />
            </button>
          ) : undefined
        }
      />
      <div className="en-bat__head">
        <div className="en-bat__ring">
          <BatteryRing value={soc ?? 0} size={64} stroke={7} />
          <span className="en-bat__glyph" aria-hidden="true">
            <Zap size={24} strokeWidth={2} />
          </span>
        </div>
        <div className="en-bat__text">
          {soc === null ? (
            <p className="en-bat__sub">{t('energy.battery.unavailable')}</p>
          ) : (
            <>
              <p className="en-big">
                <span className="en-big__num">{formatNumber(soc, locale, { maxDecimals: 0 })}</span>
                <span className="en-big__unit">%</span>
              </p>
              {showState && status && (
                <p className="en-bat__sub">
                  <span className={`en-bat__state en-bat__state--${status.state}`}>{t(BATTERY_STATE_KEY[status.state]!)}</span>
                  {/* [fork] the power and "full at" only today (19.11: "Lädt" alone said too little) */}
                  {moving && <> · {formatBatteryPower(power, locale)}</>}
                  {fullAt !== null && <> · {t('energy.battery.fullAt', { time: formatBatteryTime(fullAt, locale) })}</>}
                  {until && <> · {t(until.key, { time: until.time })}</>}
                </p>
              )}
            </>
          )}
        </div>
      </div>
      {/* [fork] E5b: the battery has not taken the plan's running time; the window says more and can send it again */}
      {mismatch && hasDetails && (
        <button type="button" className="en-bat__alert" onClick={openWindow}>
          <CircleAlert size={16} strokeWidth={1.75} aria-hidden="true" />
          <span>{t('energy.battery.mismatch')}</span>
          <ChevronRight className="en-bat__alert-chevron" size={14} strokeWidth={2} aria-hidden="true" />
        </button>
      )}
      <p className="en-bat__label">{t('energy.battery.today')}</p>
      <SocChart points={series ?? []} waits={series === null} nowSoc={soc} now={now.getTime()} reserve={details.reserve} />
      {win.key > 0 && <EnergyBatteryWindow key={win.key} open={win.open} battery={battery} onClose={() => setWin((w) => ({ ...w, open: false }))} />}
    </Card>
  );
}
