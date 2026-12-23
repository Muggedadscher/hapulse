/**
 * [fork] Words for a group of door and window contacts, so the chip, the overview's card, the tafel and the lists never
 * disagree (like garageText.ts): an open one wins, then the ones without a connection, else the calm text.
 */

import type { ContactSummary } from '@hapulse/core';
import type { TFunction } from '../../i18n/useT';

export function contactSummaryText(
  t: TFunction,
  s: Pick<ContactSummary, 'open' | 'unavailable'>,
  /** Each place keeps its own wording for open and calm. */
  openText: (count: number) => string,
  calm: string,
): string {
  if (s.open > 0) return openText(s.open);
  if (s.unavailable > 0) return t('garage.unavailableCount', { count: s.unavailable });
  return calm;
}
