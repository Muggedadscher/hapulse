/**
 * [fork] What the front door needs on every page: the fingers and guests the controller has stored (the page and the
 * overview's hint "Gast abgelaufen"), and what the controller says while a finger is enrolled. Without a controller in
 * the home it does nothing.
 */

import { useEffect } from 'react';
import { doorLockState } from '@hapulse/core';
import { useConnectionStore } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';
import { followDoorEnroll, loadDoorFingers, resetDoorFingers, settleDoorEnroll, useDoorFingers } from './doorFingersStore';
import { useDoorController } from './useDoor';

export function DoorWatcher() {
  const c = useDoorController();
  const id = c?.deviceId;
  const connected = useConnectionStore((s) => s.status === 'connected');
  const offline = useEntityStore((s) => !!c && doorLockState(s.entities[c.lock]) === 'offline');
  const count = useEntityStore((s) => (c?.fingerCount ? s.entities[c.fingerCount]?.state : undefined));
  const state = useEntityStore((s) => (c?.enroll ? s.entities[c.enroll]?.state : undefined));
  const progress = useEntityStore((s) => (c?.enrollProgress ? s.entities[c.enrollProgress]?.state : undefined));
  const running = useDoorFingers((s) => {
    const e = s.enrolling;
    return e && e.state.step !== 'done' && e.state.step !== 'failed' ? e.run : null;
  });

  // another controller, or signed out
  useEffect(() => () => resetDoorFingers(), [id]);

  // again once it is back and when a finger came or went (also from another device)
  useEffect(() => {
    if (id && connected && !offline && !useDoorFingers.getState().enrolling) void loadDoorFingers();
  }, [id, connected, offline, count]);

  useEffect(() => {
    const percent = progress === undefined ? NaN : Number(progress);
    followDoorEnroll(state, Number.isFinite(percent) ? percent : null);
  }, [state, progress]);

  useEffect(() => {
    if (running === null) return undefined;
    let busy = false;
    const timer = setInterval(() => {
      if (busy) return;
      busy = true;
      void settleDoorEnroll().finally(() => {
        busy = false;
      });
    }, 1_000);
    return () => clearInterval(timer);
  }, [running]);

  return null;
}
