/**
 * [fork] The batteries: the lowest on the system page's card, all of them by need on the page behind it. The charge is a
 * ring around the device's symbol; one that empties unusually fast says so (core `fastBatteryDrop`).
 */

import { useState } from 'react';
import { BatteryMedium } from 'lucide-react';
import { fastBatteryDrop } from '@hapulse/core';
import type { BatteryLevel, BatteryWeek, DeviceBattery } from '@hapulse/core';
import { useLocale, useT } from '../../i18n/useT';
import { Ring } from '../glas/Ring';
import type { RingTone } from '../glas/Ring';
import { Card } from '../ui/Card';
import { SystemGroup } from './SystemGroup';
import { SystemIcon } from './SystemIcon';
import { SystemCardTitle, SystemList, SystemRow } from './SystemRow';
import { percentText } from './systemText';

export const BATTERY_TONE: Record<BatteryLevel, RingTone> = { ok: 'green', medium: 'yellow', low: 'orange', critical: 'red' };

export interface BatteryListProps {
  batteries: DeviceBattery[];
  weeks: Record<string, BatteryWeek[]>;
  /** the device's symbol (core `deviceSymbol`) */
  symbolOf: (deviceId: string | null) => string;
  /** the one whose window is open */
  selected: string | null;
  onOpen: (id: string) => void;
}

export function BatteryRing({ battery, symbol, size, lineWidth, iconSize, delay }: {
  battery: DeviceBattery; symbol: string; size: number; lineWidth: number; iconSize: number; delay?: number;
}) {
  return (
    <Ring fraction={(battery.percent ?? 0) / 100} tone={battery.level ? BATTERY_TONE[battery.level] : 'green'} size={size} lineWidth={lineWidth} {...(delay ? { delay } : {})}>
      <SystemIcon name={battery.charge === null ? 'cloud-off' : symbol} size={iconSize} />
    </Ring>
  );
}

function BatteryRows({ batteries, weeks, symbolOf, selected, onOpen }: BatteryListProps) {
  const t = useT();
  const locale = useLocale();
  return batteries.map((b, i) => {
    const drop = fastBatteryDrop(weeks[b.id] ?? []);
    return (
      <SystemRow
        key={b.id}
        id={b.id}
        ring={<BatteryRing battery={b} symbol={symbolOf(b.deviceId)} size={36} lineWidth={3} iconSize={16} delay={Math.min(i, 12) * 0.06} />}
        name={b.name}
        sub={drop ? t('system.batteries.drop', { percent: percentText(drop.points, locale), weeks: drop.weeks }) : (b.room ?? undefined)}
        subTone={drop ? 'warn' : undefined}
        value={b.percent === null ? '–' : percentText(b.percent, locale)}
        valueTone={b.percent === null || b.percent > 20 ? undefined : b.percent <= 10 ? 'danger' : 'warn'}
        valueLabel={b.percent === null ? t('system.batteries.silent') : undefined}
        chevron
        selected={selected === b.id}
        onOpen={() => onOpen(b.id)}
      />
    );
  });
}

export function BatteriesCard({ batteries, limit, onAll, ...list }: BatteryListProps & { limit: number; onAll: () => void }) {
  const t = useT();
  if (batteries.length === 0) return null;
  const known = batteries.filter((b) => b.charge !== null);
  const silent = batteries.length - known.length;
  return (
    <Card className="batteries-card card--scroll-body">
      <SystemCardTitle block="batteries-card" icon={<BatteryMedium size={18} strokeWidth={2} />} title={t('system.batteries.title')} onOpen={onAll} />
      <SystemList label={t('system.batteries.listAria')}>
        <BatteryRows {...list} batteries={known.slice(0, limit)} />
        {silent > 0 && <SystemRow id="silent" name={t('system.batteries.silentCount', { count: silent })} chevron onOpen={onAll} />}
      </SystemList>
    </Card>
  );
}

export function BatteriesPage({ batteries, ...list }: BatteryListProps) {
  const t = useT();
  const locale = useLocale();
  const [allSilent, setAllSilent] = useState(false);
  const silent = batteries.filter((b) => b.charge === null);
  // three stand for the rest, unless that would hide a single one
  const folded = !allSilent && silent.length > 4;
  const groups = [
    { key: 'low', all: batteries.filter((b) => b.low) },
    { key: 'silent', all: silent },
    { key: 'fine', all: batteries.filter((b) => b.charge !== null && !b.low) },
  ] as const;
  return groups.map(({ key, all }) => all.length > 0 && (
    <SystemGroup key={key} title={t(`system.batteries.${key}`)} note={new Intl.NumberFormat(locale).format(all.length)}>
      <SystemList>
        <BatteryRows {...list} batteries={key === 'silent' && folded ? all.slice(0, 3) : all} />
        {key === 'silent' && folded && (
          <SystemRow id="more" action name={t('system.batteries.more', { count: silent.length - 3 })} onOpen={() => setAllSilent(true)} />
        )}
      </SystemList>
    </SystemGroup>
  ));
}
