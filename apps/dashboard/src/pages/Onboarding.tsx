/**
 * Onboarding page — HA OAuth sign-in (primary), LLAT connect (advanced), demo mode.
 *
 * [fork] One step per page (Jannick, 2026-12-31: easy for people who are not at home with technology), as in the native
 * app (`SignInView.swift`): a greeting with the home already chosen, then what Home Assistant's own page is about to ask.
 * Address, long-lived token and demo stand behind "Ich möchte zu einem anderen Zuhause". The step is part of the browser's
 * history, so its back button works, also from Home Assistant's page.
 */

import { useState, useEffect, type FormEvent } from 'react';
import { useLocation, useNavigate, useNavigationType } from 'react-router';
import { useShallow } from 'zustand/react/shallow';
import { House, KeyRound, Link } from 'lucide-react';
import { dayPart, HAAuthError, HAConnectionError } from '@hapulse/core';
import { GuideButton, GuideNote, GuidePage, GuideProblem, GuideRows, GuideSteps, type GuidePageProps } from '../components/guide/GuidePage';
import { SignInHomes, useSignInHomes } from '../components/onboarding/SignInHomes';
import { PulseLogo } from '../components/ui/PulseLogo';
import { DashboardBootLoading } from '../components/ui/DashboardBootLoading';
import { useConnectionStore } from '../stores/connectionStore';
import { setSkyThemeColor } from '../theme/glasAppearance';
import { useT } from '../i18n/useT';

type Step = 'welcome' | 'elsewhere' | 'address' | 'token' | 'how';

/** What the browser's history keeps of a step. */
interface StepState {
  step: Step;
  /** `how`: the address to sign in to */
  target?: string;
  /** it was typed, not chosen */
  typed?: boolean;
}

const FORM = 'sign-in-form';

function detectMixedContent(url: string): boolean {
  return (
    window.location.protocol === 'https:' &&
    (url.startsWith('http://') || url.startsWith('ws://'))
  );
}

/** True when the current URL contains the HA auth callback query param. */
function isAuthCallback(): boolean {
  return window.location.search.includes('auth_callback=1');
}

const trimmed = (url: string) => url.trim().replace(/\/+$/, '');

