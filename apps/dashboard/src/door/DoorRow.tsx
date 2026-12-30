/**
 * [fork] The front door on "Sicherheit" (draft 3, approved 2026-12-23): one row under the overview with its state,
 * "Öffnen" and the way to its page. Looks like a row of "Schlösser" (LocksList), where it is not listed again.
 */

import { useNavigate } from 'react-router';
import { ChevronRight, DoorOpen, Lock, LockOpen } from 'lucide-react';
import type { DoorController, HassEntity } from '@hapulse/core';
import { StateSpan } from '../components/glas/StateSpan';
import { Card } from '../components/ui/Card';
import { useT } from '../i18n/useT';
import { openDoorPage } from './doorNav';
import { doorStateKey } from './doorText';
import { useDoorOpen } from './useDoorOpen';
import '../components/security/LocksList.css';

export function DoorRow({ controller, lock }: { controller: DoorController; lock: HassEntity }) {
  const t = useT();
  const navigate = useNavigate();
  const { state, canOpen, mine, open, dialog } = useDoorOpen(controller, lock);
  const look = state === 'locked' ? 'locked' : state === 'buzzing' ? 'unlocked' : 'unreachable';
  const text = t(doorStateKey(state));
  return (
    <Card className="g-door-one">
      <div className="locks-list">
        <div className="locks-row">
          <button type="button" className="g-door-one__go" aria-label={`${controller.name}, ${text}`} onClick={() => openDoorPage(navigate)} />
          <StateSpan on={state} icon className={`locks-row__icon locks-row__icon--${look}`} aria-hidden="true">
            {state === 'buzzing' ? <LockOpen size={18} strokeWidth={1.75} /> : state === 'open' ? <DoorOpen size={18} strokeWidth={1.75} /> : <Lock size={18} strokeWidth={1.75} />}
          </StateSpan>
          <div className="locks-row__name-col" aria-hidden="true">
            <span className="locks-row__name">{controller.name}</span>
          </div>
          <StateSpan on={state} className={`locks-row__state locks-row__state--${look}`} aria-hidden="true">{text}</StateSpan>
          <div className="locks-row__actions">
            <button
              type="button"
              className="locks-row__btn locks-row__btn--unlock"
              disabled={!canOpen || mine}
              onClick={open}
            >
              <LockOpen size={15} strokeWidth={1.75} aria-hidden="true" />
              {t('doorbell.openDoor')}
            </button>
          </div>
          <ChevronRight className="g-door-one__chev" size={18} strokeWidth={2} aria-hidden="true" />
        </div>
      </div>
      {dialog}
    </Card>
  );
}
