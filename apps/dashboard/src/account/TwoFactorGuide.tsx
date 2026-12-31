/**
 * [fork] The code for the account, one step per page (Jannick, 2026-12-31: easy for people who are not at home with
 * technology), as in the native app (`TwoFactorGuide.swift`): the question with "Später", getting the code, inserting it,
 * done; "Klappt nicht?" leads to help. iPhone and iPad get the code in Apple's "Passwords" and paste it with one tap, at a
 * computer the iPhone scans the picture and the code is typed, Android takes any app for codes. That the code has to be
 * carried over stays on purpose: it proves that it is saved, and nobody in the home can undo a lock-out.
 */

import { useCallback, useEffect, useId, useRef, useState } from 'react';
import { useNavigate } from 'react-router';
import { Check, ClipboardPaste, Copy, KeyRound, ShieldCheck } from 'lucide-react';
import { applePasswordsLink, signInHost, TOTP_DIGITS, twoFactorDigits } from '@hapulse/core';
import type { HAUser } from '@hapulse/core';
import { GuideButton, GuideMark, GuideNote, GuidePage, GuideProblem, GuideRows, GuideSteps, type GuidePageProps } from '../components/guide/GuidePage';
import { GuideWindow } from '../components/guide/GuideWindow';
import { useT } from '../i18n/useT';
import { copyText } from '../lib/copyText';
import { useConnectionStore } from '../stores/connectionStore';
import { appleDevice, codeDevice } from './device';
import { useTwoFactorStore } from './twoFactorStore';
import './twofactor.css';

type Step = 'ask' | 'get' | 'put' | 'help' | 'noName' | 'wrong' | 'other' | 'done';

/** "Passwords" is in front by then, or stands beside this page (iPad). */
const AWAY_MS = 4000;

/** The picture for a second device. */
function QrCode() {
  const t = useT();
  const qr = useTwoFactorStore((s) => s.setup?.qr);
  return (
    <span className="mfa-qr">
      {qr ? <img src={`data:image/svg+xml;charset=utf-8,${encodeURIComponent(qr)}`} alt={t('twoFactor.qrAlt')} /> : <span className="spinner" aria-hidden="true" />}
    </span>
  );
}

/** The picture and the key, for any other app. */
function KeyCard() {
  const t = useT();
  const secret = useTwoFactorStore((s) => s.setup?.secret);
  const [copied, setCopied] = useState(false);
  useEffect(() => setCopied(false), [secret]);
  const Icon = copied ? Check : Copy;
  return (
    <div className="guide-rows">
      <div className="mfa-key"><QrCode /></div>
      <button type="button" className="guide-rows__row" disabled={!secret} onClick={() => secret && void copyText(secret).then(setCopied)}>
        <Icon size={22} strokeWidth={1.75} aria-hidden="true" />
        <span role="status">{t(copied ? 'twoFactor.copied' : 'twoFactor.copyKey')}</span>
      </button>
    </div>
  );
}

function CodeField({ value, onChange, invalid, busy, focused, inputRef }: {
  value: string;
  onChange: (code: string) => void;
  invalid: boolean;
  busy: boolean;
  /** the keyboard comes with the page */
  focused: boolean;
  inputRef: React.RefObject<HTMLInputElement | null>;
}) {
  const t = useT();
  return (
    <div className="mfa-code" data-invalid={invalid}>
      {Array.from({ length: TOTP_DIGITS }, (_, i) => (
        <b key={i} aria-hidden="true" data-now={i === value.length}>{value[i] ?? ''}</b>
      ))}
      {/* one real field over the boxes, so the keyboard's suggestion, pasting and VoiceOver work */}
      <input
        ref={inputRef}
        type="text"
        inputMode="numeric"
        autoComplete="one-time-code"
        aria-label={t('twoFactor.typeTitle')}
        aria-invalid={invalid}
        autoFocus={focused}
        readOnly={busy}
        value={value}
        onChange={(e) => onChange(twoFactorDigits(e.target.value))}
      />
    </div>
  );
}

export function TwoFactorGuide({ user }: { user: HAUser }) {
  const shown = useTwoFactorStore((s) => s.window);
  const close = useTwoFactorStore((s) => s.close);
  const titleId = useId();
  if (!shown || shown === 'off') return null;
  return (
    <GuideWindow labelledBy={titleId} onClose={close}>
      {(leave) => <Pages user={user} titleId={titleId} leave={leave} />}
    </GuideWindow>
  );
}