export function Onboarding() {
  const { status, error: storeError, signInWithHomeAssistant, connect, startDemo } =
    useConnectionStore(
      useShallow((s) => ({
        status: s.status,
        error: s.error,
        signInWithHomeAssistant: s.signInWithHomeAssistant,
        connect: s.connect,
        startDemo: s.startDemo,
      }))
    );

  const navigate = useNavigate();
  const location = useLocation();
  const back = useNavigationType() === 'POP';
  const t = useT();
  const state = location.state as StepState | null;
  const step = state?.step ?? 'welcome';

  // ---- Redirect when already connected ----
  useEffect(() => {
    if (status === 'connected') {
      navigate('/', { replace: true });
    }
  }, [status, navigate]);

  // the homes of the HAPulse server; null = being asked
  const homes = useSignInHomes();
  const [picked, setPicked] = useState<string | null>(null);
  const home = homes?.find((h) => h.url === picked) ?? homes?.[0];
  const [address, setAddress] = useState(state?.typed ? state.target ?? '' : '');
  const [token, setToken] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  // what went wrong on one page is not said on the next
  useEffect(() => setError(null), [step]);
  // the page comes back out of the browser's memory while it still waits for Home Assistant's
  useEffect(() => {
    const shown = (e: PageTransitionEvent) => { if (e.persisted) setBusy(false); };
    window.addEventListener('pageshow', shown);
    return () => window.removeEventListener('pageshow', shown);
  }, []);
  // the browser's bar takes the colour of the sky below it
  useEffect(() => {
    if (step !== 'welcome') return undefined;
    setSkyThemeColor(dayPart(new Date().getHours()));
    return () => setSkyThemeColor(null);
  }, [step]);

  const go = (next: StepState) => navigate(location.pathname, { state: next });

  // ---- Callback leg: store error (from init()) is shown on the greeting ----
  const callbackFailed = isAuthCallback() ? storeError : null;

  /** The address as it can be used, or what is wrong with it on the page. */
  function usable(url: string, mixed: 'onboarding.oauthMixedContent' | 'onboarding.tokenMixedContent'): string | null {
    const clean = trimmed(url);
    if (clean && !detectMixedContent(clean)) return clean;
    setError(t(clean ? mixed : 'onboarding.errorMissingUrl'));
    return null;
  }

  // ---- The typed address ----
  function handleAddress(e: FormEvent) {
    e.preventDefault();
    const target = usable(address, 'onboarding.oauthMixedContent');
    if (target) go({ step: 'how', target, typed: true });
  }

  // ---- OAuth sign-in ----
  async function handleOAuthSignIn() {
    setError(null);
    const target = usable(state?.target ?? '', 'onboarding.oauthMixedContent');
    if (!target) return;
    setBusy(true);
    try {
      // This triggers a redirect — page navigates away; never resolves on success.
      await signInWithHomeAssistant(target);
    } catch (err) {
      if (err instanceof HAAuthError) {
        setError(t('onboarding.signInFailed'));
      } else if (err instanceof HAConnectionError) {
        setError(t('onboarding.connectionError', { message: err.message }));
      } else {
        setError(t('onboarding.oauthGenericError'));
      }
      setBusy(false);
    }
    // If redirect happens the component unmounts — no finally needed.
  }

  // ---- Token connect ----
  async function handleTokenConnect(e: FormEvent) {
    e.preventDefault();
    if (busy) return;
    setError(null);
    if (!address.trim()) return setError(t('onboarding.errorMissingUrl'));
    if (!token.trim()) return setError(t('onboarding.errorMissingToken'));
    const target = usable(address, 'onboarding.tokenMixedContent');
    if (!target) return;

    setBusy(true);
    try {
      await connect(target, token.trim());
      navigate('/', { replace: true });
    } catch (err) {
      if (err instanceof HAAuthError) {
        setError(t('onboarding.tokenRejected'));
      } else if (err instanceof HAConnectionError) {
        setError(t('onboarding.connectionError', { message: err.message }));
      } else {
        setError(t('onboarding.tokenGenericError'));
      }
    } finally {
      setBusy(false);
    }
  }

  function handleDemo() {
    startDemo();
    navigate('/', { replace: true });
  }

  // ---- Connecting/connected: show the branded loader instead of the form ----
  // Covers the OAuth callback leg (init() resuming), an in-flight sign-in, and
  // the brief window after a successful connect while the redirect effect above
  // navigates to "/". Keeps the loading animation seamless with the boot gate.
  if (status === 'connecting' || status === 'connected') {
    return <DashboardBootLoading label={isAuthCallback() ? t('onboarding.finishingSignIn') : t('onboarding.connecting')} />;
  }

  const problem = error && <GuideProblem text={error} />;
  /** `named`: the page's title does not say what the field is */
  const addressField = (id: string, named: boolean) => (
    <div className="guide-field">
      {named && <label htmlFor={id}>{t('onboarding.urlLabel')}</label>}
      <input id={id} type="url" aria-label={named ? undefined : t('onboarding.urlLabel')} placeholder={t('onboarding.urlPlaceholder')}
        value={address} autoComplete="url" autoCapitalize="none" spellCheck={false} disabled={busy} autoFocus={!named}
        onChange={(e) => {
          setAddress(e.target.value);
          setError(null);
        }} />
    </div>
  );
  const mixedContent = detectMixedContent(address.trim()) && !error && <GuideProblem warning text={t('onboarding.mixedContentWarning')} />;

  const pages: Record<Step, () => Omit<GuidePageProps, 'id'>> = {
    welcome: () => ({
      title: t('onboarding.welcome'),
      lead: t('onboarding.welcomeText'),
      sky: true,
      mark: <PulseLogo size={104} />,
      children: <>
        <SignInHomes homes={homes} home={home} onPick={(h) => setPicked(h.url)} />
        {callbackFailed && <GuideProblem text={callbackFailed} />}
      </>,
      main: (
        <GuideButton disabled={!homes} onClick={() => go(home ? { step: 'how', target: home.url } : { step: 'address' })}>
          {t('onboarding.next')}
        </GuideButton>
      ),
      second: (
        <GuideButton kind="link" onClick={() => go({ step: 'elsewhere' })}>
          {t(homes && !homes.length ? 'onboarding.moreWays' : 'onboarding.elsewhere')}
        </GuideButton>
      ),
    }),
    elsewhere: () => ({
      title: t(homes && !homes.length ? 'onboarding.moreWays' : 'onboarding.elsewhereTitle'),
      children: <>
        <GuideRows rows={[
          { title: t('onboarding.typeAddress'), Icon: Link, onClick: () => go({ step: 'address' }) },
          {
            title: t('onboarding.tokenSubmit'), Icon: KeyRound, onClick: () => {
              if (!address && home) setAddress(home.url); // nobody types the address of a known home
              go({ step: 'token' });
            },
          },
          { title: t('onboarding.tryDemo'), Icon: House, onClick: handleDemo },
        ]} />
        <GuideNote text={t('onboarding.addressNote')} />
      </>,
    }),
    address: () => ({
      title: t('onboarding.typeAddress'),
      children: (
        <form id={FORM} onSubmit={handleAddress} noValidate>
          {addressField('ha-url-oauth', false)}
          {mixedContent}
          {problem}
          <GuideNote text={t('onboarding.addressNote')} />
        </form>
      ),
      main: <GuideButton form={FORM}>{t('onboarding.next')}</GuideButton>,
    }),
    token: () => ({
      title: t('onboarding.tokenSubmit'),
      children: (
        <form id={FORM} onSubmit={(e) => void handleTokenConnect(e)} noValidate>
          {problem}
          {addressField('ha-url-token', true)}
          {mixedContent}
          <div className="guide-field">
            <label htmlFor="ha-token">{t('onboarding.tokenLabel')}</label>
            <input id="ha-token" type="password" placeholder={t('onboarding.tokenPlaceholder')} value={token}
              autoComplete="current-password" spellCheck={false} disabled={busy}
              onChange={(e) => {
                setToken(e.target.value);
                setError(null);
              }} />
          </div>
          <GuideNote text={t('onboarding.tokenHint')} />
        </form>
      ),
      main: <GuideButton form={FORM} busy={busy}>{t('onboarding.signInNow')}</GuideButton>,
    }),
    how: () => ({
      title: t('onboarding.howTitle'),
      children: <>
        {/* above the steps: it is what the page is about now */}
        {problem}
        <GuideSteps steps={[{ text: t('onboarding.howOpens') }, { text: t('onboarding.howName') }, { text: t('onboarding.howSaveBrowser') }]} />
        <GuideNote text={t('onboarding.howBox')} />
        <GuideNote text={t('onboarding.howWho')} />
      </>,
      main: <GuideButton busy={busy} onClick={() => void handleOAuthSignIn()}>{t('onboarding.signInNow')}</GuideButton>,
    }),
  };

  return <GuidePage id={step} back={back} onBack={step === 'welcome' || busy ? undefined : () => navigate(-1)} {...pages[step]()} />;
}
