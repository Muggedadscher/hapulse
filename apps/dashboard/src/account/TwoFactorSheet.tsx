/**
 * [fork] The windows of the two-factor sign-in (Jannick, 2026-12-27; draft /papa-app-einrichten): the reminder with
 * "Später", saving and entering the code, "it is on", and switching it off. iPhone and iPad save the code in Apple's
 * "Passwords" with one tap, a computer shows the QR code for the phone, Android names a code app instead.
 */

import { useEffect, useId, useState } from 'react';
import type { ReactNode } from 'react';
import { AlertCircle, Check, ChevronRight, Copy, KeyRound, LogIn, ShieldCheck } from 'lucide-react';
import { applePasswordsLink, signInHost, TOTP_DIGITS, twoFactorDigits } from '@hapulse/core';
import type { HAUser } from '@hapulse/core';
import { Modal } from '../components/ui/Modal';
import { useT } from '../i18n/useT';
import { copyText } from '../lib/copyText';
import { useConnectionStore } from '../stores/connectionStore';
import { appleDevice, codeDevice } from './device';
import { turnOffTwoFactor } from './twoFactorApi';
import { useTwoFactorStore } from './twoFactorStore';
import './twofactor.css';

const ROW_ICON = { size: 22, strokeWidth: 1.75, 'aria-hidden': true } as const;

function Mark({ done = false }: { done?: boolean }) {
  return (
    <div className="mfa-mark" data-done={done} aria-hidden="true">
      <span className="mfa-mark__disc">{done ? <Check size={38} strokeWidth={2.6} /> : <ShieldCheck size={42} strokeWidth={1.5} />}</span>
      {!done && <span className="mfa-mark__dots">{Array.from({ length: TOTP_DIGITS }, (_, i) => <i key={i} />)}</span>}
    </div>
  );
}

/** The QR code and the key, for a second device or any other app. */
function ScanList({ caption }: { caption: string }) {
  const t = useT();
  const setup = useTwoFactorStore((s) => s.setup);
  const [copied, setCopied] = useState(false);
  useEffect(() => setCopied(false), [setup?.secret]);
  return (
    <div className="mfa-list">
      <div className="mfa-qr">
        <span className="mfa-qr__code">
          {setup?.qr && <img src={`data:image/svg+xml;charset=utf-8,${encodeURIComponent(setup.qr)}`} alt={t('twoFactor.qrAlt')} />}
        </span>
        <p>{caption}</p>
      </div>
      <button type="button" className="mfa-row" disabled={!setup} onClick={() => setup && void copyText(setup.secret).then(setCopied)}>
        <Copy {...ROW_ICON} />
        <span role="status">{t(copied ? 'twoFactor.copied' : 'twoFactor.copyKey')}</span>
      </button>
    </div>
  );
}

function CodeField({ value, onChange, onEnter, invalid, labelledBy, describedBy }: {
  value: string;
  onChange: (code: string) => void;
  onEnter: () => void;
  invalid: boolean;
  labelledBy: string;
  describedBy: string;
}) {
  return (
    <div className="mfa-list mfa-code" data-invalid={invalid}>
      {Array.from({ length: TOTP_DIGITS }, (_, i) => (
        <b key={i} aria-hidden="true" data-now={i === value.length}>{value[i] ?? ''}</b>
      ))}
      {/* one real field over the boxes, so the keyboard's suggestion, pasting and VoiceOver work */}
      <input
        type="text"
        inputMode="numeric"
        autoComplete="one-time-code"
        aria-labelledby={labelledBy}
        aria-describedby={describedBy}
        aria-invalid={invalid}
        value={value}
        onChange={(e) => onChange(twoFactorDigits(e.target.value))}
        onKeyDown={(e) => { if (e.key === 'Enter') onEnter(); }}
      />
    </div>
  );
}

