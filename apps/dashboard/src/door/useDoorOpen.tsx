/**
 * [fork] "Öffnen" of the front door, the same on "Sicherheit" and on the door's page: it always asks, then the door
 * opens through LockConfirm (which takes the controller's own action, doorActions.ts `openDoorLock`).
 */

import { useEffect, useRef, useState } from 'react';
import type { ReactNode } from 'react';
import { DOOR_BUZZ_CONTACT_S, doorBuzzTime, doorLockState, doorView } from '@hapulse/core';
import type { DoorController, DoorView, HassEntity } from '@hapulse/core';
import { useLockAction } from '../components/security/LockConfirm';
import { useT } from '../i18n/useT';
import { useDoorContact } from './useDoor';

/** "Geöffnet" goes at the latest after this, should the lock never report the buzzer. */
const OPENED_MAX_MS = 15_000;

export interface DoorOpen {
  /** what row and page show: the lock, and with a door contact whether the door stands open */
  state: DoorView;
  /** only a locked door can be opened (also one that stands open: its lock does not know) */
  canOpen: boolean;
  contact: HassEntity | undefined;
  /** opened from this device and the buzzer has not stopped yet */
  mine: boolean;
  open: () => void;
  dialog: ReactNode;
}

export function useDoorOpen(controller: DoorController, lock: HassEntity | undefined): DoorOpen {
  const t = useT();
  const { request, dialog } = useLockAction();
  const contact = useDoorContact(controller);
  const locked = doorLockState(lock);
  const [mine, setMine] = useState(false);

  const last = useRef(locked);
  useEffect(() => {
    if (last.current === 'buzzing' && locked !== 'buzzing') setMine(false);
    last.current = locked;
  }, [locked]);
  useEffect(() => {
    if (!mine) return undefined;
    const id = setTimeout(() => setMine(false), OPENED_MAX_MS);
    return () => clearTimeout(id);
  }, [mine]);

  const canOpen = locked === 'locked';
  const open = () => {
    if (!lock || !canOpen || mine) return;
    request('open', [lock], {
      title: t('doorbell.openDoor'),
      question: t(doorBuzzTime(contact) === DOOR_BUZZ_CONTACT_S ? 'door.openQuestionContact' : 'door.openQuestion', { name: controller.name }),
      confirm: t('doorbell.openDoor'),
      onDone: () => setMine(true),
    });
  };
  return { state: doorView(lock, contact), canOpen, contact, mine, open, dialog };
}
