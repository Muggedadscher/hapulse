/**
 * [fork] PumpPanel — the pump at the top of the page and of the chip's window, after the native app (`PoolTafel`): its
 * state, why it runs, how long today, and the mode. While it runs, water moves in its circle.
 */

import { WifiOff } from 'lucide-react';
import { formatNumber } from '@hapulse/core';
import { Card } from '../ui/Card';
import { useEntity } from '../../ha/hooks';
import { useLocale, useT } from '../../i18n/useT';
import type { TKey } from '../../i18n/useT';
import { setPoolMode } from '../../ha/pool';
import { POOL_SEGMENT_MAX, PoolModeSegment } from '../glas/PoolModeSegment';
import { PoolNote } from './PoolCard';
import { POOL_ENTITIES, isPumpReachable, poolModeLabel, poolModeTone } from './poolConfig';
import { poolReason } from './poolPlan';
import type { PoolReasonKey } from './poolPlan';

const REASON_KEYS: Record<PoolReasonKey, TKey> = {
  battery: 'pool.reason.battery', sun: 'pool.reason.sun', target: 'pool.reason.target',
  schedule: 'pool.reason.schedule', minRun: 'pool.reason.minRun',
};

/** The symbol "waves", one wave longer than its window: moved by a wave it looks the same again (styles/glas/pool.css). */
const WAVE = 'c2.5 0 2.5 2 5 2 2.5 0 2.5 -2 5 -2'.repeat(4);

function PumpWaves() {
  return (
    <span className="pool-waves">
      <svg viewBox="0 0 34 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round">
        {[5, 11, 17].map((y) => <path key={y} d={`M-3 ${y} ${WAVE}`} />)}
      </svg>
    </span>
  );
}

interface PumpPanelProps {
  /** "Manuell" was chosen: ask for the run length. */
  onManual: () => void;
}

export function PumpPanel({ onManual }: PumpPanelProps) {
  const t = useT();
  const locale = useLocale();
  const pump = useEntity(POOL_ENTITIES.pump);
  const mode = useEntity(POOL_ENTITIES.mode);
  const runtime = useEntity(POOL_ENTITIES.runtimeToday);
  const reasonE = useEntity(POOL_ENTITIES.reason);

  const running = pump?.state === 'on';
  const reachable = isPumpReachable(pump);
  const options = (mode?.attributes['options'] as string[] | undefined) ?? [];
  const activeOption = mode?.state;
  const hours = runtime ? parseFloat(runtime.state) : NaN;
  // why Automatik runs the pump (HA's input_select.poolpumpe_grund) — only then, the other modes say it themselves
  const reason = running && activeOption != null && poolModeTone(activeOption) === 'auto' ? poolReason(reasonE?.state) : null;

  return (
    <section className="pool-block">
      <Card className={`pool-hero${running ? ' pool-hero--running' : ''}`}>
        <div className="pool-hero__top">
          <span className="pool-hero__icon" aria-hidden="true">
            {reachable ? <PumpWaves /> : <WifiOff size={28} strokeWidth={2} />}
          </span>
          <div className="pool-hero__headings">
            <span className="pool-hero__title">{t('pool.pump.title')}</span>
            <span className="pool-hero__status">
              {!reachable ? t('entityState.unavailable') : running ? t('pool.pump.running') : t('pool.pump.idle')}
            </span>
            {reason && (
              <span className="pool-hero__title">
                {t('pool.reason.label', { reason: 'key' in reason ? t(REASON_KEYS[reason.key]) : reason.raw })}
              </span>
            )}
          </div>
          {/* only a known one: "—" beside a pump that is off says nothing */}
          {!Number.isNaN(hours) && (
            <div className="pool-hero__today">
              <span className="pool-hero__title">{t('pool.chart.today')}</span>
              <span className="pool-hero__today-value">{formatNumber(hours, locale, { maxDecimals: 1 })} h</span>
            </div>
          )}
        </div>

        {options.length > 0 && options.length <= POOL_SEGMENT_MAX && (
          <PoolModeSegment options={options} value={activeOption} label={t('pool.mode.title')} onManual={onManual} manualLocked={!reachable} />
        )}
        {options.length > POOL_SEGMENT_MAX && ( // more modes than the segment holds: pills
          <div className="pool-mode" role="group" aria-label={t('pool.mode.title')}>
            {options.map((opt) => (
              <button
                key={opt}
                type="button"
                className="pool-mode__btn"
                aria-pressed={opt === activeOption}
                disabled={!reachable && poolModeTone(opt) === 'manual'}
                onClick={() => {
                  if (poolModeTone(opt) === 'manual') onManual();
                  else if (opt !== activeOption) void setPoolMode(POOL_ENTITIES.mode, opt).catch(() => { /* toast shown */ });
                }}
              >
                {poolModeLabel(opt, t)}
              </button>
            ))}
          </div>
        )}
      </Card>
      {!reachable && <PoolNote>{t('pool.pump.unreachable')}</PoolNote>}
    </section>
  );
}