function Pages({ user, titleId, leave }: { user: HAUser; titleId: string; leave: () => void }) {
  const t = useT();
  const navigate = useNavigate();
  const { window: shown, setup, busy, problem, begin, confirm, forgetProblem, askAgain, close } = useTwoFactorStore();
  const url = useConnectionStore((s) => s.url);
  const demo = useConnectionStore((s) => s.demo);
  const disconnect = useConnectionStore((s) => s.disconnect);
  // the hint and the settings begin with the first step
  const [start] = useState<Step>(shown === 'ask' ? 'ask' : 'get');
  const [path, setPath] = useState<Step[]>([start]);
  const [back, setBack] = useState(false);
  const [code, setCode] = useState('');
  /** what was inserted is no code */
  const [noCode, setNoCode] = useState(false);
  /** the code comes from another app than "Passwords" */
  const [other, setOther] = useState(codeDevice() === 'android');
  const field = useRef<HTMLInputElement>(null);
  const away = useRef<(() => void) | null>(null);

  const device = codeDevice();
  const apple = { device: appleDevice() };
  // the demo has no address of its own
  const host = demo && !url ? 'ha.example.org' : signInHost(url);
  const canPaste = device !== 'desktop' && window.isSecureContext && !!navigator.clipboard?.readText;
  const step: Step = shown === 'done' ? 'done' : path.at(-1)!;

  const go = useCallback((next: (path: Step[]) => Step[], backwards = false) => {
    away.current?.();
    setBack(backwards);
    setNoCode(false);
    setPath(next);
  }, []);
  const push = (next: Step) => go((p) => [...p, next]);
  /** back to the step where the code goes in, from any page of the help */
  const toPut = () => go((p) => [...p.slice(0, p.indexOf('get') + 1), 'put']);

  useEffect(() => {
    forgetProblem();
    if (start === 'get') void begin(user.id);
    return () => away.current?.();
  }, [begin, forgetProblem, start, user.id]);
  useEffect(() => {
    // a wrong or outdated code is not worth correcting digit by digit
    if (problem === 'wrong' || problem === 'expired') setCode('');
    // a new setup: the code saved before is worth nothing, so back to getting one
    if (problem === 'expired') go((p) => p.slice(0, p.indexOf('get') + 1), true);
  }, [problem, go]);

  const typed = (next: string) => {
    if (next === code) return;
    setCode(next);
    if (next) {
      setNoCode(false);
      forgetProblem();
    }
    if (next.length === TOTP_DIGITS) void confirm(next);
  };
  /** Exactly six digits are a code ("482 913"); anything else that was copied would fill in wrong ones. */
  const paste = () => void navigator.clipboard.readText().then((text) => {
    const digits = text.replace(/[\s-]/g, '');
    forgetProblem();
    if (/^\d+$/.test(digits) && digits.length === TOTP_DIGITS) {
      setNoCode(false);
      setCode(digits);
      void confirm(digits);
    } else {
      setCode('');
      setNoCode(true);
    }
  }, () => field.current?.focus()); // not allowed: it can be typed

  /** "Passwords" opens; coming back, the code is next. */
  const opened = () => {
    const next = () => push('put');
    const hidden = () => { if (document.visibilityState === 'hidden') next(); };
    const timer = setTimeout(next, AWAY_MS);
    document.addEventListener('visibilitychange', hidden);
    away.current = () => {
      away.current = null;
      clearTimeout(timer);
      document.removeEventListener('visibilitychange', hidden);
    };
  };

  const signInAgain = () => {
    askAgain(user.id);
    close();
    disconnect();
    navigate('/onboarding');
  };

  const stepOf = (n: number) => t('twoFactor.step', { step: n, steps: 2 });
  const help = <GuideButton kind="link" disabled={busy && !!setup} onClick={() => push('help')}>{t('twoFactor.help')}</GuideButton>;
  const failed = !setup && problem === 'unreachable';
  const next = failed
    ? <GuideButton onClick={() => void begin(user.id)}>{t('twoFactor.retry')}</GuideButton>
    : <GuideButton disabled={!setup} onClick={() => push('put')}>{t('onboarding.next')}</GuideButton>;
  const later = <GuideButton kind="quiet" onClick={leave}>{t('twoFactor.helpLater')}</GuideButton>;
  const getProblem = <>
    {problem === 'expired' && <GuideProblem text={t('twoFactor.expired')} />}
    {failed && <GuideProblem text={t('twoFactor.unreachable')} />}
  </>;

  const getApple = (): Omit<GuidePageProps, 'id'> => ({
    title: t('twoFactor.getTitle'),
    lead: t('twoFactor.getText'),
    children: <>
      {getProblem}
      <GuideSteps steps={[
        { text: t('twoFactor.getName'), sample: <><KeyRound size={16} strokeWidth={1.75} />{user.name}</> },
        { text: t('twoFactor.getCopy'), sample: <>{t('twoFactor.codeWord')}<i className="mfa-sample-code">{'173\u00a0936'}</i></> },
        { text: t('twoFactor.getBackBrowser') },
      ]} />
      <GuideNote text={t('twoFactor.getFirst')} />
    </>,
    main: failed ? next : setup
      ? <GuideButton href={applePasswordsLink(setup.secret, user.name, host)} onClick={opened}>{t('twoFactor.openPasswords')}</GuideButton>
      : <GuideButton busy>{t('twoFactor.openPasswords')}</GuideButton>,
  });
  const getDesktop = (): Omit<GuidePageProps, 'id'> => ({
    title: t('twoFactor.getTitle'),
    lead: t('twoFactor.scanText'),
    wide: true,
    children: <>
      {getProblem}
      <div className="mfa-scan">
        <QrCode />
        <GuideSteps steps={[{ text: t('twoFactor.scanCamera') }, { text: t('twoFactor.scanTap') }, { text: t('twoFactor.getName') }]} />
      </div>
    </>,
    main: next,
  });
  const getAndroid = (): Omit<GuidePageProps, 'id'> => ({
    title: t('twoFactor.getTitle'), lead: t('twoFactor.otherText'), children: <>{getProblem}<KeyCard /></>, main: next,
  });

  const pages: Record<Step, () => Omit<GuidePageProps, 'id'>> = {
    ask: () => ({
      title: t('twoFactor.askHead'),
      lead: t(device === 'android' ? 'twoFactor.askTextApp' : 'twoFactor.askText', apple),
      mark: <GuideMark Icon={ShieldCheck} />,
      children: <GuideNote text={t('twoFactor.askNote')} />,
      main: (
        <GuideButton onClick={() => {
          void begin(user.id);
          push('get');
        }}>{t('twoFactor.start')}</GuideButton>
      ),
      second: <GuideButton kind="quiet" onClick={leave}>{t('twoFactor.later')}</GuideButton>,
    }),
    get: () => ({
      ...(device === 'apple' ? getApple() : device === 'android' ? getAndroid() : getDesktop()),
      step: stepOf(1),
      second: help,
    }),
    put: () => {
      const pasting = canPaste && !other;
      const working = busy && !!setup;
      return {
        title: t(pasting ? 'twoFactor.putTitle' : 'twoFactor.typeTitle'),
        lead: t(pasting ? 'twoFactor.putText' : other ? 'twoFactor.typeTextApp' : 'twoFactor.typeText', apple),
        step: stepOf(2),
        children: <>
          <CodeField value={code} onChange={typed} invalid={problem === 'wrong'} busy={working} focused={!pasting} inputRef={field} />
          {noCode && <GuideProblem text={t(other ? 'twoFactor.noCodeApp' : 'twoFactor.noCode')} />}
          {problem === 'wrong' && <GuideProblem text={t('twoFactor.wrong')} />}
          {problem === 'unreachable' && <GuideProblem text={t('twoFactor.unreachable')} />}
          {pasting && !noCode && !problem && <GuideNote text={t('twoFactor.putAgain', apple)} />}
        </>,
        main: working ? <p className="guide-busy" role="status"><span className="spinner" aria-hidden="true" />{t('twoFactor.turningOn')}</p>
          : problem === 'unreachable' && code.length === TOTP_DIGITS ? <GuideButton onClick={() => void confirm(code)}>{t('twoFactor.retry')}</GuideButton>
            : canPaste && <GuideButton onClick={paste}><ClipboardPaste size={20} strokeWidth={2} aria-hidden="true" />{t('twoFactor.paste')}</GuideButton>,
        second: help,
      };
    },
    help: () => ({
      title: t('twoFactor.helpTitle'),
      children: <>
        <GuideRows rows={[
          ...(device === 'android' ? [] : [{ title: t('twoFactor.helpNoName'), onClick: () => push('noName') }]),
          { title: t('twoFactor.helpWrong'), onClick: () => push('wrong') },
          ...(device === 'android' ? [] : [{ title: t('twoFactor.helpOther'), onClick: () => push('other') }]),
        ]} />
        <GuideNote text={t('twoFactor.helpNote')} />
      </>,
      main: later,
    }),
    noName: () => ({
      title: t('twoFactor.noNameTitle'),
      lead: t('twoFactor.noNameText', apple),
      // at a computer it is the iPhone where the password is missing
      main: device === 'desktop' ? later : <GuideButton onClick={signInAgain}>{t('twoFactor.signInAgain')}</GuideButton>,
    }),
    wrong: () => ({
      title: t('twoFactor.wrongTitle'),
      lead: t(canPaste && !other ? 'twoFactor.wrongText' : 'twoFactor.wrongTextApp'),
      main: <GuideButton onClick={toPut}>{t(canPaste && !other ? 'twoFactor.putTitle' : 'twoFactor.typeTitle')}</GuideButton>,
    }),
    other: () => ({
      title: t('twoFactor.otherTitle'),
      lead: t('twoFactor.otherText'),
      children: <KeyCard />,
      main: (
        <GuideButton disabled={!setup} onClick={() => {
          setOther(true);
          toPut();
        }}>{t('onboarding.next')}</GuideButton>
      ),
    }),
    done: () => ({
      title: t('twoFactor.doneHead'),
      lead: t(device === 'desktop' ? 'twoFactor.doneTextComputer' : device === 'android' ? 'twoFactor.doneTextApp' : 'twoFactor.doneText', apple),
      sky: true,
      mark: <GuideMark Icon={Check} done />,
      main: <GuideButton onClick={leave}>{t('twoFactor.finish')}</GuideButton>,
    }),
  };

  return (
    <GuidePage
      id={step}
      titleId={titleId}
      back={back && step !== 'done'}
      onBack={path.length > 1 && step !== 'done' && !(busy && step === 'put') ? () => go((p) => p.slice(0, -1), true) : undefined}
      onClose={path.length === 1 && step === 'get' ? leave : undefined}
      {...pages[step]()}
    />
  );
}
