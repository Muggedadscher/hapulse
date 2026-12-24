/**
 * [fork] The automations page's head in Glas, as in the native app: what ran last, the day's runs by hour (from 560 px
 * beside it), then the counts: total, active, disabled, categories. Without any run the head says so ("Nie").
 */

import { CheckCircle, Tag, Workflow, XCircle } from 'lucide-react';
import { formatNumber } from '@hapulse/core';
import type { AutomationSummary } from '@hapulse/core';
import type { AutomationDayRuns } from '../../../ha/automationRuns';
import { useLocale, useT } from '../../../i18n/useT';
import { AutomationDay } from '../../automation/AutomationDay';
import { whenText } from '../../automation/automationText';
import { Card } from '../../ui/Card';
import { TafelGrid, TafelHead, TAFEL_ICON } from './Tafel';

interface AutomationsTafelProps {
  summary: AutomationSummary;
  day: AutomationDayRuns;
  nameOf: (automationId: string) => string;
  now: number;
}

export function AutomationsTafel({ summary: { total, active, disabled, categories, last }, day, nameOf, now }: AutomationsTafelProps) {
  const t = useT();
  const locale = useLocale();
  const n = (v: number) => formatNumber(v, locale, { maxDecimals: 0 });
  const when = whenText(last?.lastRun ?? null, now, t, locale);
  return (
    <Card className="auto-hero-card g-tafel">
      <div className="g-auto-top">
        <TafelHead
          icon={<Workflow size={28} strokeWidth={1.75} />}
          tone="none"
          kicker={t('automations.hero.lastRan')}
          title={last?.name ?? when}
          sub={last && when}
        />
        <AutomationDay key={day.day} day={day} nameOf={nameOf} />
      </div>
      <TafelGrid
        items={[
          { key: 'total', icon: <Workflow size={TAFEL_ICON} strokeWidth={2} />, label: t('automations.title'), value: n(total) },
          { key: 'active', icon: <CheckCircle size={TAFEL_ICON} strokeWidth={2} />, label: t('automations.hero.statActive'), value: n(active) },
          { key: 'disabled', icon: <XCircle size={TAFEL_ICON} strokeWidth={2} />, label: t('automations.hero.statDisabled'), value: n(disabled) },
          { key: 'categories', icon: <Tag size={TAFEL_ICON} strokeWidth={2} />, label: t('automations.hero.categoryLabel', { count: categories }), value: n(categories) },
        ]}
      />
    </Card>
  );
}
