/**
 * [fork] The energy page's card "Now" after draft v5 (plan glas/energie-neu/umsetzung/PLAN.md): one sentence on what
 * happens right now and the flow below it — on the left where the power comes from (solar, battery, grid), on the
 * right where it goes (home, battery, grid); a band's width is its power. The scale stays fixed for the session until
 * a new highest total (a cloud does not make the bands jump), with a minimum width so small flows stay visible. Every
 * node says its name, its power and what it does. The power comes from the `stat_rate` sensors of Home Assistant's
 * energy settings (core `energyPowerIds`, `energyPowerNow`), read only here (a narrow store selector). Klassisch draws
 * the bands; Glas the house model of EnergyNowHouse.tsx (same links, plus the batteries' charge for its slot). The look
 * in EnergyNow.css and styles/glas/energy.css.
 */

import React, { useEffect, useMemo, useState } from 'react';
import { Battery, Gauge, House, Sun, UtilityPole } from 'lucide-react';
import { useShallow } from 'zustand/react/shallow';
import {
  combinedSoc,
  energyBatteryIds,
  energyNowSentence,
  energyPowerIds,
  energyPowerNow,
  formatNumber,
  POWER_FLOW_MIN,
} from '@hapulse/core';
import type { EnergyAllocation, EnergyPreferences, HassEntityMap } from '@hapulse/core';
import { Card } from '../../ui/Card';
import { useEntityStore } from '../../../stores/entityStore';
import { useLocale, useT, type TKey } from '../../../i18n/useT';
import { CardHead } from './EnergyOrigin';
import { EnergyNowHouse } from './EnergyNowHouse';
import './EnergyNow.css';

type Source = 'solar' | 'battery' | 'grid';
type Sink = 'home' | 'battery' | 'grid';

interface Link {
  from: Source;
  to: Sink;
  /** W */
  w: number;
}

/** The flows of `allocateEnergy` as links, the small ones left out. */
export function nowLinks(f: EnergyAllocation): Link[] {
  const all: Link[] = [
    { from: 'solar', to: 'home', w: f.solarHome },
    { from: 'solar', to: 'battery', w: f.solarBattery },
    { from: 'solar', to: 'grid', w: f.solarGrid },
    { from: 'battery', to: 'home', w: f.batteryHome },
    { from: 'battery', to: 'grid', w: f.batteryGrid },
    { from: 'grid', to: 'home', w: f.gridHome },
    { from: 'grid', to: 'battery', w: f.gridBattery },
  ];
  return all.filter((l) => l.w >= POWER_FLOW_MIN);
}

const LEFT: Source[] = ['solar', 'battery', 'grid'];
const RIGHT: Sink[] = ['home', 'battery', 'grid'];

/** The clock in the title: re-renders at each new minute. */
function useMinute(): Date {
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    let timer = 0;
    const arm = () => {
      timer = window.setTimeout(() => {
        setNow(new Date());
        arm();
      }, 60_000 - (Date.now() % 60_000) + 50);
    };
    arm();
    return () => window.clearTimeout(timer);
  }, []);
  return now;
}

const ICON: Record<Source | Sink, React.ComponentType<{ size?: number; strokeWidth?: number }>> = {
  solar: Sun,
  battery: Battery,
  grid: UtilityPole,
  home: House,
};

const NAME_KEY: Record<Source | Sink, TKey> = {
  solar: 'energy.now.solar',
  battery: 'energy.now.battery',
  grid: 'energy.now.grid',
  home: 'energy.now.home',
};

const DOES_KEY: Record<string, TKey> = {
  'l:solar': 'energy.now.produces',
  'l:battery': 'energy.now.discharges',
  'l:grid': 'energy.now.imports',
  'r:home': 'energy.now.uses',
  'r:battery': 'energy.now.charges',
  'r:grid': 'energy.now.exports',
};

function useNode() {
  const t = useT();
  const locale = useLocale();
  const kw = (w: number) => `${formatNumber(w / 1000, locale, { minDecimals: 1, maxDecimals: 1 })} kW`;
  return (side: 'l' | 'r', key: Source | Sink, w: number, style?: React.CSSProperties) => {
    const Icon = ICON[key];
    return (
      <div key={`${side}${key}`} className={`en-now__node en-now__node--${side}`} style={style}>
        <span className={`en-now__name en-now__name--${key}`}>
          <Icon size={15} strokeWidth={2} />
          {t(NAME_KEY[key])}
        </span>
        <span className="en-now__kw">{kw(w)}</span>
        <span className="en-now__does">{t(DOES_KEY[`${side}:${key}`]!)}</span>
      </div>
    );
  };
}

/** The nodes as two columns of text (a box too narrow for the bands or the house). */
function Compact({ links }: { links: Link[] }) {
  const node = useNode();
  const sum = (key: Source | Sink, pick: (l: Link) => Source | Sink) =>
    links.filter((l) => pick(l) === key).reduce((a, l) => a + l.w, 0);
  return (
    <div className="en-now__compact">
      <div className="en-now__col">
        {LEFT.filter((k) => sum(k, (l) => l.from) > 0).map((k) => node('l', k, sum(k, (l) => l.from)))}
      </div>
      <div className="en-now__col">
        {RIGHT.filter((k) => sum(k, (l) => l.to) > 0).map((k) => node('r', k, sum(k, (l) => l.to)))}
      </div>
    </div>
  );
}

/** The card "Now"; renders nothing without power sensors in Home Assistant's energy settings. */
export function EnergyNowCard({ prefs }: { prefs: EnergyPreferences | null }) {
  const t = useT();
  const locale = useLocale();
  const ids = useMemo(() => energyPowerIds(prefs), [prefs]);
  // Glas: the batteries' charge for the house's battery slot
  const bat = useMemo(() => energyBatteryIds(prefs), [prefs]);
  const socIds = useMemo(() => bat?.soc ?? [], [bat]);
  const all = useMemo(() => (ids ? [...ids.solar, ...ids.grid, ...ids.battery, ...socIds] : []), [ids, socIds]);
  const states = useEntityStore(useShallow((s) => all.map((id) => s.entities[id])));
  const now = useMinute();
  if (!ids) return null;
  const map: HassEntityMap = {};
  all.forEach((id, i) => {
    const e = states[i];
    if (e) map[id] = e;
  });
  const power = energyPowerNow(ids, map);
  const time = new Intl.DateTimeFormat(locale, { hour: 'numeric', minute: '2-digit' }).format(now);
  const links = power ? nowLinks(power.flows) : [];
  const sentence = power ? energyNowSentence(power.flows) : null;
  const socStates = states.slice(all.length - socIds.length);
  const soc = bat ? combinedSoc(socStates.map((e) => (e ? parseFloat(e.state) : null)), bat.capacities) : null;
  return (
    <Card className="energy-now en-card en-card--now">
      <CardHead icon={<Gauge size={16} strokeWidth={1.75} />} title={t('energy.now.title')} scope={time} />
      {!power ? (
        <p className="energy-empty">{t('energy.now.unavailable')}</p>
      ) : (
        <>
          <p className="en-now__say">{t(`energy.now.say.${sentence}` as TKey)}</p>
          {/* the house also when nothing flows (idle nodes dimmed); it names its nodes itself */}
          <div className="en-now__wrap">
            <EnergyNowHouse
              links={links}
              hasSolar={power.hasSolar}
              hasBattery={power.hasBattery}
              soc={soc}
              fallback={<Compact links={links} />}
            />
          </div>
        </>
      )}
    </Card>
  );
}
