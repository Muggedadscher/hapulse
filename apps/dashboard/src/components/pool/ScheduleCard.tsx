/**
 * [fork] ScheduleCard — the pump's fixed times: the switch, then days and times, which open the editor
 * ({@link PoolTimesPage}); below what it does next.
 */

import { useMemo, useState } from 'react';
import { CalendarClock, ChevronRight } from 'lucide-react';
import { HEATING_WEEKDAYS, POOL_WEEKDAYS, parseScheduleAttributes, poolWindowsToPeriods } from '@hapulse/core';
import { useEntity } from '../../ha/hooks';
import { useLocale, useT } from '../../i18n/useT';
import { setSwitch } from '../../ha/pool';
import { heatingDaysName } from '../heating/heatingFormat';
import { formatPeriodTime } from '../schedule/scheduleFormat';
import { PoolCard, PoolLine } from './PoolCard';
import { PoolSwitch } from './PoolSwitch';
import { POOL_ENTITIES } from './poolConfig';
import { formatMoment } from './poolFormat';
import { PoolTimesPage, poolDayLength } from './PoolTimesPage';

const DAY = 24 * 60;

export function ScheduleCard() {
  const t = useT();
  const locale = useLocale();
  const scheduleSwitch = useEntity(POOL_ENTITIES.scheduleSwitch);
  const [editorOpen, setEditorOpen] = useState(false);
  // A fresh draft every time the page opens (PoolTimesPage takes its start once)
  const [opened, setOpened] = useState(0);

  const attrs = scheduleSwitch?.attributes;
  // The scheduler reports `triggered` for the minute after each switching: it is still on
  const enabled = scheduleSwitch?.state === 'on' || scheduleSwitch?.state === 'triggered';
  const reachable = scheduleSwitch !== undefined && scheduleSwitch.state !== 'unavailable';
  const model = useMemo(() => parseScheduleAttributes(attrs ?? {}), [attrs]);
  const periods = poolWindowsToPeriods(model.windows);

  // Saving needs the scheduler's own timeslots: without them the model is "every day, no run" and ✓ would write that
  const readable = Array.isArray(attrs?.['timeslots']);

  // What comes next, from the scheduler entity's own next_trigger/next_slot. Without times it still "switches off" at
  // midnight: nothing to announce
  const next = useMemo(() => {
    const trigger = attrs?.['next_trigger'] as string | undefined;
    if (!attrs || !trigger || model.windows.length === 0) return null;
    const slot = attrs['next_slot'] as number | undefined;
    const service = typeof slot === 'number' ? (attrs['actions'] as { service?: string }[] | undefined)?.[slot]?.service : undefined;
    const action = typeof service !== 'string' ? null : t(/turn_on$/.test(service) ? 'pool.schedule.turnsOn' : 'pool.schedule.turnsOff');
    return [formatMoment(new Date(trigger), new Date(), locale), action].filter(Boolean).join(' · ');
  }, [attrs, model, locale, t]);

  const label = t('pool.schedule.on');
  const days = heatingDaysName(t, locale, model.weekdays.map((d) => HEATING_WEEKDAYS[POOL_WEEKDAYS.indexOf(d)]!));

  return (
    <PoolCard
      className="pool-schedule"
      icon={CalendarClock}
      title={t('pool.schedule.title')}
      notes={[!enabled ? reachable && t('pool.schedule.off') : next && `${t('pool.schedule.nextAction')}: ${next}`]}
    >
      <PoolLine title={label}>
        <PoolSwitch label={label} on={enabled} disabled={!reachable} onChange={(on) => setSwitch(POOL_ENTITIES.scheduleSwitch, on)} />
      </PoolLine>
      <button
        type="button"
        className="pool-schedule__edit"
        disabled={!readable}
        onClick={() => {
          setOpened((n) => n + 1);
          setEditorOpen(true);
        }}
      >
        <span className="pool-schedule__times">
          <span className="pool-line__title">{days}</span>
          {periods.length === 0 && <span className="pool-line__detail">{t('pool.schedule.noWindows')}</span>}
          {periods.map((p) => (
            <span key={p.from} className="pool-line__detail">
              {t('heatingPlan.sheet.range', { from: formatPeriodTime(p.from, locale), to: formatPeriodTime(p.to, locale) })}
            </span>
          ))}
          {periods.length > 0 && (
            <span className={`pool-daybar${enabled ? '' : ' pool-daybar--muted'}`} aria-hidden="true">
              {model.windows.map((w) => (
                <span key={w.start} style={{ left: `${(w.start / DAY) * 100}%`, width: `${((w.stop - w.start) / DAY) * 100}%` }} />
              ))}
            </span>
          )}
        </span>
        {periods.length > 0 && <span className="pool-row__value">{poolDayLength(periods, locale)}</span>}
        {readable && <ChevronRight className="pool-row__chevron" size={17} strokeWidth={2} aria-hidden="true" />}
      </button>

      {opened > 0 && (
        <PoolTimesPage key={opened} open={editorOpen} onClose={() => setEditorOpen(false)} initial={model} readable={readable} />
      )}
    </PoolCard>
  );
}
