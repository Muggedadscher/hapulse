/**
 * [fork] A battery's window: its charge, whether it empties unusually fast, the half year by weeks and the way to its
 * device. Beside the page from 1100 px, else a sheet. (The sensor's own history ends after 30 days; it stays reachable
 * through the device.)
 */

import { useState } from 'react';
import { ChevronRight } from 'lucide-react';
import { fastBatteryDrop } from '@hapulse/core';
import type { BatteryWeek, DeviceBattery, DeviceModel } from '@hapulse/core';
import { useLocale, useT } from '../../i18n/useT';
import { DeviceDetailsModal } from '../devices/DeviceDetailsModal';
import { Modal } from '../ui/Modal';
import { BatteryTrendChart } from './BatteryTrendChart';
import { BATTERY_TONE, BatteryRing } from './SystemBatteries';
import { percentText } from './systemText';
import { GreyArea, Loading } from '../glas/Grey';

interface BatteryWindowProps {
  battery: DeviceBattery;
  device: DeviceModel | null;
  symbol: string;
  weeks: BatteryWeek[] | undefined;
  /** false: the statistics are still being read */
  loaded: boolean;
  /** counts up when a row is tapped */
  request: number;
  onClose: () => void;
}

export function BatteryWindow({ battery, device, symbol, weeks, loaded, request, onClose }: BatteryWindowProps) {
  const t = useT();
  const locale = useLocale();
  const [deviceOf, setDeviceOf] = useState<string | null>(null);
  const drop = weeks && fastBatteryDrop(weeks);
  return (
    <Modal
      open
      onClose={onClose}
      title={battery.name}
      subtitle={[battery.room, t('energy.battery.title')].filter(Boolean).join(' · ')}
      lead={<BatteryRing battery={battery} symbol={symbol} size={52} lineWidth={4} iconSize={22} />}
      presentation="inspector"
      requestKey={request}
      contentKey={battery.id}
    >
      <div className="g-bat-window">
        <section className="g-bat-window__card">
          <p className="g-bat-window__value" data-silent={battery.percent === null || undefined}>
            {battery.percent === null ? t('system.batteries.silent') : percentText(battery.percent, locale)}
          </p>
          {drop && <p className="g-bat-window__drop">{t('system.batteries.dropLong', { points: drop.points, weeks: drop.weeks })}</p>}
          {weeks && weeks.length > 0 ? (
            <>
              <BatteryTrendChart weeks={weeks} charge={battery.charge} tone={battery.level ? BATTERY_TONE[battery.level] : 'green'} />
              <p className="g-bat-window__note">{t('system.batteries.chartNote', { percent: percentText(20, locale) })}</p>
            </>
          ) : loaded ? (
            <p className="g-bat-window__empty">{t('system.batteries.chartEmpty')}</p>
          ) : (
            <><Loading /><GreyArea height={190} /></>
          )}
        </section>
        {device && (
          <button type="button" className="g-bat-window__device" onClick={() => setDeviceOf(battery.id)}>
            <span>{t('system.batteries.openDevice')}</span>
            <ChevronRight size={16} strokeWidth={2.25} aria-hidden="true" />
          </button>
        )}
        <DeviceDetailsModal device={device} open={device !== null && deviceOf === battery.id} onClose={() => setDeviceOf(null)} />
      </div>
    </Modal>
  );
}
