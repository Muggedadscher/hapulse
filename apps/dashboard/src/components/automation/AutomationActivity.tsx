/**
 * [fork] What ran: the automations that ran last with what started them on the page's card, the whole day hour by hour on
 * the page behind it. A tap opens the automation's window.
 */

import { ChevronRight } from 'lucide-react';
import { automationsByHour } from '@hapulse/core';
import type { AutomationItem } from '@hapulse/core';
import type { AutomationDayRuns } from '../../ha/automationRuns';
import { useLocale, useT } from '../../i18n/useT';
import { Card } from '../ui/Card';
import { SystemGroup } from '../system/SystemGroup';
import { SystemList, SystemRow } from '../system/SystemRow';
import { AutomationDay } from './AutomationDay';
import type { AutomationListProps } from './AutomationGroupCard';
import { hourText, timeText, whenText } from './automationText';
import { useTrigger } from './useTrigger';
import './AutomationCards.css';

const line = (...parts: (string | null)[]) => parts.filter(Boolean).join(' · ') || undefined;

export function AutomationActivityCard({ recent, runsOf, now, openId, onOpen, onAll }: AutomationListProps & { recent: AutomationItem[]; onAll: () => void }) {
  const t = useT();
  const locale = useLocale();
  const triggerOf = useTrigger();
  return (
    <Card className="auto-feed-card card--scroll-body">
      <div className="auto-feed-card__header">
        <span className="auto-feed-card__title">{t('automations.activity.title')}</span>
        <button type="button" className="g-card-head__link" onClick={onAll}>
          {t('automations.activity.all')}
          <ChevronRight size={16} strokeWidth={2.25} aria-hidden="true" />
        </button>
      </div>
      <SystemList label={t('automations.activity.listAria')}>
        {recent.map((a) => {
          const run = runsOf.get(a.id)?.[0];
          const trigger = triggerOf(run?.trigger ?? null);
          return (
            <SystemRow
              key={a.id}
              id={a.id}
              icon={trigger.icon}
              round
              name={a.name}
              // a time with its day goes first in the second line: beside the name it leaves a long word too little room
              sub={run ? line(trigger.text) : whenText(a.lastRun, now, t, locale)}
              value={run && timeText(a.lastRun!, locale)}
              selected={a.id === openId}
              onOpen={() => onOpen(a.id)}
            />
          );
        })}
      </SystemList>
    </Card>
  );
}

interface AutomationActivityPageProps {
  day: AutomationDayRuns;
  nameOf: (automationId: string) => string;
  openId: string | null;
  onOpen: (automationId: string) => void;
}

export function AutomationActivityPage({ day, nameOf, openId, onOpen }: AutomationActivityPageProps) {
  const t = useT();
  const locale = useLocale();
  const triggerOf = useTrigger();
  return (
    <>
      <Card className="settings-card g-auto-day-card"><AutomationDay key={day.day} day={day} nameOf={nameOf} /></Card>
      {automationsByHour(day.runs ?? []).map(({ hour, count, rows }) => (
        <SystemGroup key={hour} title={hourText(hour, t, locale)} note={t('automations.day.times', { count })}>
          <SystemList>
            {rows.map((row) => {
              const trigger = triggerOf(row.trigger);
              return (
                <SystemRow
                  key={row.id}
                  id={row.id}
                  icon={trigger.icon}
                  round
                  name={nameOf(row.id)}
                  sub={line(row.count > 1 ? t('automations.day.times', { count: row.count }) : null, trigger.text)}
                  value={timeText(row.last, locale)}
                  selected={row.id === openId}
                  onOpen={() => onOpen(row.id)}
                />
              );
            })}
          </SystemList>
        </SystemGroup>
      ))}
    </>
  );
}
