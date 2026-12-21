/**
 * [fork] Settings → Dieses Gerät: "Wand-Display" (stores/deviceStore.ts). Stored on this device only: a wall tablet
 * keeps its screen on and shows the doorbell's picture live at once; a phone leaves it off.
 */

import { MonitorSmartphone } from 'lucide-react';
import { Card } from '../ui/Card';
import { SectionLabel } from '../ui/SectionLabel';
import { useDeviceStore } from '../../stores/deviceStore';
import { useT } from '../../i18n/useT';
import { Chip, SettingsRow, SettingsSwitch } from '../../doorbell/DoorbellSettings';

export function DeviceSettings() {
  const t = useT();
  const wall = useDeviceStore((s) => s.wallDisplay);
  const setWall = useDeviceStore((s) => s.setWallDisplay);
  return (
    <section className="settings-page__section" data-device-settings="">
      <SectionLabel>{t('device.settings.section')}</SectionLabel>
      <Card className="settings-card">
        <SettingsRow lead={<Chip tone="info"><MonitorSmartphone size={14} strokeWidth={1.75} /></Chip>} label={t('device.settings.wallDisplay')}>
          <SettingsSwitch checked={wall} onChange={setWall} label={t('device.settings.wallDisplay')} />
        </SettingsRow>
      </Card>
      <p className="doorbell-settings__foot">{t('device.settings.wallDisplayHint')}</p>
    </section>
  );
}
