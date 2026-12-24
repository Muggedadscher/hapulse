/**
 * [fork] A category with how many of its automations are on, then its rows: name without the category's in front, when it
 * ran last and how often today with a small bar per hour, its switch. A tap on the name opens the automation's window.
 */

import { automationHours, automationShortName } from '@hapulse/core';
import type { AutomationGroup, AutomationItem, AutomationRun } from '@hapulse/core';
import { useLocale, useT } from '../../i18n/useT';
import { HourSpark } from '../glas/HourBars';
import { Card } from '../ui/Card';
import { AutomationSwitch } from './AutomationSwitch';
import { groupText, whenText } from './automationText';
import './AutomationCards.css';

export interface AutomationListProps {
  /** today's runs by automation, newest first */
  runsOf: ReadonlyMap<string, AutomationRun[]>;
  now: number;
  /** the automation whose window is open */
  openId: string | null;
  onOpen: (automationId: string) => void;
}

interface AutomationRowProps extends AutomationListProps {
  item: AutomationItem;
}

function AutomationRow({ item, runsOf, now, openId, onOpen }: AutomationRowProps) {
  const t = useT();
  const locale = useLocale();
  const runs = runsOf.get(item.id) ?? [];
  const when = whenText(item.lastRun, now, t, locale);
  return (
    <li className="auto-cat-row" data-state={item.state} data-selected={item.id === openId || undefined}>
      <button type="button" className="auto-cat-row__open" data-id={item.id} aria-expanded={item.id === openId || undefined} onClick={() => onOpen(item.id)}>
        <span className="auto-cat-row__name">{automationShortName(item.name, item.category)}</span>
        <span className="auto-cat-row__time" data-running={item.running || undefined}>
          {item.running ? (
            t('automations.row.running')
          ) : item.state === 'unavailable' ? (
            t('entityState.unavailable')
          ) : (
            <>
              <span>{runs.length > 1 ? `${when} · ${t('automations.day.times', { count: runs.length })}` : when}</span>
              {runs.length > 0 && <HourSpark values={automationHours(runs)} />}
            </>
          )}
        </span>
      </button>
      <AutomationSwitch item={item} />
    </li>
  );
}

export function AutomationGroupCard({ group: { category, items, active }, ...list }: AutomationListProps & { group: AutomationGroup }) {
  const t = useT();
  const title = groupText(category, t);
  return (
    <Card className="auto-cat-card card--scroll-body">
      <div className="auto-cat-card__header">
        <span className="auto-cat-card__title">{title}</span>
        <span className="auto-cat-card__count">
          {active === items.length
            ? t('automations.category.active', { count: active })
            : t('automations.category.countAria', { active, total: items.length })}
        </span>
      </div>
      <ul className="auto-cat-card__list card-scroll-body" aria-label={t('automations.category.listAria', { category: title })}>
        {items.map((item) => (
          <AutomationRow key={item.id} item={item} {...list} />
        ))}
      </ul>
    </Card>
  );
}
