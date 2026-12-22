/**
 * [fork] Settings → Dieses Gerät: "Wand-Display" (stores/deviceStore.ts). Stored on this device only: a wall tablet
 * keeps its screen on and shows the doorbell's picture live at once; a phone leaves it off.
 */

import { MonitorSmartphone } from 'lucide-react';
import { useDeviceStore } from '../../stores/deviceStore';
import { useT } from '../../i18n/useT';
import { Chip, SettingsRow, SettingsSwitch } from '../../doorbell/DoorbellSettings';
import { SettingsGroup } from './parts';

export function DeviceSettings() {
  const t = useT();
  const wall = useDeviceStore((s) => s.wallDisplay);
  const setWall = useDeviceStore((s) => s.setWallDisplay);
  return (
    <SettingsGroup foot={t('device.settings.wallDisplayHint')}>
      <SettingsRow lead={<Chip tone="info"><MonitorSmartphone size={14} strokeWidth={1.75} /></Chip>} label={t('device.settings.wallDisplay')}>
        <SettingsSwitch checked={wall} onChange={setWall} label={t('device.settings.wallDisplay')} />
      </SettingsRow>
    </SettingsGroup>
  );
}
