/** [fork] The last changes: a few on the overview's and the system page's card, fifty by days on the page behind it. A tap opens the device. */

import { Activity } from 'lucide-react';
import { changeDays, changeSymbol, recentChanges } from '@hapulse/core';
import type { HassEntity, HassEntityMap, Registries } from '@hapulse/core';
import { useMemo, useState } from 'react';
import { useLocale, useStateLabel, useT } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName';
import { useMinute } from '../../lib/useMinute';
import { shortActivityDescription } from '../home/activityText';
import { Card } from '../ui/Card';
import { SystemIcon } from './SystemIcon';
import { SystemCardTitle, SystemList, SystemRow } from './SystemRow';
import '../home/ActivityCard.css';
import { SystemGroup } from './SystemGroup';
import { changeTime, dayTitle } from './systemText';

interface SystemActivityProps {
  entities: HassEntityMap;
  registries: Registries | null;
  hidden: string[];
  onOpen: (entityId: string) => void;
}

/** The entities that belong to a camera: its motion gets the camera's symbol. */
function useCameraParts(registries: Registries | null): Set<string> {
  return useMemo(() => {
    const entries = registries?.entities ?? [];
    const cameras = new Set(entries.flatMap((e) => (e.entity_id.startsWith('camera.') && e.device_id ? [e.device_id] : [])));
    return new Set(entries.flatMap((e) => (e.device_id && cameras.has(e.device_id) ? [e.entity_id] : [])));
  }, [registries]);
}

/** Since when a change is new here: after the newest one that stood in the list when it came up (Home Assistant's time). */
function useNewSince(items: HassEntity[]): number {
  const [since, setSince] = useState<number | null>(null);
  const newest = items[0] && Date.parse(items[0].last_changed);
  if (since === null && newest !== undefined) setSince(newest);
  return since ?? newest ?? 0;
}

interface ChangeRowsProps {
  items: HassEntity[];
  registries: Registries | null;
  newSince: number;
  underDay?: boolean;
  onOpen: (id: string) => void;
}

function ChangeRows({ items, registries, newSince, underDay, onOpen }: ChangeRowsProps) {
  const t = useT();
  const locale = useLocale();
  const stateLabel = useStateLabel();
  const nameOf = useEntityName();
  const cameraParts = useCameraParts(registries);
  // a change can come after the minute the page last read
  const now = Math.max(useMinute().getTime(), Date.now());
  return items.map((e) => (
    <SystemRow
      key={e.entity_id}
      id={e.entity_id}
      icon={<SystemIcon name={changeSymbol(e, cameraParts.has(e.entity_id))} size={18} />}
      round
      name={nameOf(e, e.entity_id.split('.')[1]).replace(/_/g, ' ')}
      sub={shortActivityDescription(e, t, stateLabel)}
      value={changeTime(Date.parse(e.last_changed), now, t, locale, underDay)}
      glow={Date.parse(e.last_changed) > newSince ? e.last_changed : undefined}
      onOpen={() => onOpen(e.entity_id)}
    />
  ));
}

/** The rows of a card. */
export function ChangeList({ items, registries, onOpen, least }: Pick<ChangeRowsProps, 'items' | 'registries' | 'onOpen'> & { least?: number }) {
  const t = useT();
  const newSince = useNewSince(items);
  return (
    <SystemList label={t('home.activity.listAria')} least={least}>
      <ChangeRows items={items} registries={registries} newSince={newSince} onOpen={onOpen} />
    </SystemList>
  );
}

export function SystemActivityCard({ entities, registries, hidden, limit, onOpen, onAll }: SystemActivityProps & { limit: number; onAll: () => void }) {
  const t = useT();
  const items = recentChanges(entities, hidden, limit);
  if (items.length === 0) return null;
  return (
    <Card className="activity-card">
      <SystemCardTitle block="activity-card" icon={<Activity size={18} strokeWidth={2} />} title={t('home.activity.title')} onOpen={onAll} />
      <ChangeList items={items} registries={registries} onOpen={onOpen} least={3} />
    </Card>
  );
}

export function SystemActivityPage({ entities, registries, hidden, onOpen }: SystemActivityProps) {
  const t = useT();
  const locale = useLocale();
  const now = useMinute().getTime();
  const changes = recentChanges(entities, hidden, 50);
  const newSince = useNewSince(changes);
  return changeDays(changes).map(({ day, items }) => (
    <SystemGroup key={day} title={dayTitle(day, now, t, locale)}>
      <SystemList>
        <ChangeRows items={items} registries={registries} newSince={newSince} underDay onOpen={onOpen} />
      </SystemList>
    </SystemGroup>
  ));
}
