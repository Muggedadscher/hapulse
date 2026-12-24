/** [fork] System Monitor's values as one list, a percentage with its bar; a tap opens the value's history. */

import { Monitor } from 'lucide-react';
import { metricLoad } from '@hapulse/core';
import type { SystemMetric } from '@hapulse/core';
import { useLocale, useT } from '../../i18n/useT';
import { Card } from '../ui/Card';
import { SystemList, SystemRow } from './SystemRow';
import { metricText } from './systemText';

export function SystemMonitorCard({ rows, onOpen }: { rows: SystemMetric[]; onOpen: (entityId: string) => void }) {
  const t = useT();
  const locale = useLocale();
  if (rows.length === 0) return null;
  return (
    <Card className="sys-monitor-card card--scroll-body">
      <div className="sys-monitor-card__header">
        <span className="sys-monitor-card__icon-chip" aria-hidden="true"><Monitor size={18} strokeWidth={2} /></span>
        <span className="sys-monitor-card__title">{t('system.monitor.title')}</span>
      </div>
      <SystemList label={t('system.monitor.title')}>
        {rows.map((m) => (
          <SystemRow
            key={m.id}
            id={m.id}
            name={m.name}
            value={metricText(m, t, locale)}
            bar={m.percent !== null && (
              <span className="g-sys-bar" data-load={metricLoad(m.percent)} aria-hidden="true">
                <span style={{ width: `${m.percent}%` }} />
              </span>
            )}
            onOpen={() => onOpen(m.id)}
          />
        ))}
      </SystemList>
    </Card>
  );
}
