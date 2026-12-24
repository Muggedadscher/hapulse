/**
 * [fork] PoolDurationPicker — how long a manual run lasts: the usual lengths (30 min … 24 h) and steps of five minutes,
 * with the time the run would end. Presentational: the window owns the value.
 */

import { useEffect, useState } from 'react';
import {
  POOL_MANUAL_PRESETS_MIN,
  clampManualMinutes,
  formatManualDuration,
} from '@hapulse/core';
import { useLocale, useT } from '../../i18n/useT';
import { minutesParts } from '../schedule/scheduleFormat';
import { PoolLine } from './PoolCard';
import { PoolStepper } from './PoolStepper';
import { runsUntil } from './poolFormat';

/** ± step, matching the HA input_number. */
const STEP = 5;

interface PoolDurationPickerProps {
  minutes: number;
  onChange: (minutes: number) => void;
  /** Names the group of the usual lengths. */
  label: string;
}

export function PoolDurationPicker({ minutes, onChange, label }: PoolDurationPickerProps) {
  const t = useT();
  const locale = useLocale();
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    const id = window.setInterval(() => setNow(new Date()), 30_000);
    return () => window.clearInterval(id);
  }, []);
  const length = (m: number) => minutesParts(m, locale).join(' ');

  return (
    <div className="pool-duration">
      <div className="pool-duration__presets" role="group" aria-label={label}>
        {POOL_MANUAL_PRESETS_MIN.map((p) => (
          <button key={p} type="button" className="pool-duration__preset" aria-pressed={minutes === p} onClick={() => onChange(p)}>
            {length(p)}
          </button>
        ))}
      </div>
      <div className="pool-duration__free">
        <PoolLine title={t('pool.times.caption')} detail={runsUntil(t, locale, new Date(now.getTime() + minutes * 60_000), now)}>
          <PoolStepper
            label={t('pool.times.caption')}
            stepText={formatManualDuration(STEP, locale)}
            value={minutes}
            text={length}
            next={(from, dir) => {
              const to = clampManualMinutes(from + dir * STEP);
              return to === from ? null : to;
            }}
            send={async (v) => onChange(v)}
          />
        </PoolLine>
      </div>
    </div>
  );
}
