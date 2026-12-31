/** [fork] PoolDataCard — runtime and consumption; each figure opens its history (upstream's entity detail). */

import { ChevronRight, Clock, Zap } from 'lucide-react';
import { formatEntityState } from '@hapulse/core';
import { useEntity } from '../../ha/hooks';
import { useLocale, useT } from '../../i18n/useT';
import type { TKey } from '../../i18n/useT';
import { useUIStore } from '../../stores/uiStore';
import { PoolCard } from './PoolCard';
import { POOL_ENTITIES } from './poolConfig';

const FIGURES: { id: string; label: TKey }[] = [
  { id: POOL_ENTITIES.runtimeToday, label: 'pool.data.runtimeToday' },
  { id: POOL_ENTITIES.consumptionToday, label: 'pool.data.consumptionToday' },
  { id: POOL_ENTITIES.consumptionWeek, label: 'pool.data.consumptionWeek' },
  { id: POOL_ENTITIES.consumptionMonth, label: 'pool.data.consumptionMonth' },
];

function Figure({ id, label }: { id: string; label: string }) {
  const locale = useLocale();
  const entity = useEntity(id);
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  if (!entity) return null;
  const Icon = id === POOL_ENTITIES.runtimeToday ? Clock : Zap;
  const row = (
    <>
      <span className="pool-row__icon" aria-hidden="true"><Icon size={20} strokeWidth={2} /></span>
      <span className="pool-row__title">{label}</span>
      <span className="pool-row__value">{formatEntityState(entity, locale)}</span>
    </>
  );
  if (Number.isNaN(parseFloat(entity.state))) return <div className="pool-row">{row}</div>;
  return (
    <button type="button" className="pool-row" onClick={() => openEntityDetail(id)}>
      {row}
      <ChevronRight className="pool-row__chevron" size={17} strokeWidth={2} aria-hidden="true" />
    </button>
  );
}

export function PoolDataCard() {
  const t = useT();
  return (
    <PoolCard className="pool-data" icon={Zap} title={t('pool.data.title')} spread>
      {FIGURES.map((f) => <Figure key={f.id} id={f.id} label={t(f.label)} />)}
    </PoolCard>
  );
}
