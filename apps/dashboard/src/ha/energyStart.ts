/**
 * [fork] Whether the home has energy set up, asked once right when the connection is made: the overview waits for the
 * answer with its first cards (Home.tsx, at most two seconds) and gives the energy card its place from the start, as high
 * as with its values (EnergyGlas.tsx). Without it the card came after the others and moved them down under a finger.
 */

import { create } from 'zustand';
import type { EnergyPreferences } from '@hapulse/core';

interface EnergyStart {
  /** Asked and not answered yet. */
  pending: boolean;
  /** Home Assistant's energy settings, null = none; undefined = not known (no card before its data). */
  prefs: EnergyPreferences | null | undefined;
}

const LIMIT_MS = 2000;
let turn = 0;

export const useEnergyStart = create<EnergyStart>()(() => ({ pending: false, prefs: undefined }));

/** Asks a new connection; what was known stays until the answer is there. */
export function askEnergyStart(ask: () => Promise<EnergyPreferences | null>): void {
  const mine = ++turn;
  if (useEnergyStart.getState().prefs === undefined) useEnergyStart.setState({ pending: true });
  const timer = setTimeout(() => {
    if (mine === turn) useEnergyStart.setState({ pending: false });
  }, LIMIT_MS);
  ask()
    .then(
      (prefs) => mine === turn && useEnergyStart.setState({ pending: false, prefs }),
      () => mine === turn && useEnergyStart.setState({ pending: false }),
    )
    .finally(() => clearTimeout(timer));
}

/** Known at once (the demo). */
export function setEnergyStart(prefs: EnergyPreferences | null): void {
  turn++;
  useEnergyStart.setState({ pending: false, prefs });
}

/** Signed out: the next home may be another one. */
export function resetEnergyStart(): void {
  turn++;
  useEnergyStart.setState({ pending: false, prefs: undefined });
}
