/**
 * Energy data facade.
 *
 * Routes energy preference / statistics / currency reads to the live HA
 * connection, or to demo data in demo mode. Components must go through here —
 * never touch the HAConnection directly.
 */

import {
  DEMO_BATTERY_KWH,
  DEMO_ENERGY_PREFS,
  demoBatteryStatistics,
  demoEnergyStatistics,
} from '@hapulse/core';
import type {
  EnergyPreferences,
  StatisticsMap,
  StatisticsPeriod,
} from '@hapulse/core';
import { useConnectionStore, getLiveConnection } from '../stores/connectionStore';
import { useEntityStore } from '../stores/entityStore';
import { demoEnergyPrefs, demoEnergyWait } from './demoEnergy'; // [fork] lab checks: energy off, a held load

/** Fetch the Energy dashboard preferences (demo or live). */
export async function getEnergyPrefs(): Promise<EnergyPreferences | null> {
  const { demo } = useConnectionStore.getState();
  if (demo) return demoEnergyPrefs(DEMO_ENERGY_PREFS); // [fork] demoEnergy.ts
  const conn = getLiveConnection();
  return conn ? conn.fetchEnergyPrefs() : null;
}

/** Fetch long-term statistics for the given ids over a range (demo or live). */
export async function getStatistics(
  statisticIds: string[],
  period: StatisticsPeriod,
  start: string,
  end?: string
): Promise<StatisticsMap> {
  const { demo } = useConnectionStore.getState();
  if (demo) {
    await demoEnergyWait(); // [fork] demoEnergy.ts
    return demoEnergyStatistics(statisticIds, period, start, end ?? new Date().toISOString());
  }
  const conn = getLiveConnection();
  return conn ? conn.fetchStatistics(statisticIds, period, start, end) : {};
}

/**
 * [fork] The batteries' energy counters per 5 minutes (kWh, ms; Home Assistant keeps these rows as long as its states):
 * what tells a corrected charge from a real one in the battery's history.
 */
export async function getBatteryStatistics(ids: string[], start: number, end: number): Promise<StatisticsMap> {
  if (useConnectionStore.getState().demo) {
    const soc = parseFloat(useEntityStore.getState().entities['sensor.demo_battery_soc']?.state ?? '');
    return demoBatteryStatistics(ids, start, end, Date.now(), Number.isNaN(soc) ? 71 : soc, DEMO_BATTERY_KWH);
  }
  const conn = getLiveConnection();
  return conn ? conn.fetchStatistics(ids, '5minute', new Date(start).toISOString(), new Date(end).toISOString(), ['change']) : {};
}

/** Fetch the configured currency (demo returns EUR). */
export async function getCurrency(): Promise<string | null> {
  const { demo } = useConnectionStore.getState();
  if (demo) return 'EUR';
  const conn = getLiveConnection();
  return conn ? conn.fetchCurrency() : null;
}
