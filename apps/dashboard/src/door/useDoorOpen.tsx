/**
 * [fork] "Öffnen" of the front door, the same on "Sicherheit" and on the door's page: it always asks, then the door
 * opens through LockConfirm (which takes the controller's own action, doorActions.ts `openDoorLock`).
 */

import { useEffect, useRef, useState } from 'react';
import type { ReactNode } from 'react';
import { doorLockState } from '@hapulse/core';
import type { DoorController, DoorLockState, HassEntity } from '@hapulse/core';
import { useLockAction } from '../components/security/LockConfirm';
import { useT } from '../i18n/useT';

/** "Geöffnet" goes at the latest after this, should the lock never report the buzzer. */
const OPENED_MAX_MS = 15_000;

export interface DoorOpen {
  state: DoorLockState;
  /** opened from this device and the buzzer has not stopped yet */
  mine: boolean;
  open: () => void;
  dialog: ReactNode;
}

export function useDoorOpen(controller: DoorController, lock: HassEntity | undefined): DoorOpen {
  const t = useT();
  const { request, dialog } = useLockAction();
  const state = doorLockState(lock);
  const [mine, setMine] = useState(false);

  const last = useRef(state);
  useEffect(() => {
    if (last.current === 'buzzing' && state !== 'buzzing') setMine(false);
    last.current = state;
  }, [state]);
  useEffect(() => {
    if (!mine) return undefined;
    const id = setTimeout(() => setMine(false), OPENED_MAX_MS);
    return () => clearTimeout(id);
  }, [mine]);

  const open = () => {
    if (!lock || state === 'offline' || state === 'buzzing' || mine) return;
    request('open', [lock], {
      title: t('doorbell.openDoor'),
      question: t('door.openQuestion', { name: controller.name }),
      confirm: t('doorbell.openDoor'),
      onDone: () => setMine(true),
    });
  };
  return { state, mine, open, dialog };
}
