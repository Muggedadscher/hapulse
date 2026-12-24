/**
 * [fork] Settings of THIS device that are not about one feature (persisted in localStorage, never synced or exported).
 *
 * "Wand-Display": the device hangs on a wall and is always open. HAPulse then keeps the screen on while it is shown
 * (Screen Wake Lock, `app/WallDisplay.tsx`) and the doorbell's picture goes live at once (doorbell/). A phone leaves it
 * off: Sentinel serves at most 6 live pictures at a time, so phones start the live picture on a tap.
 *
 * `deviceTiles`: the devices page shows tiles instead of lists.
 */

import { create } from 'zustand';
import { persist } from 'zustand/middleware';

export interface DeviceState {
  wallDisplay: boolean;
  setWallDisplay: (on: boolean) => void;
  deviceTiles: boolean;
  setDeviceTiles: (on: boolean) => void;
}

export const useDeviceStore = create<DeviceState>()(
  persist(
    (set) => ({
      wallDisplay: false,
      setWallDisplay: (wallDisplay) => set({ wallDisplay }),
      deviceTiles: false,
      setDeviceTiles: (deviceTiles) => set({ deviceTiles }),
    }),
    {
      name: 'hapulse:device',
      partialize: (s) => ({ wallDisplay: s.wallDisplay, deviceTiles: s.deviceTiles }),
      merge: (persisted, current) => {
        const p = (persisted ?? {}) as Partial<DeviceState>;
        return { ...current, wallDisplay: p.wallDisplay === true, deviceTiles: p.deviceTiles === true };
      },
    },
  ),
);
