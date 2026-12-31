/**
 * LocksList — Lock entities with lock/unlock buttons.
 * locked = positive color, unlocked = warning color.
 */

import React from 'react';
import { Lock, LockOpen } from 'lucide-react';
import type { HassEntity, Room } from '@hapulse/core';
import { getRoomName } from './roomUtils';
import { useT, useStateLabel } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName'; // [fork]
import { useLockAction } from './LockConfirm'; // [fork]
import { lockBusy, lockUnreachable } from './lockLogic';
import { SwipeRow } from '../glas/SwipeRow'; // [fork] Glas: swipe to lock (docs/glas/PLAN-ETAPPE-3.md K59)
import { StateSpan } from '../glas/StateSpan'; // [fork]
import './LocksList.css';

interface LockRowProps {
  entity: HassEntity;
  roomName?: string | undefined;
}

function LockRow({ entity, roomName }: LockRowProps) {
  const t = useT();
  const nameOf = useEntityName(); // [fork]
  const sl = useStateLabel();
  const isLocked = entity.state === 'locked';
  const name = nameOf(entity);
  // [fork] unlock asks first; no action while the lock moves, is jammed or unreachable
  const { request, dialog } = useLockAction();
  const busy = lockBusy(entity.state);
  // [fork] without a connection: amber with the closed lock, nobody knows whether it is open
  const unreachable = lockUnreachable(entity.state);
  const look = isLocked ? 'locked' : unreachable ? 'unreachable' : 'unlocked';

  return (
    <SwipeRow label={t('security.locks.lock')} tone="ok" width={112} disabled={isLocked || busy} onAction={() => request('lock', [entity])}>{/* [fork] Glas only */}
    <div className="locks-row">
      <StateSpan on={isLocked || unreachable} icon className={`locks-row__icon locks-row__icon--${look}`}>{/* [fork] */}
        {isLocked || unreachable ? <Lock size={18} strokeWidth={1.75} /> : <LockOpen size={18} strokeWidth={1.75} />}
      </StateSpan>
      <div className="locks-row__name-col">
        <span className="locks-row__name">{name}</span>
        {roomName && <span className="locks-row__room">{roomName}</span>}
      </div>
      <StateSpan on={entity.state} className={`locks-row__state locks-row__state--${look}`}>
        {unreachable ? t('energy.battery.unavailable') : sl('lock', entity.state)}
      </StateSpan>
      <div className="locks-row__actions">
        <button
          className="locks-row__btn locks-row__btn--lock"
          onClick={() => request('lock', [entity])}
          disabled={isLocked || busy}
          aria-label={t('security.locks.lock')}
          type="button"
        >
          <Lock size={15} strokeWidth={1.75} />
          {t('security.locks.lock')}
        </button>
        <button
          className="locks-row__btn locks-row__btn--unlock"
          onClick={() => request('unlock', [entity])}
          disabled={!isLocked || busy}
          aria-label={t('security.locks.unlock')}
          type="button"
        >
          <LockOpen size={15} strokeWidth={1.75} />
          {t('security.locks.unlock')}
        </button>
      </div>
      {dialog}
    </div>
    </SwipeRow> // [fork]
  );
}

interface LocksListProps {
  locks: HassEntity[];
  rooms: Room[];
}

export function LocksList({ locks, rooms }: LocksListProps) {
  return (
    <div className="locks-list" data-level="spread">
      {locks.map((lock) => (
        <LockRow
          key={lock.entity_id}
          entity={lock}
          roomName={getRoomName(lock.entity_id, rooms)}
        />
      ))}
    </div>
  );
}
