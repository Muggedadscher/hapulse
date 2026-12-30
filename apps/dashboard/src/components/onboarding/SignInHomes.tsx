/**
 * [fork] The homes the sign-in page offers instead of asking for an address: the list on the HAPulse server (core
 * `signInHomes.ts`), a check mark on the chosen one, "another address" last. The native app has the same list
 * (`SignInView.swift`). Without the file there is no list, and the page asks for the address as always.
 */

import { useEffect, useState } from 'react';
import { Check, House, Link, type LucideIcon } from 'lucide-react';
import { SIGN_IN_HOMES_FILE, readSignInHomes, type SignInHome } from '@hapulse/core';
import { useT } from '../../i18n/useT';
import { useRadioKeys } from '../settings/parts';
import './SignInHomes.css';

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
  /** The chosen one; undefined = another address. */
  home: SignInHome | undefined;
  disabled: boolean;
  onPick: (url: string | null) => void;
}

export function SignInHomes({ homes, home, disabled, onPick }: SignInHomesProps) {
  const t = useT();
  const rows: { url: string | null; name: string; Icon: LucideIcon }[] = [
    ...(homes ?? []).map((h) => ({ url: h.url, name: h.name, Icon: House })),
    { url: null, name: t('onboarding.otherAddress'), Icon: Link },
  ];
  const chosen = rows.findIndex((r) => r.url === (home?.url ?? null));
  const keys = useRadioKeys(rows.length, chosen);
  if (homes && !homes.length) return null;
  return (
    <div className="onboarding__field">
      <span id="sign-in-homes" className="onboarding__label">{t('onboarding.homesLabel')}</span>
      {homes ? (
        <div className="sign-in-homes" role="radiogroup" aria-labelledby="sign-in-homes" {...keys.group}>
          {rows.map(({ url, name, Icon }, i) => (
            <button
              key={url ?? ''}
              type="button"
              role="radio"
              aria-checked={i === chosen}
              tabIndex={keys.tabIndex(i)}
              className="sign-in-homes__row"
              disabled={disabled}
              onClick={() => onPick(url)}
            >
              <Icon size={22} strokeWidth={1.75} className="sign-in-homes__icon" aria-hidden="true" />
              <span className="sign-in-homes__name">{name}</span>
              <Check size={20} strokeWidth={2.5} className="sign-in-homes__check" aria-hidden="true" />
            </button>
          ))}
        </div>
      ) : (
        <div className="sign-in-homes sign-in-homes--loading" role="status" aria-label={t('common.loading')}>
          <span className="spinner" aria-hidden="true" />
        </div>
      )}
    </div>
  );
}
