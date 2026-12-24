/**
 * [fork] PoolChartCard — how long the pump ran on each of the last days, as bars; the day under the pointer or finger
 * stands above them.
 *
 * `sensor…laufzeit_poolpumpe_heute` counts up through the day and resets at midnight, so the per-day maximum of its
 * state history is that day's total runtime. We fetch the recorder history (self-contained — no long-term statistics
 * infra) and bucket it via core's `dailyRuntimeBars`. Days older than the recorder retention are dropped (they'd
 * otherwise read as 0). In the winter the pump rests for months: without a run in these days there is no card.
 */

import { useEffect, useState } from 'react';
import type { PointerEvent } from 'react';
import { BarChart3 } from 'lucide-react';
import { dailyRuntimeBars, formatNumber, poolDayStarts } from '@hapulse/core';
import type { PoolDayRuntime } from '@hapulse/core';
import { useEntity } from '../../ha/hooks';
import { useLocale, useT } from '../../i18n/useT';
import { getHistory } from '../../ha/history';
import { scheduleChipName } from '../schedule/scheduleFormat';
import { PoolCard } from './PoolCard';
import { POOL_ENTITIES } from './poolConfig';

const DAYS = 14;

export function PoolChartCard() {
  const t = useT();
  const locale = useLocale();
  const runtime = useEntity(POOL_ENTITIES.runtimeToday);
  const runtimeDay = runtime?.last_updated ? new Date(runtime.last_updated).toDateString() : '';
  const runtimeLastReset = runtime?.attributes['last_reset']; // plain value for the effect deps (lint)

  const [bars, setBars] = useState<PoolDayRuntime[]>([]);
  // Which day's runtime the readout shows; null is today (the last bar)
  const [activeIdx, setActiveIdx] = useState<number | null>(null);

  useEffect(() => {
    let cancelled = false;
    (async () => {
      try {
        const dayStarts = poolDayStarts(Date.now(), DAYS); // calendar days (DST-safe)
        const points = await getHistory(POOL_ENTITIES.runtimeToday, dayStarts[0]!, Date.now());
        if (cancelled) return;
        const all = dailyRuntimeBars(points, dayStarts);
        // Drop leading days outside the recorder's retention window.
        const firstWithData = all.findIndex((b) => b.hasData);
        setBars(firstWithData >= 0 ? all.slice(firstWithData) : []);
        setActiveIdx(null);
      } catch (err) {
        if (!cancelled) console.warn('[HAPulse] pool runtime chart failed:', err);
      }
    })();
    return () => { cancelled = true; };
    // Re-fetch when the sensor's day rolls over (its state resets to ~0 at midnight). The sensor may have no
    // last_reset attribute: the calendar day of its last update changes at the midnight reset as well.
  }, [runtime?.entity_id, runtimeLastReset, runtimeDay]);

  const lastIdx = bars.length - 1;
  const shownIdx = activeIdx !== null && activeIdx <= lastIdx ? activeIdx : lastIdx;
  const shown = bars[shownIdx];
  if (!shown || !bars.some((b) => b.value > 0)) return null;

  const maxVal = Math.max(...bars.map((b) => b.value));
  const fmtDay = new Intl.DateTimeFormat(locale, { weekday: 'short', day: 'numeric', month: 'numeric' });
  // one decimal below ten, none from ten on; a day Home Assistant knows nothing about is not one without a run
  const hours = (b: PoolDayRuntime) => (b.hasData ? formatNumber(b.value, locale, { maxDecimals: b.value < 10 ? 1 : 0 }) : '—');

  // the day under a moving finger or mouse, also above a short bar
  const follow = (e: PointerEvent<HTMLDivElement>) => {
    const box = e.currentTarget.getBoundingClientRect();
    const i = Math.floor(((e.clientX - box.left) / box.width) * bars.length);
    setActiveIdx(Math.min(lastIdx, Math.max(0, i)));
  };

  return (
    <PoolCard className="pool-chart" icon={BarChart3} title={t('pool.chart.title')}>
      <div className="pool-chart__readout">
        <span className="pool-chart__readout-day">{shownIdx === lastIdx ? t('pool.chart.today') : fmtDay.format(new Date(shown.start))}</span>
        <span className="pool-chart__readout-value">{hours(shown)}<span className="pool-chart__readout-unit"> h</span></span>
      </div>
      <div className="pool-bars" onPointerMove={follow} onPointerLeave={(e) => e.pointerType === 'mouse' && setActiveIdx(null)}>
        {bars.map((b, i) => (
          <button
            key={b.start}
            type="button"
            className={`pool-bar${i === shownIdx ? ' pool-bar--active' : ''}`}
            aria-label={`${fmtDay.format(new Date(b.start))}: ${hours(b)} h`}
            onFocus={() => setActiveIdx(i)}
            onClick={() => setActiveIdx(i)}
          >
            <span className="pool-bar__track">
              <span className="pool-bar__fill" style={{ height: `${Math.max((b.value / maxVal) * 100, b.value > 0 ? 4 : 0)}%` }} />
            </span>
            <span className="pool-bar__label">{scheduleChipName((new Date(b.start).getDay() + 6) % 7, locale)}</span>
          </button>
        ))}
      </div>
    </PoolCard>
  );
}
