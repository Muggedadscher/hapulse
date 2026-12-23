import React from 'react';
import { Lock, LockOpen } from 'lucide-react';
import { useLockAction } from './LockConfirm'; // [fork]
import { lockBusy, lockSummary } from './lockLogic';
import { useT } from '../../i18n/useT';
import { Card } from '../ui/Card';
import { LocksList } from './LocksList';
import type { HassEntity, Room } from '@hapulse/core';
import './LocksSectionCard.css';

interface LocksSectionCardProps {
  locks: HassEntity[];
  rooms: Room[];
}

export function LocksSectionCard({ locks, rooms }: LocksSectionCardProps) {
  const t = useT();
  const lockedCount = locks.filter((l) => l.state === 'locked').length;
  const allLocked = lockedCount === locks.length;
  const anyOpen = lockSummary(locks).open > 0; // [fork]

  // [fork] only locks that can act right now are sent. No "unlock all" (Jannick, 2026-12-22): a door opener looks like
  // any other lock in Home Assistant and would open the door; unlock one by one in the rows, each asks.
  const { request, dialog } = useLockAction();
  const lockAll = () => request('lock', locks.filter((l) => l.state !== 'locked' && !lockBusy(l.state)));

  return (
    <Card className="locks-section-card">
      {/* Header */}
      <div className="locks-section-card__header">
        <div className="locks-section-card__title-row">
          <span className={`locks-section-card__icon-chip${allLocked ? ' locks-section-card__icon-chip--locked' : ' locks-section-card__icon-chip--unlocked'}`}>
            {!anyOpen // [fork] a lock without a connection is not open
              ? <Lock size={16} strokeWidth={1.75} />
              : <LockOpen size={16} strokeWidth={1.75} />}
          </span>
          <span className="locks-section-card__title">{t('security.locks.title')}</span>
          <span className="locks-section-card__count">
            {t('security.locks.count', { locked: lockedCount, total: locks.length })}
          </span>
        </div>
      </div>

      {/* Controls */}
      <div className="locks-section-card__controls">
        <button
          type="button"
          className="locks-section-card__ctrl-btn locks-section-card__ctrl-btn--lock"
          onClick={lockAll}
          disabled={allLocked}
        >
          <Lock size={15} strokeWidth={1.75} />
          {t('security.locks.lockAll')}
        </button>
      </div>

      <div className="locks-section-card__divider" aria-hidden="true" />

      {/* Individual lock rows */}
      <LocksList locks={locks} rooms={rooms} />
      {dialog}
    </Card>
  );
}
