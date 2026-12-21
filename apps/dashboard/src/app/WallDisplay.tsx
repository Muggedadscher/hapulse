/**
 * [fork] "Wand-Display" (Settings → Dieses Gerät, stores/deviceStore.ts): keeps the screen on while HAPulse is shown.
 * Mounted once in the app frame; renders nothing.
 */

import { useDeviceStore } from '../stores/deviceStore';
import { useWakeLock } from './useWakeLock';

export function WallDisplay() {
  const on = useDeviceStore((s) => s.wallDisplay);
  useWakeLock(on);
  return null;
}
