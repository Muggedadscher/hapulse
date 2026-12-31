/**
 * [fork] The homes the sign-in page offers instead of asking for an address: the list on the HAPulse server (core
 * `signInHomes.ts`), a check mark on the chosen one. The native app has the same list (`SignInView.swift`). Without the file
 * there is no list, and "Weiter" asks for the address.
 */

import { useEffect, useState } from 'react';
import { Check, House } from 'lucide-react';
import { SIGN_IN_HOMES_FILE, readSignInHomes, type SignInHome } from '@hapulse/core';
import { useT } from '../../i18n/useT';
import { useRadioKeys } from '../settings/parts';
import '../guide/guide.css';

const LIMIT_MS = 4000;

/** Nothing there, no network or no answer in time is an empty list. */
export async function loadSignInHomes(limit = LIMIT_MS): Promise<SignInHome[]> {
  try {
    const res = await fetch(`/${SIGN_IN_HOMES_FILE}`, { cache: 'no-store', signal: AbortSignal.timeout(limit) });
    return res.ok ? readSignInHomes(await res.text()) : [];
  } catch {
    return [];
  }
}

/** The homes to choose from; null while the server is being asked. */
export function useSignInHomes(): SignInHome[] | null {
  const [homes, setHomes] = useState<SignInHome[] | null>(null);
  useEffect(() => {
    let gone = false;
    void loadSignInHomes().then((list) => {
      if (!gone) setHomes(list);
    });
    return () => {
      gone = true;
    };
  }, []);
  return homes;
}

export interface SignInHomesProps {
  homes: SignInHome[] | null;
  /** The chosen one. */
  home: SignInHome | undefined;
  onPick: (home: SignInHome) => void;
}

export function SignInHomes({ homes, home, onPick }: SignInHomesProps) {
  const t = useT();
  const chosen = homes?.findIndex((h) => h === home) ?? -1;
  const keys = useRadioKeys(homes?.length ?? 0, chosen);
  if (!homes) return <div className="guide-rows guide-rows--loading" role="status" aria-label={t('common.loading')}><span className="spinner" aria-hidden="true" /></div>;
  if (!homes.length) return null;
  return (
    <div className="guide-rows" role="radiogroup" aria-label={t('onboarding.homesLabel')} {...keys.group}>
      {homes.map((h, i) => (
        <button key={h.url} type="button" role="radio" aria-checked={i === chosen} tabIndex={keys.tabIndex(i)} className="guide-rows__row" onClick={() => onPick(h)}>
          <House size={22} strokeWidth={1.75} aria-hidden="true" />
          <span>{h.name}</span>
          <Check size={20} strokeWidth={2.5} className="guide-rows__check" aria-hidden="true" />
        </button>
      ))}
    </div>
  );
}
