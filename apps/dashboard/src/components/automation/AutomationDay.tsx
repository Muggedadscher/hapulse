/** [fork] Today's runs: their number and a bar per hour; a chosen hour says how often and what ran most. */

import { useState } from 'react';
import { automationHours, automationsByHour, busiestAutomation } from '@hapulse/core';
import type { AutomationDayRuns } from '../../ha/automationRuns';
import { useLocale, useT } from '../../i18n/useT';
import { HourBars } from '../glas/HourBars';
import { waits } from '../glas/waits';
import { hourMarks, hourRangeText } from './automationText';

interface AutomationDayProps {
  day: AutomationDayRuns;
  nameOf: (automationId: string) => string;
}

export function AutomationDay({ day: { runs, failed }, nameOf }: AutomationDayProps) {
  const t = useT();
  const locale = useLocale();
  const [hour, setHour] = useState<number | null>(null);
  const hours = automationHours(runs ?? []);
  const blank = !runs && !failed;

  let left = t('entityDetail.today');
  let right = runs || blank ? t('automations.day.ran', { count: runs?.length ?? 88 }) : ''; // 88: as wide as most
  if (hour !== null && !blank) {
    const found = automationsByHour(runs ?? []).find((h) => h.hour === hour);
    const most = found && busiestAutomation(found);
    left = hourRangeText(hour, t, locale);
    if (most) left = t('automations.day.most', { hours: left, name: nameOf(most.id) });
    right = t('automations.day.times', { count: hours[hour]! });
  } else if (failed && !runs) {
    left = t('entityDetail.historyFailed');
  }

  return (
    <div className="g-auto-day">
      <p className="g-auto-day__head" data-chosen={hour !== null || undefined}>
        <span>{left}</span>
        <strong><span {...waits(blank)}>{right}</span></strong>
      </p>
      <HourBars
        values={hours}
        selected={hour}
        onSelect={setHour}
        marks={hourMarks(t, locale).at}
        end={hourMarks(t, locale).end}
        label={t('automations.day.chartAria')}
        blank={blank}
        valueText={blank ? t('common.loading') : [left, right].filter(Boolean).join(', ')}
      />
    </div>
  );
}
