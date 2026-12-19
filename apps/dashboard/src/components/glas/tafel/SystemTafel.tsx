/**
 * [fork] The system page's head in Glas (plan docs/glas/PLAN-TAFELN.md): the health as the head, CPU,
 * memory and disk as rings coloured by thresholds (warn above 75/80 %, critical above
 * 90 %), low batteries and unavailable devices as note rows.
 */

import React from 'react';
import { Battery, WifiOff } from 'lucide-react';
import { pickSystemMetrics } from '@hapulse/core';
import type { HassEntity, SystemMonitorIndex } from '@hapulse/core';
import { Card } from '../../ui/Card';
import { useLocale, useT } from '../../../i18n/useT';
import { TafelHead, TafelNotes, TafelRings } from './Tafel';
import type { TafelGauge, TafelNote } from './Tafel';
import { HealthIcon, healthTone } from './health';

interface SystemTafelProps {
  systemMonitorEntities: HassEntity[];
  systemMonitorIndex: SystemMonitorIndex;
  lowBatteryCount: number;
  unavailableCount: number;
}

type SystemHealth = 'healthy' | 'warning' | 'critical' | 'unknown';

function deriveHealth(
  cpu: HassEntity | undefined,
  mem: HassEntity | undefined,
  disk: HassEntity | undefined,
): SystemHealth {
  const c = cpu ? parseFloat(cpu.state) : NaN;
  const m = mem ? parseFloat(mem.state) : NaN;
  const d = disk ? parseFloat(disk.state) : NaN;

  if (isNaN(c) && isNaN(m) && isNaN(d)) return 'unknown';

  if ((!isNaN(c) && c > 90) || (!isNaN(m) && m > 90) || (!isNaN(d) && d > 90)) return 'critical';
  if ((!isNaN(c) && c > 75) || (!isNaN(m) && m > 80) || (!isNaN(d) && d > 80)) return 'warning';
  return 'healthy';
}

function gaugeTone(value: number, warnAt: number, critAt: number): TafelGauge['tone'] {
  if (value > critAt) return 'danger';
  if (value > warnAt) return 'warn';
  return 'ok';
}

export function SystemTafel({ systemMonitorEntities, systemMonitorIndex, lowBatteryCount, unavailableCount }: SystemTafelProps) {
  const t = useT();
  const locale = useLocale();
  const { cpu, memory, disk } = pickSystemMetrics(systemMonitorEntities, systemMonitorIndex);
  const health = deriveHealth(cpu, memory, disk);
  const value = (e: HassEntity | undefined) => (e ? parseFloat(e.state) : NaN);
  // the percent sign as the UI language writes it (German "82 %", English "82%")
  const pct = (v: number) => new Intl.NumberFormat(locale, { style: 'percent', maximumFractionDigits: 0 }).format(Math.round(v) / 100);

  const gauges: TafelGauge[] = [];
  const metrics: [string, HassEntity | undefined, 'system.hero.chip.cpu' | 'system.hero.chip.ram' | 'system.hero.chip.disk', number, number][] = [
    ['cpu', cpu, 'system.hero.chip.cpu', 75, 90],
    ['ram', memory, 'system.hero.chip.ram', 80, 90],
    ['disk', disk, 'system.hero.chip.disk', 80, 90],
  ];
  for (const [key, entity, label, warnAt, critAt] of metrics) {
    const v = value(entity);
    if (!isNaN(v)) gauges.push({ key, label: t(label), value: pct(v), pct: v, tone: gaugeTone(v, warnAt, critAt) });
  }

  const notes: TafelNote[] = [];
  if (lowBatteryCount > 0) {
    notes.push({ key: 'battery', tone: 'warn', icon: <Battery size={18} strokeWidth={2} />, text: t('system.hero.lowBatteryCount', { count: lowBatteryCount }) });
  }
  if (unavailableCount > 0) {
    notes.push({ key: 'unavailable', tone: 'warn', icon: <WifiOff size={18} strokeWidth={2} />, text: t('system.hero.unavailableCount', { count: unavailableCount }) });
  }

  const status =
    health === 'healthy' ? t('system.hero.status.healthy') :
    health === 'warning' ? t('system.hero.status.warning') :
    health === 'critical' ? t('system.hero.status.critical') : t('system.hero.status.unknown');

  return (
    <Card className="system-hero-card g-tafel" data-health={health}>
      <TafelHead icon={<HealthIcon health={health} />} tone={healthTone(health)} title={status} />
      <TafelRings items={gauges} />
      <TafelNotes items={notes} />
      {gauges.length === 0 && notes.length === 0 && <p className="g-tafel__empty">{t('system.hero.noMetrics')}</p>}
    </Card>
  );
}
