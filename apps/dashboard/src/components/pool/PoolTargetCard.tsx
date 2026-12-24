/**
 * [fork] PoolTargetCard — the daily filter time.
 *
 * A ring shows today's runtime against the daily target, the side what is left and when Home Assistant starts the
 * pump at the latest to make it (`sensor.poolpumpe_pflichtlauf_ab`), the target itself is a stepper. A line below sets
 * the time of day the target should be met by. Only Automatik acts on it; in the other modes the note says so.
 * "Details" opens what rarely changes: sun & battery and the schedule.
 */

import { useEffect, useState } from 'react';
import type { ReactNode } from 'react';
import { Hourglass } from 'lucide-react';
import { formatManualDuration, formatNumber } from '@hapulse/core';
import { Modal } from '../ui/Modal';
import { useEntity } from '../../ha/hooks';
import { useLocale, useT } from '../../i18n/useT';
import { setPoolNumber, setPoolTime } from '../../ha/pool';
import { POOL_ENTITIES, isPumpReachable, poolModeTone } from './poolConfig';
import { PoolCard, PoolLine } from './PoolCard';
import { PoolGauge } from './PoolGauge';
import { PoolStepper } from './PoolStepper';
import { POOL_FINISH_STEP, clockMinutes, clockState, poolTargetStatus, restMinutes, shiftFinishBy } from './poolPlan';

interface PoolTargetCardProps {
  /** The window "Details" opens. */
  details: ReactNode;
}

export function PoolTargetCard({ details }: PoolTargetCardProps) {
  const t = useT();
  const locale = useLocale();
  const target = useEntity(POOL_ENTITIES.dailyTarget);
  const runtime = useEntity(POOL_ENTITIES.runtimeToday);
  const finishBy = useEntity(POOL_ENTITIES.finishBy);
  const mustRunFrom = useEntity(POOL_ENTITIES.mustRunFrom);
  const mode = useEntity(POOL_ENTITIES.mode);
  const pump = useEntity(POOL_ENTITIES.pump);

  const targetH = target ? parseFloat(target.state) : NaN;
  const runtimeH = runtime ? parseFloat(runtime.state) : NaN;
  const min = (target?.attributes['min'] as number | undefined) ?? 0;
  const max = (target?.attributes['max'] as number | undefined) ?? 12;
  const step = (target?.attributes['step'] as number | undefined) ?? 0.5;

  // the latest start passes without a state change: a minute tick re-renders ("starts by 15:50" → "runs now"); the
  // status reads the clock on every render, so a page waking up after throttled timers is right at once
  const [, setTick] = useState(0);
  const [detailsOpen, setDetailsOpen] = useState(false);
  useEffect(() => {
    const id = window.setInterval(() => setTick((n) => n + 1), 60_000);
    return () => window.clearInterval(id);
  }, []);

  const status = poolTargetStatus(runtimeH, targetH, mustRunFrom?.state, new Date());
  const reached = status.kind === 'reached';
  const hours = (h: number) => `${formatNumber(h, locale, { maxDecimals: 1 })} h`;
  const clock = (d: Date) => new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' }).format(d);
  const clockOf = (minutes: number) => (Number.isFinite(minutes) ? clock(new Date(2000, 0, 1, Math.floor(minutes / 60), minutes % 60)) : '—');

  const chip = status.kind === 'none' ? t('pool.target.none')
    : reached ? t('pool.target.reached')
      : t('pool.target.rest', { duration: formatManualDuration(restMinutes(status.restH), locale) });
  // only Automatik acts on the target: the other modes get the note below instead of a start time;
  // a pump that does not answer starts at no time
  const auto = mode ? poolModeTone(mode.state) === 'auto' : true;
  const running = pump?.state === 'on';
  const line = !auto ? null
    : status.kind === 'startsBy' ? (!isPumpReachable(pump) ? null : t('pool.target.startsBy', { time: clock(status.at) }))
      : status.kind === 'runningNow' ? (running ? t('pool.target.runningNow') : null)
        : status.kind === 'missed' ? t('pool.target.missed')
          : null;

  const finishMin = clockMinutes(finishBy?.state);

  return (
    <PoolCard
      className="pool-target"
      icon={Hourglass}
      title={t('pool.target.title')}
      link={{ text: t('pool.details.title'), label: t('pool.details.aria'), onClick: () => setDetailsOpen(true) }}
      notes={[auto ? t('pool.target.how', { time: clockOf(finishMin) }) : t('pool.target.onlyAuto')]}
    >
      <div className="pool-split">
        <PoolGauge
          size={128}
          value={targetH > 0 && !Number.isNaN(runtimeH) ? runtimeH / targetH : 0}
          tone={reached ? 'green' : 'teal'}
          inked={reached || running}
          primary={<>{Number.isNaN(runtimeH) ? '—' : formatNumber(runtimeH, locale, { maxDecimals: 1 })}<span className="pool-gauge__unit"> h</span></>}
          secondary={Number.isNaN(targetH) ? undefined : `/ ${hours(targetH)}`}
        />
        <div className="pool-split__side">
          <span className={`pool-chip${reached ? ' pool-chip--positive' : ''}`}>{chip}</span>
          {line && <span className="pool-split__line">{line}</span>}
          <span className="pool-split__line pool-split__goal" aria-hidden="true">{t('pool.target.goal')}</span>
          <PoolStepper
            label={t('pool.target.goal')}
            stepText={hours(step)}
            value={targetH}
            text={hours}
            next={(from, dir) => {
              const to = Math.min(max, Math.max(min, Math.round((from + dir * step) / step) * step));
              return to === from ? null : to;
            }}
            send={(v) => setPoolNumber(POOL_ENTITIES.dailyTarget, v)}
          />
        </div>
      </div>

      {finishBy && (
        <PoolLine title={t('pool.target.finishBy')}>
          <PoolStepper
            label={t('pool.target.finishBy')}
            stepText={formatManualDuration(POOL_FINISH_STEP, locale)}
            value={finishMin}
            text={clockOf}
            next={(from, dir) => shiftFinishBy(from, dir * POOL_FINISH_STEP)}
            send={(v) => setPoolTime(POOL_ENTITIES.finishBy, clockState(v))}
          />
        </PoolLine>
      )}

      <Modal
        open={detailsOpen}
        onClose={() => setDetailsOpen(false)}
        title={t('pool.target.title')}
        icon={<Hourglass size={20} strokeWidth={1.75} />}
        className="pool-details"
      >
        <div className="pool-details__cards">{details}</div>
      </Modal>
    </PoolCard>
  );
}
