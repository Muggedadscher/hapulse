/**
 * [fork] Pool page — the pool pump, after the native app (`PoolPageView`).
 *
 * The pump with its mode, the daily filter time (sun & battery and the schedule behind its "Details"), the manual run,
 * runtime and consumption, the runtime of the last days, and for HA admins the controller itself. Where two cards fit
 * beside each other, two columns that end on one line, the chart below across both.
 * Falls back to a friendly empty state when the pool entities aren't present.
 */

import { useRef, useState } from 'react';
import { Waves } from 'lucide-react';
import { EmptyState } from '../components/ui/EmptyState';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { useCanEdit } from '../ha/hooks';
import { useEntityStore } from '../stores/entityStore';
import { useT } from '../i18n/useT';
import { useLevelGrid } from '../app/glas/useLevelGrid';
import { LevelCards } from '../components/glas/LevelCards';
import { useColumns } from '../lib/useColumns';
import { PumpPanel } from '../components/pool/PumpPanel';
import { PumpManualModal } from '../components/pool/PumpManualModal';
import { PoolTargetCard } from '../components/pool/PoolTargetCard';
import { PoolBatteryCard } from '../components/pool/PoolBatteryCard';
import { ManualTimerCard } from '../components/pool/ManualTimerCard';
import { ScheduleCard } from '../components/pool/ScheduleCard';
import { PoolDataCard } from '../components/pool/PoolDataCard';
import { PoolChartCard } from '../components/pool/PoolChartCard';
import { PoolAdminCard } from '../components/pool/PoolAdminCard';
import { POOL_ENTITIES, POOL_REQUIRED_ENTITIES } from '../components/pool/poolConfig';
import './Page.css';

function PoolCards() {
  const canEdit = useCanEdit();
  const hasRuntime = useEntityStore((s) => s.entities[POOL_ENTITIES.runtimeToday] != null);
  const [manualOpen, setManualOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  const wide = useColumns(ref) > 1;

  useLevelGrid(ref, wide, [wide, canEdit], { most: 2, from: 0 });
  const filter = <PoolTargetCard details={<><PoolBatteryCard /><ScheduleCard /></>} />;
  const chart = hasRuntime && <PoolChartCard />;
  const admin = canEdit && <PoolAdminCard />;
  return (
    <div className="pool-layout" ref={ref}>
      <PumpPanel onManual={() => setManualOpen(true)} />
      {wide ? (
        <>
          <LevelCards cards={{ filter, manual: <ManualTimerCard />, data: <PoolDataCard />, admin }} />
          {chart}
        </>
      ) : (
        <>{filter}<ManualTimerCard /><PoolDataCard />{chart}{admin}</>
      )}
      <PumpManualModal open={manualOpen} onClose={() => setManualOpen(false)} />
    </div>
  );
}

export function Pool() {
  const t = useT();
  // only the presence — not the whole entity map (every state change re-rendered the page)
  const present = useEntityStore((s) => POOL_REQUIRED_ENTITIES.every((id) => s.entities[id] != null));

  return (
    <div className="page pool-page stagger-rise">
      <div className="page__header-row">
        <h1 className="page__title">{t('pool.title')}</h1>
        <PageHeaderActions />
      </div>
      {present ? <PoolCards /> : (
        <EmptyState
          icon={<Waves size={28} strokeWidth={1.75} />}
          title={t('pool.notConfigured.title')}
          description={t('pool.notConfigured.desc')}
        />
      )}
    </div>
  );
}
