/**
 * [fork] Everything that does not answer, sorted by what one can do about it: devices in rooms that are gone altogether,
 * those that answer in part, and what belongs to no room, by integration (a page of its own). A tap opens the device.
 */

import { useState } from 'react';
import { CircleCheck } from 'lucide-react';
import type { DeviceModel, HassEntityMap, UnavailableDevice, UnavailableReport } from '@hapulse/core';
import { useLocale, useT } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName';
import { DeviceDetailsModal } from '../devices/DeviceDetailsModal';
import { integrationLabel } from '../devices/deviceMeta';
import { Card } from '../ui/Card';
import { EmptyState } from '../ui/EmptyState';
import { SystemGroup } from './SystemGroup';
import { SystemIcon } from './SystemIcon';
import { SystemList, SystemRow } from './SystemRow';

function AllReachable() {
  const t = useT();
  return <EmptyState icon={<CircleCheck size={28} />} title={t('system.unavailable.none')} />;
}

interface UnavailablePageProps {
  report: UnavailableReport;
  symbolOf: (deviceId: string | null) => string;
  onIntegration: (platform: string | null) => void;
}

export function UnavailablePage({ report, symbolOf, onIntegration }: UnavailablePageProps) {
  const t = useT();
  const locale = useLocale();
  const [open, setOpen] = useState<DeviceModel | null>(null);
  const [allPartly, setAllPartly] = useState(false);
  const { rooms, partly, elsewhere } = report;
  // four stand for the rest, unless that would hide a single one
  const folded = !allPartly && partly.length > 5;
  const row = ({ device, down, total }: UnavailableDevice) => (
    <SystemRow
      key={device.id}
      id={device.id}
      icon={<SystemIcon name={symbolOf(device.id)} size={18} />}
      round
      name={device.name}
      sub={integrationLabel(t, device.integration)}
      value={t('system.unavailable.partOf', { down, total })}
      chevron
      onOpen={() => setOpen(device)}
    />
  );
  if (report.count === 0) return <AllReachable />;
  return (
    <>
      {rooms.length > 0 && (
        <SystemGroup title={t('system.unavailable.roomsOut')} note={t('devices.hero.deviceCount', { count: report.devicesOut })} card={false}>
          {rooms.map((room) => (
            <div key={room.id} className="g-sys-room">
              <h3 className="g-sys-room__name">{room.name}</h3>
              <Card className="settings-card"><SystemList>{room.devices.map(row)}</SystemList></Card>
            </div>
          ))}
        </SystemGroup>
      )}
      {partly.length > 0 && (
        <SystemGroup title={t('system.unavailable.roomsPartly')} note={t('devices.hero.deviceCount', { count: partly.length })}>
          <SystemList>
            {(folded ? partly.slice(0, 4) : partly).map(row)}
            {folded && <SystemRow id="more" action name={t('system.batteries.more', { count: partly.length - 4 })} onOpen={() => setAllPartly(true)} />}
          </SystemList>
        </SystemGroup>
      )}
      {elsewhere.length > 0 && (
        <SystemGroup
          title={t('system.unavailable.elsewhere')}
          note={t('system.unavailable.entityCount', { count: elsewhere.reduce((n, i) => n + i.entityIds.length, 0) })}
        >
          <SystemList>
            {elsewhere.map(({ platform, entityIds }) => (
              <SystemRow
                key={platform ?? '-'}
                id={platform ?? '-'}
                name={integrationLabel(t, platform)}
                value={new Intl.NumberFormat(locale).format(entityIds.length)}
                chevron
                onOpen={() => onIntegration(platform)}
              />
            ))}
          </SystemList>
        </SystemGroup>
      )}
      <DeviceDetailsModal device={open} open={open !== null} onClose={() => setOpen(null)} />
    </>
  );
}

/** What of one integration does not answer and belongs to no room. */
export function IntegrationPage({ ids, entities, onOpen }: { ids: string[]; entities: HassEntityMap; onOpen: (id: string) => void }) {
  const nameOf = useEntityName();
  if (ids.length === 0) return <AllReachable />;
  return (
    <section className="settings-page__section">
      <Card className="settings-card">
        <SystemList>
          {ids.map((id) => <SystemRow key={id} id={id} name={entities[id] ? nameOf(entities[id]) : id} chevron onOpen={() => onOpen(id)} />)}
        </SystemList>
      </Card>
    </section>
  );
}
