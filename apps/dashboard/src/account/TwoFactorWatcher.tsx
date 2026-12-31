/**
 * [fork] Reminds of the two-factor sign-in (Jannick, 2026-12-27: skippable, at most once a day) and holds its windows,
 * mounted once in the app frame. It asks on the overview only, never over another window, so it is not in the way of a
 * ringing doorbell or a camera opened from a link; never on a wall display, where nobody signs in. `blocked` = the frame
 * is showing "Was ist neu" first.
 */

import { useEffect } from 'react';
import { useLocation } from 'react-router';
import { twoFactorAskDue } from '@hapulse/core';
import { openModals } from '../components/glas/sheet/sheetHost';
import { useConnectionStore } from '../stores/connectionStore';
import { useDeviceStore } from '../stores/deviceStore';
import { useUIStore } from '../stores/uiStore';
import { refreshTwoFactor } from './twoFactorApi';
import { useTwoFactorStore } from './twoFactorStore';
import { TwoFactorGuide } from './TwoFactorGuide';
import { TwoFactorOff } from './TwoFactorOff';

/** The overview is there before the question comes. */
const SETTLE_MS = 1200;

export function TwoFactorWatcher({ blocked }: { blocked: boolean }) {
  const user = useConnectionStore((s) => s.currentUser);
  const wall = useDeviceStore((s) => s.wallDisplay);
  const editMode = useUIStore((s) => s.editMode);
  const home = useLocation().pathname === '/';
  const userId = user?.id;
  const active = !!userId && user.twoFactor === 'off' && home && !wall && !editMode && !blocked;

  useEffect(() => {
    if (!active) return undefined;
    let timer: ReturnType<typeof setTimeout> | undefined;
    let over = false;
    const due = () =>
      !over &&
      document.visibilityState === 'visible' &&
      openModals() === 0 &&
      twoFactorAskDue(useConnectionStore.getState().currentUser?.twoFactor, useTwoFactorStore.getState().askedOn[userId], new Date());
    const check = async () => {
      if (!due()) return;
      // set up on another device meanwhile? Without an answer there is nothing to set up either.
      if ((await refreshTwoFactor().catch(() => null)) === 'off' && due()) useTwoFactorStore.getState().remind(userId);
    };
    const later = () => {
      clearTimeout(timer);
      timer = setTimeout(() => void check(), SETTLE_MS);
    };
    later();
    document.addEventListener('visibilitychange', later);
    return () => {
      over = true;
      clearTimeout(timer);
      document.removeEventListener('visibilitychange', later);
    };
  }, [active, userId]);

  return user ? <><TwoFactorGuide user={user} /><TwoFactorOff /></> : null;
}
