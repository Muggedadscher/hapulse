/**
 * Energy dashboard cards — devices, water, gas (sources and solar: components/energy/fork [fork]).
 * All driven by the computed EnergyDashboard. The "not configured" prompt: EnergyNotConfigured.tsx [fork].
 */

import React from 'react';
import {
  Plug,
  Flame,
  Droplets,
} from 'lucide-react';
import { Card } from '../ui/Card';
import { useT, useLocale } from '../../i18n/useT'; // [fork] useLocale
import { formatNumber } from '@hapulse/core'; // [fork]
import { Segment } from '../glas/Segment'; // [fork]
import { seen } from '../glas/seen'; // [fork]
import { waits } from '../glas/waits'; // [fork]
import type { TKey } from '../../i18n/useT';
import type { EnergyDashboard, EnergyPeriod } from '@hapulse/core';
import './EnergyCards.css';

// ---------------------------------------------------------------------------
// Formatting helpers
// ---------------------------------------------------------------------------

const CURRENCY_SYMBOL: Record<string, string> = {
  EUR: '€', USD: '$', GBP: '£', JPY: '¥', CHF: 'CHF', SEK: 'kr', NOK: 'kr',
  DKK: 'kr', PLN: 'zł', AUD: 'A$', CAD: 'C$',
};

export function fmtEnergy(n: number, locale?: string): string { // [fork] locale (decimal comma, grouping)
  const abs = Math.abs(n);
  const digits = abs >= 100 ? 0 : abs >= 10 ? 1 : 2;
  return formatNumber(n, locale, { minDecimals: digits, maxDecimals: digits }); // [fork] was n.toFixed(digits)
}

export function fmtCost(n: number, currency: string | null, locale?: string): string { // [fork] locale
  // [fork] Currency the way the language writes it ("12,34 €" in German, "€12.34" in English).
  if (currency) {
    try {
      return new Intl.NumberFormat(locale ?? 'en', { style: 'currency', currency }).format(n);
    } catch { /* unknown currency code → symbol below */ }
  }
  const sym = currency ? (CURRENCY_SYMBOL[currency] ?? `${currency} `) : '';
  return `${sym}${formatNumber(n, locale, { minDecimals: 2, maxDecimals: 2 })}`; // [fork] was n.toFixed(2)
}

// ---------------------------------------------------------------------------
// Period selector (in the Glas tafel)
// ---------------------------------------------------------------------------

const PERIODS: { id: EnergyPeriod; labelKey: TKey }[] = [
  { id: 'today', labelKey: 'energy.period.today' },
  { id: 'week', labelKey: 'energy.period.week' },
  { id: 'month', labelKey: 'energy.period.month' },
  { id: 'year', labelKey: 'energy.period.year' },
];

// [fork] exported: also the period segment of the Glas tafel (components/glas/tafel/EnergyTafel.tsx)
export function PeriodSelector({
  period,
  onChange,
}: {
  period: EnergyPeriod;
  onChange: (p: EnergyPeriod) => void;
}) {
  const t = useT();
  // [fork] Glas: the segment with the lens (plan docs/glas/PLAN-ETAPPE-5.md K92), a radiogroup like the overview's
  // energy card; a view, so the arrows choose (the page keeps the cards while the period loads, Energy.tsx)
  return (
    <Segment
      className="g-seg--energy"
      label={t('energy.period.ariaLabel')}
      value={period}
      onChange={onChange}
      options={PERIODS.map((p) => ({ value: p.id, label: t(p.labelKey) }))}
    />
  );
}

// ---------------------------------------------------------------------------
// Devices card
// ---------------------------------------------------------------------------

export function EnergyDevicesCard({ dashboard, blank }: { dashboard: EnergyDashboard; blank?: boolean }) {
  const t = useT();
  const locale = useLocale(); // [fork] number formatting
  const max = Math.max(0.001, ...dashboard.devices.map((d) => d.consumed));

  return (
    <Card className="energy-devices">
      <div className="energy-card__header">
        <div className="energy-card__title-row">
          <span className="energy-card__icon-chip" aria-hidden="true">
            <Plug size={16} strokeWidth={1.75} />
          </span>
          <span className="energy-card__title">{t('energy.devices.title')}</span>
        </div>
        <span className="energy-card__sub data-font" {...waits(blank)}>{fmtEnergy(dashboard.devicesTotal, locale)} kWh</span>
      </div>

      {dashboard.devices.length === 0 ? (
        <p className="energy-empty">{t('energy.devices.empty')}</p>
      ) : (
        <ul key={String(blank)} className="energy-devices__list" data-level="spread" ref={seen /* [fork] the bars fill once the card is in view */}>
          {dashboard.devices.map((d) => (
            <li key={d.id} className="energy-device">
              <span className="energy-device__name">{d.name}</span>
              <span className={blank ? 'energy-device__bar-wrap g-grey' : 'energy-device__bar-wrap'} aria-hidden="true">
                {!blank && <span // [fork] blank
                  className="energy-device__bar"
                  style={{ width: `${(d.consumed / max) * 100}%` }}
                />}
              </span>
              <span className="energy-device__value data-font" {...waits(blank)}>{fmtEnergy(d.consumed, locale)} kWh</span>
            </li>
          ))}
        </ul>
      )}
    </Card>
  );
}

// ---------------------------------------------------------------------------
// Water card
// ---------------------------------------------------------------------------

export function EnergyWaterCard({ dashboard, blank }: { dashboard: EnergyDashboard; blank?: boolean }) {
  const t = useT();
  const locale = useLocale(); // [fork] number formatting
  return (
    <Card className="energy-water">
      <div className="energy-card__header">
        <div className="energy-card__title-row">
          <span className="energy-card__icon-chip energy-card__icon-chip--info" aria-hidden="true">
            <Droplets size={16} strokeWidth={1.75} />
          </span>
          <span className="energy-card__title">{t('energy.water.title')}</span>
        </div>
        <span className="energy-card__sub data-font" {...waits(blank)}>
          {fmtEnergy(dashboard.waterConsumed, locale)} {dashboard.waterUnit}
        </span>
      </div>

      {dashboard.water.length > 1 && (
        <ul className="energy-kv-list">
          {dashboard.water.map((w) => (
            <li key={w.id} className="energy-kv">
              <span className="energy-kv__label">{w.id.split('.')[1]?.replace(/_/g, ' ') ?? w.id}</span>
              <span className="energy-kv__value data-font" {...waits(blank)}>{fmtEnergy(w.consumed, locale)} {dashboard.waterUnit}</span>
            </li>
          ))}
        </ul>
      )}
    </Card>
  );
}

// ---------------------------------------------------------------------------
// Gas card
// ---------------------------------------------------------------------------

export function EnergyGasCard({ dashboard, blank }: { dashboard: EnergyDashboard; blank?: boolean }) {
  const t = useT();
  const locale = useLocale(); // [fork] number formatting
  return (
    <Card className="energy-gas">
      <div className="energy-card__header">
        <div className="energy-card__title-row">
          <span className="energy-card__icon-chip energy-card__icon-chip--danger" aria-hidden="true">
            <Flame size={16} strokeWidth={1.75} />
          </span>
          <span className="energy-card__title">{t('energy.gas.title')}</span>
        </div>
        <span className="energy-card__sub data-font" {...waits(blank)}>
          {fmtEnergy(dashboard.gasConsumed, locale)} {dashboard.gasUnit}
        </span>
      </div>
    </Card>
  );
}
