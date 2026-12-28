/**
 * [fork] The battery's history in its window (Papa, 16.12.2026: "Kann man den Zeitpunkt sehen, zu welcher Zeit sich die
 * Batterie entladen hat?"): the charge over the last 24 hours or 7 days, and under it what the battery did, newest first
 * ("Discharged from 95 to 30 % · Yesterday 11:01 – 23:12", "Reserve reached"). The phases come from core
 * batteryPhases; they are found over 8 days, so a phase that began before the shown span keeps its real start.
 *
 * Home Assistant keeps the state history 10 days by default; the readings are loaded only while the window is open,
 * once and then every 5 minutes. Several batteries count as one, as on the card (core combinedSocSeries). The look in
 * EnergyBattery.css and styles/glas/energy.css.
 */

import { useEffect, useMemo, useState } from 'react';
import { ArrowDownRight, ArrowUpRight, Minus } from 'lucide-react';
import { batteryPhases, combinedSocSeries, formatNumber } from '@hapulse/core';
import type { BatteryPhase } from '@hapulse/core';
import { useConnectionStore } from '../../../stores/connectionStore';
import { getHistory } from '../../../ha/history';
import { useLocale, useT } from '../../../i18n/useT';
import type { TKey } from '../../../i18n/useT';
import { BatteryChoice } from './EnergyBatteryControl';
import { SocChart } from './EnergyBatterySocChart';
import type { SocChartRange } from './EnergyBatterySocChart';

const DAY = 86_400_000;
/** how far back the phases are found (one day more than shown, for the real start of the oldest phase) */
const LOAD_DAYS = 8;
const RELOAD = 5 * 60_000;
/** the phases' series: a point a minute, so their times are the readings' minutes */
const PHASE_STEP = 60_000;

export type BatteryHistorySpan = 'day' | 'week';

type Point = { t: number; v: number };

