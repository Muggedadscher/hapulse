/**
 * [fork] Door and window contacts — the one rule the chip, the security cards, the lists and the room share, like
 * `locks.ts` and `garage.ts`: a contact without a connection says nothing about its door, so it never counts as closed.
 * Tested in scripts/smoke.mjs.
 */

import type { HassEntity } from './types.js';

/** Open, closed, or not reachable (`unavailable`, `unknown`). */
export type ContactStatus = 'open' | 'unavailable' | 'closed';

export function contactStatus(state: string): ContactStatus {
  if (state === 'on') return 'open';
  return state === 'unavailable' || state === 'unknown' ? 'unavailable' : 'closed';
}

export interface ContactSummary {
  total: number;
  open: number;
  unavailable: number;
}

export function contactSummary(contacts: readonly HassEntity[]): ContactSummary {
  const s: ContactSummary = { total: contacts.length, open: 0, unavailable: 0 };
  for (const c of contacts) {
    const status = contactStatus(c.state);
    if (status !== 'closed') s[status]++;
  }
  return s;
}

/** One open contact → open; otherwise one without a connection → unavailable (never "all closed"). */
export function contactTone(s: Pick<ContactSummary, 'open' | 'unavailable'>): ContactStatus {
  return s.open > 0 ? 'open' : s.unavailable > 0 ? 'unavailable' : 'closed';
}

const RANK: Record<ContactStatus, number> = { open: 0, unavailable: 1, closed: 2 };

/** Open ones first, then the ones without a connection, then the closed ones; otherwise in the given order. */
export function sortContacts(contacts: readonly HassEntity[]): HassEntity[] {
  return [...contacts].sort((a, b) => RANK[contactStatus(a.state)] - RANK[contactStatus(b.state)]);
}
