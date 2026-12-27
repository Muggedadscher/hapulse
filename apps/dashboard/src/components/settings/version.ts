/** [fork] The version as text, copying it, and how many releases are new (settings head card and "Über HAPulse"). */

import { CURRENT_FORK_VERSION, CURRENT_VERSION, FORK_RELEASES, forkLabel } from '@hapulse/core';
import { copyText } from '../../lib/copyText';

export const VERSION_TEXT = `${CURRENT_VERSION} · ${forkLabel(CURRENT_FORK_VERSION)}`;

/** Copies "HAPulse 1.3.2 · F99". */
export const copyVersion = (): Promise<boolean> => copyText(`HAPulse ${VERSION_TEXT}`);

/** Releases of the last seven days. "Unseen" would always be none here: "Was ist neu" marks them seen at the start. */
export function newReleases(now: Date = new Date(), releases: readonly { date: string }[] = FORK_RELEASES): number {
  const from = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 6);
  return releases.filter((r) => new Date(`${r.date}T00:00:00`) >= from).length;
}
