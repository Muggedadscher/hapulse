/** [fork] Texts and numbers for the music page's parts. */

import { useCallback, useMemo } from 'react';
import { formatNumber } from '@hapulse/core';
import { useLocale, useT } from '../../i18n/useT';
import type { TKey } from '../../i18n/useT';

/** The translator as core's functions take it (`speakerLine`): they name keys of the locale files. */
export function useSpeakerWords(): (key: string, vars?: Record<string, string | number>) => string {
  const t = useT();
  return useMemo(() => (key, vars) => t(key as TKey, vars), [t]);
}

export function useFormatNumber(): (n: number) => string {
  const locale = useLocale();
  return useCallback((n) => formatNumber(n, locale), [locale]);
}
