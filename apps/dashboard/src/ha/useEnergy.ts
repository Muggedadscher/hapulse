/**
 * useEnergy — loads + computes the Energy dashboard for a given period.
 *
 * Fetches energy preferences, the statistics behind them, and the configured
 * currency, then aggregates everything via core's `computeEnergyDashboard`.
 * Re-runs when the connection (re)establishes or the period changes.
 *
 * Persistent notifications and energy are the two HA data sources that do NOT
 * flow through the entity store — energy lives in long-term statistics, fetched
 * here on demand.
 */

import { useEffect, useMemo, useState } from 'react'; // [fork] useMemo
import {
  computeEnergyDashboard,
  energyStatisticIds,
  energyPeriodRange,
  isEnergyConfigured,
} from '@hapulse/core';
import type { EnergyDashboard, EnergyPeriod, EnergyPreferences } from '@hapulse/core';
import { getEnergyPrefs, getStatistics, getCurrency } from './energy';
import { useEnergyStart } from './energyStart'; // [fork]
import { useConnectionStore } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';
import { keepOverview, lastOverview } from '../lib/lastOverview'; // [fork]

export type EnergyLoadState = 'loading' | 'not-configured' | 'ready' | 'error';

export interface UseEnergyResult {
  state: EnergyLoadState;
  dashboard: EnergyDashboard | null;
  prefs: EnergyPreferences | null;
  currency: string | null;
  /** [fork] The period `dashboard` was computed for (it lags `period` while the next one loads). */
  loadedPeriod: EnergyPeriod;
  /** [fork] `dashboard` has the cards' places only: nothing is loaded yet. */
  blank: boolean;
  /** Force a re-fetch (e.g. after a manual refresh). */
  reload: () => void;
}

/** [fork] A period's figures as last loaded, shown at once the next time the page opens. */
interface Kept {
  period: EnergyPeriod;
  /** start of the period they belong to */
  from: string;
  prefs: EnergyPreferences;
  dashboard: EnergyDashboard;
  currency: string | null;
}

/** [fork] Of one connection at a time. */
const kept = new Map<EnergyPeriod, Kept>();
let keptOwner: string | null = null;

/** [fork] The page's cards before their first figures: what the home has is known, the figures are as long as usual ones
 *  (the cards show them grey), so nothing moves when the real ones come. */
export function blankEnergy(prefs: EnergyPreferences): EnergyDashboard {
  const usual = 8.8;
  const d = computeEnergyDashboard(prefs, {}, useEntityStore.getState().entities);
  return {
    ...d,
    homeConsumption: usual,
    solarProduced: usual,
    batteryIn: usual,
    batteryOut: usual,
    gridConsumed: usual,
    gridReturned: usual,
    gasConsumed: usual,
    waterConsumed: usual,
    devicesTotal: usual,
    cost: d.cost === null ? null : usual,
    devices: d.devices.map((x) => ({ ...x, consumed: usual })),
    water: d.water.map((x) => ({ ...x, consumed: usual })),
  };
}

export function useEnergy(period: EnergyPeriod): UseEnergyResult {
  const status = useConnectionStore((s) => s.status);
  const mode = useConnectionStore((s) => s.mode);
  const owner = String(useConnectionStore((s) => (s.demo ? 'demo' : s.url))); // [fork]
  const known = useEnergyStart((s) => s.prefs); // [fork]

  // [fork] what the last load ended with; the figures themselves are in `kept`
  const [ended, setEnded] = useState<{ state: EnergyLoadState; last: Kept | null }>({ state: 'loading', last: null });
  const [nonce, setNonce] = useState(0);

  useEffect(() => {
    if (status !== 'connected') {
      setEnded((e) => ({ ...e, state: 'loading' }));
      return;
    }

    let cancelled = false;
    setEnded((e) => ({ ...e, state: 'loading' }));

    (async () => {
      try {
        const loadedPrefs = await getEnergyPrefs();
        if (cancelled) return;

        if (!isEnergyConfigured(loadedPrefs)) {
          kept.clear(); // [fork]
          setEnded({ state: 'not-configured', last: null });
          return;
        }

        const ids = energyStatisticIds(loadedPrefs!);
        const { start, end, bucket } = energyPeriodRange(period);

        const [stats, currency] = await Promise.all([
          getStatistics(ids, bucket, start, end),
          getCurrency(),
        ]);
        if (cancelled) return;

        // Entity map (non-reactive read) supplies units + price-entity states.
        const entities = useEntityStore.getState().entities;
        const dashboard = computeEnergyDashboard(loadedPrefs!, stats, entities);

        // [fork] kept for the next time
        const own: Kept = { period, from: start, prefs: loadedPrefs!, dashboard, currency };
        if (currency && !useConnectionStore.getState().demo) keepOverview({ currency });
        if (keptOwner !== owner) kept.clear();
        keptOwner = owner;
        kept.set(period, own);
        setEnded({ state: 'ready', last: own });
      } catch (err) {
        if (cancelled) return;
        console.warn('[HAPulse] useEnergy failed:', err);
        setEnded((e) => ({ ...e, state: 'error' }));
      }
    })();

    return () => {
      cancelled = true;
    };
  }, [status, mode, owner, period, nonce]);

  // [fork] a card that is not set up in this home has no place
  const blank = useMemo(() => (known && isEnergyConfigured(known) ? { prefs: known, dashboard: blankEnergy(known) } : null), [known]);
  const reload = () => setNonce((n) => n + 1);
  if (ended.state !== 'not-configured') {
    // [fork] the period's own figures, from the last time while newer ones load; yesterday's are not today's
    const own = keptOwner === owner ? kept.get(period) : undefined;
    if (own && own.from === energyPeriodRange(period).start) {
      return { state: 'ready', dashboard: own.dashboard, prefs: own.prefs, currency: own.currency, loadedPeriod: period, blank: false, reload };
    }
    if (ended.state === 'loading' && !ended.last && blank) {
      return { state: 'loading', ...blank, currency: lastOverview().currency ?? null, loadedPeriod: period, blank: true, reload };
    }
  }
  const last = ended.last;
  return {
    state: ended.state,
    dashboard: last?.dashboard ?? null,
    prefs: last?.prefs ?? null,
    currency: last?.currency ?? null,
    loadedPeriod: last?.period ?? period,
    blank: false,
    reload,
  };
}
