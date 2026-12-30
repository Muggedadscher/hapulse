import React, { useEffect, useRef, useState } from 'react';
import { Activity, UserCheck } from 'lucide-react';
import type { HassEntity, Room } from '@hapulse/core';
import { useT } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName'; // [fork]
import { getRoomName, relativeTime } from './roomUtils';
import { LEVEL_REST, LevelRest } from '../glas/LevelRest'; // [fork]
import { RowsMotion } from '../glas/RowsMotion'; // [fork]
import { StateSpan } from '../glas/StateSpan'; // [fork]
import './MotionList.css';

function MotionIcon({ entity }: { entity: HassEntity }) {
  const dc = entity.attributes['device_class'] as string | undefined;
  if (dc === 'presence' || dc === 'occupancy') {
    return <UserCheck size={18} strokeWidth={1.75} />;
  }
  return <Activity size={18} strokeWidth={1.75} />;
}

interface MotionListProps {
  sensors: HassEntity[];
  rooms: Room[];
}

export function MotionList({ sensors, rooms }: MotionListProps) {
  const t = useT();
  const nameOf = useEntityName(); // [fork]
  const list = useRef<HTMLDivElement>(null); // [fork]
  const [all, setAll] = useState(false); // [fork]
  const [tick, setTick] = useState(0);

  useEffect(() => {
    const interval = setInterval(() => setTick((t) => t + 1), 30_000);
    return () => clearInterval(interval);
  }, []);

  const sorted = [...sensors].sort((a, b) => {
    const aActive = a.state === 'on' ? 0 : 1;
    const bActive = b.state === 'on' ? 0 : 1;
    return aActive - bActive;
  });

  return (
    <>
    <div className="motion-list" ref={list} data-level="rows" data-level-least={all ? sorted.length : 3} data-level-rest={LEVEL_REST}>{/* [fork] level */}
      {sorted.map((sensor) => {
        const isActive = sensor.state === 'on';
        const name = nameOf(sensor);
        const roomName = getRoomName(sensor.entity_id, rooms);
        void tick;

        return (
          <div key={sensor.entity_id} className="motion-list__row">
            <span className={`motion-list__icon${isActive ? ' motion-list__icon--active' : ''}`}>
              <MotionIcon entity={sensor} />
            </span>
            <div className="motion-list__name-col">
              <span className="motion-list__name">{name}</span>
              {roomName && <span className="motion-list__room">{roomName}</span>}
            </div>
            <div className="motion-list__right">
              <StateSpan on={isActive} className={`motion-list__pill${isActive ? ' motion-list__pill--active' : ' motion-list__pill--clear'}`}>{/* [fork] */}
                {isActive && <span className="motion-list__dot" aria-hidden="true" />}
                {isActive ? t('security.sensor.motion') : t('security.sensor.clear')}
              </StateSpan>
              <span className="motion-list__time">{relativeTime(t, sensor.last_changed)}</span>
            </div>
          </div>
        );
      })}
    </div>
    <LevelRest count={sorted.length} onAll={() => setAll(true)} />{/* [fork] */}
    <RowsMotion of={list} order={sorted.map((s) => s.entity_id).join()} />{/* [fork] */}
    </>
  );
}
