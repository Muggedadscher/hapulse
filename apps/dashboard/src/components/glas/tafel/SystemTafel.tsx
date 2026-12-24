/**
 * [fork] The system page's head in Glas, as in the native app: the server's health with Home Assistant's version, CPU,
 * memory and disk as rings (core `systemTafel` has the thresholds), weak batteries and what does not answer as rows
 * that lead to their pages.
 */

import React from 'react';
import { BatteryLow, CloudOff } from 'lucide-react';
import type { SystemGauge, SystemLoad, SystemTafelFacts, UnavailableReport } from '@hapulse/core';
import { Card } from '../../ui/Card';
import { useLocale, useT } from '../../../i18n/useT';
import type { TKey } from '../../../i18n/useT';
import { percentText } from '../../system/systemText';
import type { RingTone } from '../Ring';
import { TafelHead, TafelNotes, TafelRings } from './Tafel';
import type { TafelNote } from './Tafel';
import { HealthIcon, healthTone } from './health';

const LOAD_TONE: Record<SystemLoad, RingTone> = { ok: 'green', warning: 'yellow', critical: 'red' };
const GAUGE_NAME: Record<SystemGauge['kind'], TKey> = {
  cpu: 'system.hero.chip.cpu',
  ram: 'system.hero.chip.ram',
  disk: 'system.hero.chip.disk',
};

interface SystemTafelProps {
  tafel: SystemTafelFacts;
  /** Home Assistant's, where the connection has said it */
  version: string | undefined;
  lowBatteries: number;
  unavailable: Pick<UnavailableReport, 'count' | 'devicesOut'>;
  onGauge: (entityId: string) => void;
  onBatteries: () => void;
  onUnavailable: () => void;
}

export function SystemTafel({ tafel, version, lowBatteries, unavailable, onGauge, onBatteries, onUnavailable }: SystemTafelProps) {
  const t = useT();
  const locale = useLocale();
  const { level, gauges } = tafel;

  const notes: TafelNote[] = [];
  if (lowBatteries > 0) {
    notes.push({
      key: 'battery',
      tone: 'warn',
      icon: <BatteryLow size={20} strokeWidth={2} aria-hidden="true" />,
      text: t('system.hero.lowBatteryCount', { count: lowBatteries }),
      onOpen: onBatteries,
    });
  }
  if (unavailable.count > 0) {
    notes.push({
      key: 'unavailable',
      tone: 'none',
      icon: <CloudOff size={20} strokeWidth={2} aria-hidden="true" />,
      text: t('system.hero.unavailableCount', { count: unavailable.count }),
      sub: unavailable.devicesOut > 0 ? t('system.unavailable.devicesOut', { count: unavailable.devicesOut }) : undefined,
      onOpen: onUnavailable,
    });
  }

  return (
    <Card className="system-hero-card g-tafel" data-health={level}>
      <TafelHead
        icon={<HealthIcon health={level} />}
        tone={healthTone(level)}
        kicker={version ? `Home Assistant ${version}` : 'Home Assistant'}
        title={t(`system.hero.status.${level}`)}
      />
      {gauges.length > 0 ? (
        <TafelRings
          items={gauges.map((g) => ({
            key: g.kind,
            label: t(GAUGE_NAME[g.kind]),
            value: percentText(g.value, locale),
            pct: g.value,
            tone: LOAD_TONE[g.load],
            onOpen: () => onGauge(g.entityId),
          }))}
        />
      ) : (
        <p className="g-tafel__empty">{t('system.hero.noMetrics')}</p>
      )}
      <TafelNotes items={notes} />
    </Card>
  );
}