/** The readings of the last 8 days, combined; null until loaded, 'error' when Home Assistant gave none. */
function useSocHistory(ids: string[], capacities: number[] | null): { points: Point[] | null; failed: boolean; at: number } {
  const status = useConnectionStore((s) => s.status);
  const [state, setState] = useState<{ raw: Point[][] | null; failed: boolean; at: number }>({ raw: null, failed: false, at: Date.now() });
  const [tick, setTick] = useState(0);
  const key = ids.join(',');
  useEffect(() => {
    if (status !== 'connected' || ids.length === 0) return undefined;
    let cancelled = false;
    const now = Date.now();
    Promise.all(ids.map((id) => getHistory(id, now - LOAD_DAYS * DAY, now))).then(
      (raw) => {
        if (!cancelled) setState({ raw, failed: false, at: now });
      },
      (err: unknown) => {
        console.warn('[HAPulse] battery history failed:', err);
        if (!cancelled) setState((s) => ({ ...s, failed: s.raw === null }));
      },
    );
    const timer = window.setTimeout(() => setTick((n) => n + 1), RELOAD);
    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
    // the ids by value
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [status, key, tick]);
  const points = useMemo(() => {
    if (!state.raw) return null;
    const first = Math.min(...state.raw.map((r) => r[0]?.t ?? Infinity));
    if (!Number.isFinite(first)) return [];
    return combinedSocSeries(state.raw, capacities, first, state.at, PHASE_STEP);
  }, [state, capacities]);
  return { points, failed: state.failed, at: state.at };
}

/** Local midnight of `ms`. */
function midnight(ms: number): number {
  const d = new Date(ms);
  return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
}

const PHASE_KEY: Record<BatteryPhase['kind'], { done: TKey; now: TKey }> = {
  charge: { done: 'energy.battery.phaseCharged', now: 'energy.battery.phaseCharging' },
  discharge: { done: 'energy.battery.phaseDischarged', now: 'energy.battery.phaseDischarging' },
  rest: { done: 'energy.battery.phaseRested', now: 'energy.battery.phaseResting' },
};

export function BatteryHistorySection({
  ids,
  capacities,
  nowSoc,
  reserve,
  chargeLimit,
}: {
  ids: string[];
  capacities: number[] | null;
  nowSoc: number | null;
  reserve: number | null;
  chargeLimit: number | null;
}) {
  const t = useT();
  const locale = useLocale();
  const [span, setSpan] = useState<BatteryHistorySpan>('day');
  const { points, failed, at } = useSocHistory(ids, capacities);
  const now = at;
  const start = span === 'day' ? now - DAY : midnight(now - 6 * DAY);

  const time = useMemo(() => new Intl.DateTimeFormat(locale, { hour: 'numeric', minute: '2-digit' }), [locale]);
  const dateFmt = useMemo(() => new Intl.DateTimeFormat(locale, { weekday: 'short', day: 'numeric', month: 'numeric' }), [locale]);
  const today = midnight(now);
  const dayName = (ms: number) => {
    const d = midnight(ms);
    if (d === today) return t('energy.battery.dayToday');
    // the day before today (23 or 25 hours on a DST day)
    if (d === midnight(today - 1)) return t('energy.battery.dayYesterday');
    return dateFmt.format(ms);
  };
  const pct = (v: number) => `${formatNumber(v, locale, { maxDecimals: 0 })} %`;

  const range: SocChartRange = useMemo(() => {
    const ticks: { t: number; label: string }[] = [];
    if (span === 'day') {
      const hour = new Intl.DateTimeFormat(locale, { hour: 'numeric' });
      // every 6 hours on the local clock, the first one after the start
      const d = new Date(start);
      d.setHours(Math.floor(d.getHours() / 6) * 6 + 6, 0, 0, 0);
      // the last label leaves room before now's dot
      while (d.getTime() < now - 2 * 3_600_000) {
        ticks.push({ t: d.getTime(), label: hour.format(d) });
        d.setHours(d.getHours() + 6);
      }
    } else {
      const wd = new Intl.DateTimeFormat(locale, { weekday: 'short' });
      for (let ms = start; ms < now - 6 * 3_600_000; ms = midnight(ms + 30 * 3_600_000)) ticks.push({ t: ms, label: wd.format(ms) });
    }
    return {
      start,
      end: now,
      ticks,
      aria: t(span === 'day' ? 'energy.battery.historyAriaDay' : 'energy.battery.historyAriaWeek'),
    };
  }, [span, start, now, locale, t]);

  // the chart: a point every 5 minutes (a day) or 20 minutes (a week), each the reading in force then
  const chart = useMemo(() => {
    if (!points) return [];
    const step = span === 'day' ? 5 : 20;
    return points.filter((p, i) => p.t >= start && (i % step === 0 || i === points.length - 1));
  }, [points, span, start]);

  const phases = useMemo(() => {
    if (!points) return [];
    return batteryPhases(points, now)
      .filter((p) => p.to === null || p.to > start)
      .reverse();
  }, [points, now, start]);

  return (
    <>
      <h3 className="en-bat-win__title">{t('energy.battery.historyTitle')}</h3>
      <div className="en-bat-win__group en-bat-hist">
        <div className="en-bat-hist__head">
          <BatteryChoice
            options={[
              { value: 'day', label: t('energy.battery.history24h') },
              { value: 'week', label: t('energy.battery.history7d') },
            ]}
            value={span}
            onChange={setSpan}
            label={t('energy.battery.historySpan')}
            className="en-bat-hist__span"
          />
        </div>
        {points === null ? (
          <p className="en-bat-hist__empty" role="status">
            {t(failed ? 'energy.battery.historyFailed' : 'energy.battery.historyLoading')}
          </p>
        ) : chart.length === 0 ? (
          <p className="en-bat-hist__empty">{t('energy.battery.historyEmpty')}</p>
        ) : (
          <>
            <SocChart points={chart} nowSoc={nowSoc} now={now} reserve={reserve} range={range} className="en-bat__chart--hist" />
            {phases.length > 0 && (
              <ul className="en-bat-hist__list">
                {phases.map((p) => {
                  const lasting = p.to === null;
                  const what =
                    p.kind === 'rest'
                      ? t(lasting ? PHASE_KEY.rest.now : PHASE_KEY.rest.done, { value: pct(p.toSoc) })
                      : t(lasting ? PHASE_KEY[p.kind].now : PHASE_KEY[p.kind].done, { from: pct(p.fromSoc), to: pct(p.toSoc) });
                  // the start of a phase found at the loaded data's first reading is not known
                  const unknownStart = p.cut && p.from < start;
                  let when: string;
                  if (lasting) when = t('energy.battery.historySince', { day: dayName(p.from), time: time.format(p.from) });
                  else if (unknownStart) when = t('energy.battery.historyUntil', { day: dayName(p.to!), time: time.format(p.to!) });
                  // a move of a single step: the moment it was seen
                  else if (p.from === p.to) when = t('energy.battery.historyAt', { day: dayName(p.to), time: time.format(p.to) });
                  else if (midnight(p.from) === midnight(p.to!))
                    when = t('energy.battery.historyRange', { day: dayName(p.from), from: time.format(p.from), to: time.format(p.to!) });
                  else
                    when = t('energy.battery.historyRangeDays', {
                      fromDay: dayName(p.from),
                      from: time.format(p.from),
                      toDay: dayName(p.to!),
                      to: time.format(p.to!),
                    });
                  // what the end means: the reserve or the charge limit reached (within half a point)
                  const tag =
                    p.kind === 'discharge' && reserve !== null && p.toSoc <= reserve + 0.5
                      ? t('energy.battery.reserve')
                      : p.kind === 'charge' && chargeLimit !== null && p.toSoc >= chargeLimit - 0.5
                        ? t('energy.battery.full')
                        : null;
                  return (
                    <li key={`${p.kind}-${p.from}`} className={`en-bat-hist__row en-bat-hist__row--${p.kind}`}>
                      <span className="en-bat-hist__icon" aria-hidden="true">
                        {p.kind === 'charge' ? (
                          <ArrowUpRight size={17} strokeWidth={2} />
                        ) : p.kind === 'discharge' ? (
                          <ArrowDownRight size={17} strokeWidth={2} />
                        ) : (
                          <Minus size={17} strokeWidth={2} />
                        )}
                      </span>
                      <span className="en-bat-hist__text">
                        <span className="en-bat-hist__what">
                          {what}
                          {tag && <span className={`en-bat-hist__tag en-bat-hist__tag--${p.kind}`}>{tag}</span>}
                        </span>
                        <span className="en-bat-hist__when">{when}</span>
                      </span>
                    </li>
                  );
                })}
              </ul>
            )}
          </>
        )}
      </div>
    </>
  );
}
