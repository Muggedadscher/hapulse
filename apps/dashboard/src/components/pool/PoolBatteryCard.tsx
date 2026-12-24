/**
 * [fork] PoolBatteryCard — sun and the home battery's surplus.
 *
 * A ring shows the battery's charge. Home Assistant lets the pump run from the battery while it is full: from "on
 * from" on until it drops below "off below" (input_boolean.poolpumpe_akku_uberschuss_aktiv holds that state between the
 * two). The two limits are steppers here; "off below" always stays at least 5 % under "on from". A row below sets the
 * sun threshold (the pump may also run on sun while the daily filter time is not met yet).
 *
 * Until a grid meter makes the battery feed the house (input_boolean.poolpumpe_nulleinspeisung_aktiv), HA does not
 * start the pump on a full battery — it would draw from the grid — and the card says so. It also warns when "on from"
 * lies above the battery's own charge limit, which the charge then never reaches.
 */

import { Sun } from 'lucide-react';
import { formatNumber } from '@hapulse/core';
import { useEntity } from '../../ha/hooks';
import { useLocale, useT } from '../../i18n/useT';
import { setPoolNumber, setSolarThreshold } from '../../ha/pool';
import { POOL_ENTITIES } from './poolConfig';
import { PoolCard, PoolLine } from './PoolCard';
import { PoolGauge } from './PoolGauge';
import { PoolStepper } from './PoolStepper';
import { surplusSteps } from './poolPlan';

const num = (v: unknown, fallback: number) => (typeof v === 'number' && Number.isFinite(v) ? v : fallback);

export function PoolBatteryCard() {
  const t = useT();
  const locale = useLocale();
  const soc = useEntity(POOL_ENTITIES.batterySoc);
  const limit = useEntity(POOL_ENTITIES.batteryChargeLimit);
  const onE = useEntity(POOL_ENTITIES.surplusOn);
  const offE = useEntity(POOL_ENTITIES.surplusOff);
  const active = useEntity(POOL_ENTITIES.surplusActive);
  const zeroFeedIn = useEntity(POOL_ENTITIES.zeroFeedIn);
  const power = useEntity(POOL_ENTITIES.solarPower);
  const threshold = useEntity(POOL_ENTITIES.solarThreshold);

  const socPct = soc ? parseFloat(soc.state) : NaN;
  const sunNow = power ? parseFloat(power.state) : NaN;
  const limits = {
    on: onE ? parseFloat(onE.state) : NaN,
    off: offE ? parseFloat(offE.state) : NaN,
    onStep: num(onE?.attributes['step'], 5),
    offStep: num(offE?.attributes['step'], 5),
    onMin: num(onE?.attributes['min'], 0),
    onMax: num(onE?.attributes['max'], 100),
    offMin: num(offE?.attributes['min'], 0),
    offMax: num(offE?.attributes['max'], 100),
  };
  const pct = (v: number) => (Number.isNaN(v) ? '—' : `${formatNumber(v, locale, { maxDecimals: 0 })} %`);

  // "the pump may run from the battery" needs both: the surplus state and the zero feed-in (no meter → grid)
  // (a setup without the zero-feed-in helper does not gate the surplus: no hint, the chip says it as HA runs it)
  const meterOk = !zeroFeedIn || zeroFeedIn.state === 'on';
  const surplus = active?.state === 'on';
  const freeRun = surplus && meterOk;
  const limitPct = limit ? parseFloat(limit.state) : NaN;
  const overLimit = !Number.isNaN(limitPct) && !Number.isNaN(limits.on) && limits.on > limitPct;

  const tMin = num(threshold?.attributes['min'], 0);
  const tMax = num(threshold?.attributes['max'], 1000);
  const tStep = num(threshold?.attributes['step'], 50);
  const unit = (threshold?.attributes['unit_of_measurement'] as string | undefined) ?? 'W';
  const watts = (v: number) => (Number.isNaN(v) ? '—' : `${formatNumber(v, locale, { maxDecimals: 0 })} ${unit}`);

  return (
    <PoolCard
      className="pool-battery"
      icon={Sun}
      title={t('pool.battery.title')}
      notes={[!meterOk && t('pool.battery.noMeter'), overLimit && t('pool.battery.overLimit', { limit: pct(limitPct) })]}
    >
      <div className="pool-split">
        <PoolGauge size={96} tone="green" value={Number.isNaN(socPct) ? 0 : socPct / 100} primary={pct(socPct)} />
        <div className="pool-split__side">
          <span className={`pool-chip${freeRun ? ' pool-chip--positive' : ''}`}>
            {freeRun ? t('pool.battery.surplus') : surplus ? t('pool.battery.full') : t('pool.battery.noSurplus')}
          </span>
          <span className="pool-split__line">{t('pool.battery.soc')}</span>
        </div>
      </div>
      <PoolLine title={t('pool.battery.on')}>
        <PoolStepper
          label={t('pool.battery.on')}
          stepText={pct(limits.onStep)}
          value={limits.on}
          text={pct}
          next={(on, dir) => {
            const can = surplusSteps({ ...limits, on });
            return (dir > 0 ? can.onUp : can.onDown) ? on + dir * limits.onStep : null;
          }}
          send={(v) => setPoolNumber(POOL_ENTITIES.surplusOn, v)}
        />
      </PoolLine>
      <PoolLine title={t('pool.battery.off')}>
        <PoolStepper
          label={t('pool.battery.off')}
          stepText={pct(limits.offStep)}
          value={limits.off}
          text={pct}
          next={(off, dir) => {
            const can = surplusSteps({ ...limits, off });
            return (dir > 0 ? can.offUp : can.offDown) ? off + dir * limits.offStep : null;
          }}
          send={(v) => setPoolNumber(POOL_ENTITIES.surplusOff, v)}
        />
      </PoolLine>
      {threshold && (
        <PoolLine title={t('pool.battery.sun')} detail={Number.isNaN(sunNow) ? undefined : t('pool.battery.sunNow', { power: watts(sunNow) })}>
          <PoolStepper
            label={t('pool.battery.sun')}
            stepText={watts(tStep)}
            value={parseFloat(threshold.state)}
            text={watts}
            next={(from, dir) => {
              const to = Math.min(tMax, Math.max(tMin, from + dir * tStep));
              return to === from ? null : to;
            }}
            send={(v) => setSolarThreshold(POOL_ENTITIES.solarThreshold, v)}
          />
        </PoolLine>
      )}
    </PoolCard>
  );
}