export function TwoFactorSheet({ user }: { user: HAUser }) {
  const t = useT();
  const { window: shown, setup, busy, problem, open, close, begin, confirm } = useTwoFactorStore();
  const url = useConnectionStore((s) => s.url);
  const demo = useConnectionStore((s) => s.demo);
  const [code, setCode] = useState('');
  const [other, setOther] = useState(false);
  const [turningOff, setTurningOff] = useState<'idle' | 'busy' | 'failed'>('idle');
  const codeTitle = useId();
  const codeFoot = useId();
  const device = codeDevice();
  // the demo has no address of its own
  const host = demo && !url ? 'ha.example.org' : signInHost(url);

  useEffect(() => {
    if (shown === 'setup') void begin(user.id);
    else { setCode(''); setOther(false); }
    if (shown !== 'off') setTurningOff('idle');
  }, [shown, begin, user.id]);
  // a wrong or outdated code is not worth correcting digit by digit
  useEffect(() => { if (problem === 'wrong' || problem === 'expired') setCode(''); }, [problem]);

  const ready = !!setup && !busy && code.length === TOTP_DIGITS;
  const turnOn = () => { if (ready) void confirm(code); };
  const turnOff = () => {
    setTurningOff('busy');
    void turnOffTwoFactor().then(close, () => setTurningOff('failed'));
  };

  const button = (text: string, onClick: () => void, kind = 'btn--primary', disabled = false) => (
    <button type="button" className={`btn ${kind}`} disabled={disabled} onClick={onClick}>{text}</button>
  );
  const note = (text: string, retry?: ReactNode) => (
    <p className="mfa-problem" role="alert">
      <AlertCircle size={15} strokeWidth={2} aria-hidden="true" />
      <span>{text}{retry}</span>
    </p>
  );
  const caption = t(device === 'desktop' ? 'twoFactor.scan' : 'twoFactor.scanApp');

  const ask = (
    <div className="mfa mfa--one">
      <Mark />
      <h3 className="mfa-head">{t('twoFactor.askHead')}</h3>
      <p className="mfa-text">{t('twoFactor.askText')}</p>
      <div className="mfa-list">
        <div className="mfa-row"><KeyRound {...ROW_ICON} /><span>{t(device === 'android' ? 'twoFactor.askWhereApp' : 'twoFactor.askWhere', { device: appleDevice() })}</span></div>
        <div className="mfa-row"><LogIn {...ROW_ICON} /><span>{t('twoFactor.askWhen')}</span></div>
      </div>
      <p className="mfa-foot">{t('twoFactor.askFoot')}</p>
    </div>
  );

  const steps = (
    <div className={`mfa ${device === 'desktop' ? 'mfa--two' : 'mfa--one'}`}>
      <section className="mfa-step">
        <h3 className="mfa-title">{t('twoFactor.step1')}</h3>
        {device === 'apple' ? (
          <>
            <div className="mfa-list">
              <a className="mfa-row mfa-row--accent" aria-disabled={!setup} href={setup ? applePasswordsLink(setup.secret, user.name, host) : undefined}>
                <KeyRound {...ROW_ICON} /><span>{t('twoFactor.save')}</span>
              </a>
              <button type="button" className="mfa-row" aria-haspopup="dialog" disabled={!setup} onClick={() => setOther(true)}>
                <span>{t('twoFactor.otherApp')}</span><ChevronRight size={16} className="mfa-row__chevron" aria-hidden="true" />
              </button>
            </div>
            {host && <p className="mfa-foot">{t('twoFactor.pick', { host })}</p>}
          </>
        ) : (
          <ScanList caption={caption} />
        )}
        {!setup && problem === 'unreachable' && note(t('twoFactor.unreachable'), <>
          {' '}<button type="button" className="mfa-retry" onClick={() => void begin(user.id)}>{t('twoFactor.retry')}</button>
        </>)}
        {problem === 'expired' && note(t('twoFactor.expired'))}
      </section>
      <section className="mfa-step">
        <h3 className="mfa-title" id={codeTitle}>{t('twoFactor.step2')}</h3>
        <CodeField value={code} onChange={setCode} onEnter={turnOn} invalid={problem === 'wrong'} labelledBy={codeTitle} describedBy={codeFoot} />
        {problem === 'wrong' && note(t('twoFactor.wrong'))}
        {setup && problem === 'unreachable' && note(t('twoFactor.unreachable'))}
        <p className="mfa-foot" id={codeFoot}>{t(device === 'android' ? 'twoFactor.codeFootApp' : 'twoFactor.codeFoot')}</p>
      </section>
      {/* inside this window it is a page of it (docs/glas/PLAN-ETAPPE-3.md K48) */}
      <Modal open={other} onClose={() => setOther(false)} title={t('twoFactor.otherApp')} icon={<ShieldCheck size={18} />}>
        <div className="mfa mfa--one"><ScanList caption={t('twoFactor.scanApp')} /></div>
      </Modal>
    </div>
  );

  const done = (
    <div className="mfa mfa--one" role="status">
      <Mark done />
      <h3 className="mfa-head">{t('twoFactor.doneHead')}</h3>
      <p className="mfa-text">{t(device === 'android' ? 'twoFactor.doneTextApp' : 'twoFactor.doneText', { device: appleDevice() })}</p>
    </div>
  );

  const phase = shown === 'setup' || shown === 'done' ? shown : 'ask';
  const title = { ask: 'twoFactor.askTitle', setup: 'twoFactor.setUp', done: 'twoFactor.doneTitle' } as const;

  return (
    <>
      <Modal
        open={shown === 'ask' || shown === 'setup' || shown === 'done'}
        onClose={close}
        title={t(title[phase])}
        icon={<ShieldCheck size={18} />}
        contentKey={phase}
        className={`mfa-panel${phase === 'setup' && device === 'desktop' ? ' modal-panel--wide' : ''}`}
        footer={(
          <div className="mfa-actions">
            {phase === 'ask' && <>
              {button(t('twoFactor.setUp'), () => open('setup'))}
              {button(t('twoFactor.later'), close, 'btn--secondary')}
            </>}
            {phase === 'setup' && button(t('twoFactor.turnOn'), turnOn, 'btn--primary', !ready)}
            {phase === 'done' && button(t('twoFactor.finish'), close)}
          </div>
        )}
      >
        {phase === 'ask' ? ask : phase === 'setup' ? steps : done}
      </Modal>

      <Modal
        open={shown === 'off'}
        onClose={close}
        title={t('twoFactor.offTitle')}
        icon={<ShieldCheck size={18} strokeWidth={1.75} />}
        footer={(
          <div className="lock-confirm__actions">
            {button(t('globalSettings.cancel'), close, 'btn--secondary')}
            {button(t('twoFactor.turnOff'), turnOff, 'btn--danger', turningOff === 'busy')}
          </div>
        )}
      >
        <p className="g-set-ask">{t('twoFactor.offBody')}</p>
        {turningOff === 'failed' && note(t('twoFactor.unreachable'))}
      </Modal>
    </>
  );
}
