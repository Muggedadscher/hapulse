/**
 * ActivityCard — [fork] the five devices that changed last, as in the native app: the system page's rows
 * (`SystemActivity`), a tap opens the device; "Details" leads to the system page.
 */
import React from 'react';
import { useNavigate } from 'react-router';
import { useShallow } from 'zustand/react/shallow';
import { recentChanges } from '@hapulse/core';
import type { HassEntityMap } from '@hapulse/core';
import { useT } from '../../i18n/useT';
import { useEntityStore } from '../../stores/entityStore';
import { useSettingsStore } from '../../stores/settingsStore';
import { useUIStore } from '../../stores/uiStore';
import { ChangeList } from '../system/SystemActivity';
import { Card } from '../ui/Card';
import { HomeCardHead } from '../glas/home/HomeCardHead'; // [fork]
import './ActivityCard.css';

export function ActivityCard({ entities }: { entities: HassEntityMap }) {
  const navigate = useNavigate();
  const t = useT();
  const registries = useEntityStore((s) => s.registries);
  const hidden = useSettingsStore(useShallow((s) => s.customization.hiddenEntities));
  const openEntityDetail = useUIStore((s) => s.openEntityDetail);
  const recent = recentChanges(entities, hidden);

  if (recent.length === 0) return null;

  return (
    <Card className="activity-card card--scroll-body">
      <HomeCardHead title={t('home.activity.title')} onOpen={() => void navigate('/system')} />
      <ChangeList items={recent} registries={registries} onOpen={openEntityDetail} />
    </Card>
  );
}
