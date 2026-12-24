/**
 * [fork] ManualTimerCard — the manual run.
 *
 * Active: the live countdown ring with the end-of-run clock and a Stop button. Idle: the button that opens the choice
 * of the length ({@link PumpManualModal}), which starts the run. A line below sets how long a start via Siri / the
 * Apple Home switch runs — its own duration, independent of the UI pick.
 *
 * HAPulse only writes the chosen minutes and flips the mode, the HA automations drive the pump + timer (see
 * docs/POOL-MANUELL-DAUER-PLAN.md).
 */

import { useState } from 'react';
import { Timer, Play, Square } from 'lucide-react';
import { clampManualMinutes, formatManualDuration } from '@hapulse/core';
import { useEntity } from '../../ha/hooks';
import { useLocale, useT } from '../../i18n/useT';
import { POOL_ENTITIES, isPumpReachable, poolModeTone } from './poolConfig';
import { setDurationMinutes, setPoolMode } from '../../ha/pool';
import { PoolCard, PoolLine } from './PoolCard';
import { PoolGauge } from './PoolGauge';
import { PoolStepper } from './PoolStepper';
import { usePoolTimer } from './usePoolTimer';
import { formatRingCountdown, runsUntil } from './poolFormat';
import { PumpManualModal } from './PumpManualModal';

/** ± step for the Siri-duration stepper, matching the HA input_number. */
const STEP = 5;

export function ManualTimerCard() {
  const t = useT();
  const locale = useLocale();
  const mode = useEntity(POOL_ENTITIES.mode);
  const siriDur = useEntity(POOL_ENTITIES.siriDuration);
  const info = usePoolTimer(useEntity(POOL_ENTITIES.manualTimer));
  const reachable = isPumpReachable(useEntity(POOL_ENTITIES.pump));
  const [manualOpen, setManualOpen] = useState(false);

  const options = (mode?.attributes['options'] as string[] | undefined) ?? [];
  const autoOption = options.find((o) => poolModeTone(o) === 'auto');
  const canStop = autoOption !== undefined && mode !== undefined && poolModeTone(mode.state) === 'manual';
  const ring = formatRingCountdown(info.remainingSec);

  return (
    <PoolCard className="pool-manual" icon={Timer} title={t('pool.manual.title')} notes={[!reachable && t('pool.manual.unreachable')]}>
      {info.state !== 'idle' ? (
        <div className="pool-manual__run">
          <PoolGauge
            size={148}
            value={info.fraction}
            ticking
            inked
            primary={ring.value}
            secondary={t(ring.unit === 'h' ? 'pool.manual.leftHours' : 'pool.manual.leftMinutes')}
          />
          {info.finishesAt && <p>{runsUntil(t, locale, info.finishesAt, new Date())}</p>}
          <button
            type="button"
            className="pool-manual__action"
            // a timer started past the mode has no mode to go back from
            disabled={!canStop}
            onClick={() => {
              if (autoOption) void setPoolMode(POOL_ENTITIES.mode, autoOption).catch(() => { /* toast shown */ });
            }}
          >
            <Square size={17} strokeWidth={2.4} />
            {t('pool.manual.stop')}
          </button>
        </div>
      ) : (
        <div className="pool-manual__idle">
          <p>{t('pool.manual.idle')}</p>
          <button type="button" className="pool-manual__action" onClick={() => setManualOpen(true)} disabled={!reachable}>
            <Play size={17} strokeWidth={2.4} />
            {t('pool.manual.startTitle')}
          </button>
        </div>
      )}

      {siriDur && (
        <PoolLine title={t('pool.manual.siriLabel')} detail={t('pool.manual.siriDesc')}>
          <PoolStepper
            label={t('pool.manual.siriLabel')}
            stepText={formatManualDuration(STEP, locale)}
            value={clampManualMinutes(parseFloat(siriDur.state))}
            text={(v) => formatManualDuration(v, locale)}
            next={(from, dir) => {
              const to = clampManualMinutes(from + dir * STEP);
              return to === from ? null : to;
            }}
            send={(v) => setDurationMinutes(POOL_ENTITIES.siriDuration, v)}
          />
        </PoolLine>
      )}

      <PumpManualModal open={manualOpen} onClose={() => setManualOpen(false)} />
    </PoolCard>
  );
}
