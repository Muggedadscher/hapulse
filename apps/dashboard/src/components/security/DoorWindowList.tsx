import React, { useEffect, useRef, useState } from 'react';
import { DoorOpen, DoorClosed, Grid2x2 } from 'lucide-react';
import { contactStatus, sortContacts } from '@hapulse/core'; // [fork]
import type { HassEntity, Room } from '@hapulse/core';
import { useT } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName'; // [fork]
import { getRoomName, relativeTime } from './roomUtils';
import { LEVEL_REST, LevelRest } from '../glas/LevelRest'; // [fork]
import { RowsMotion } from '../glas/RowsMotion'; // [fork]
import { StateSpan } from '../glas/StateSpan'; // [fork]
import './MotionList.css'; // shares the same list row styles

function SensorIcon({ entity }: { entity: HassEntity }) {
  const dc = entity.attributes['device_class'] as string | undefined;
  const isOpen = entity.state === 'on';
  if (dc === 'window' || dc === 'opening') {
    return <Grid2x2 size={18} strokeWidth={1.75} />;
  }
  return isOpen
    ? <DoorOpen size={18} strokeWidth={1.75} />
    : <DoorClosed size={18} strokeWidth={1.75} />;
}

function isWindowClass(entity: HassEntity): boolean {
  const dc = entity.attributes['device_class'] as string | undefined;
  return dc === 'window' || dc === 'opening';
}

interface DoorWindowListProps {
  sensors: HassEntity[];
  rooms: Room[];
}

export function DoorWindowList({ sensors, rooms }: DoorWindowListProps) {
  const t = useT();
  const nameOf = useEntityName(); // [fork]
  const list = useRef<HTMLDivElement>(null); // [fork]
  const [all, setAll] = useState(false); // [fork]
  const [tick, setTick] = useState(0);

  useEffect(() => {
    const interval = setInterval(() => setTick((t) => t + 1), 30_000);
    return () => clearInterval(interval);
  }, []);

  const sorted = sortContacts(sensors); // [fork] open, then without a connection, then closed

  return (
    <>
    <div className="motion-list" ref={list} data-level="rows" data-level-least={all ? sorted.length : 3} data-level-rest={LEVEL_REST}>{/* [fork] level */}
      {sorted.map((sensor) => {
        const status = contactStatus(sensor.state); // [fork]
        const isOpen = status === 'open';
        const isWin  = isWindowClass(sensor);
        // doors open → danger (red); windows open → warning (amber)
        const alertClass = isWin ? 'active' : 'danger';
        const iconClass = isOpen ? alertClass : status === 'unavailable' ? 'active' : null; // [fork] amber without a connection
        const name = nameOf(sensor);
        const roomName = getRoomName(sensor.entity_id, rooms);
        void tick;

        return (
          <div key={sensor.entity_id} className="motion-list__row">
            <StateSpan on={isOpen} icon className={`motion-list__icon${iconClass ? ` motion-list__icon--${iconClass}` : ''}`}>{/* [fork] */}
              <SensorIcon entity={sensor} />
            </StateSpan>
            <div className="motion-list__name-col">
              <span className="motion-list__name">{name}</span>
              {roomName && <span className="motion-list__room">{roomName}</span>}
            </div>
            <div className="motion-list__right">
              <StateSpan on={status} className={`motion-list__pill motion-list__pill--${iconClass ?? 'clear'}`}>
                {isOpen && <span className="motion-list__dot" aria-hidden="true" />}
                {status === 'unavailable' ? t('energy.battery.unavailable') /* [fork] */ : isOpen ? t('security.sensor.open') : t('security.sensor.closed')}
              </StateSpan>
              <span className="motion-list__time">{relativeTime(t, sensor.last_changed)}</span>
            </div>
          </div>
        );
      })}
    </div>
    <LevelRest count={sorted.length} onAll={() => setAll(true)} />{/* [fork] */}
    <RowsMotion of={list} order={sorted.map((s) => s.entity_id).join()} />{/* [fork] an opened door glides to the top */}
    </>
  );
}
