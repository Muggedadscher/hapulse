/**
 * [fork] The page "Haustür" — the front-door controller (ESPHome, repo Muggedadscher/tuercontroller; plan
 * docs/hapulse-seite/plan.md there): the doorbell camera's picture, the state with the one orange button "Öffnen",
 * the activity, the light, and for admins the bell sound and the technology. A fixed layout like the pool page; two
 * columns from 1100 px. Fingers and guests follow in a second step.
 * The page and its menu entry exist only where Home Assistant has such a controller (`useDoorController`).
 */

import React, { useEffect, useState } from 'react';
import { useNavigate } from 'react-router';
import { useShallow } from 'zustand/react/shallow';
import {
  BellRing, Check, ChevronRight, Cpu, DoorClosed, Fingerprint, History, LockOpen, Moon, Music, RotateCcw, Sun, SunDim,
} from 'lucide-react';
import { doorBuzzLeft, doorLastOpened, doorLockout, doorLockState, doorRights } from '@hapulse/core';
import type { DoorActivityFilter, DoorController } from '@hapulse/core';
import { doorActivityMatches } from '@hapulse/core';
import { Card } from '../components/ui/Card';
import { EmptyState } from '../components/ui/EmptyState';
import { Modal } from '../components/ui/Modal';
import { PageHeaderActions } from '../components/ui/PageHeaderActions';
import { Segment } from '../components/glas/Segment';
import { TafelGrid, TafelHead } from '../components/glas/tafel/Tafel';
import type { TafelTone } from '../components/glas/tafel/Tafel';
import { useLockAction } from '../components/security/LockConfirm';
import { useEntityStore } from '../stores/entityStore';
import { useConnectionStore } from '../stores/connectionStore';
import { useDeviceStore } from '../stores/deviceStore';
import { useLocale, useT } from '../i18n/useT';
import { useDoorbells } from '../doorbell/useDoorbells';
import { DoorbellLive } from '../doorbell/DoorbellLive';
import { nvrUsable, useNvrConfig } from '../nvr/config';
import { useDoorController, useDoorSource, useDoorStem } from '../door/useDoor';
import { useDoorActivity } from '../door/useDoorActivity';
import { DoorActivityList } from '../door/DoorActivityList';
import {
  DoorLogSetupError, findDoorLogAutomation, openDoor, resetLockout, restartDoorController, setDoorBrightness, setUpDoorLog,
} from '../door/doorActions';
import type { DoorLogSetupProblem } from '../door/doorActions';
import './Page.css';
import './Door.css';

const ICON = { size: 16, strokeWidth: 1.75 } as const;
/** Rows of the activity on the page; "Details" shows all of the last 10 days. */
const ACTIVITY_ROWS = 5;

function useNow(everyMs: number, on: boolean): number {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    if (!on) return;
    setNow(Date.now());
    const id = setInterval(() => setNow(Date.now()), everyMs);
    return () => clearInterval(id);
  }, [everyMs, on]);
  return now;
}

function SectionTitle({ icon, title, action }: { icon: React.ReactNode; title: string; action?: React.ReactNode }) {
  return (
    <div className="door-section__head">
      <h2 className="door-section__title">
        <span className="door-section__icon" aria-hidden="true">{icon}</span>
        {title}
      </h2>
      {action}
    </div>
  );
}

function Row({ icon, label, sub, value, onClick, danger, children }: {
  icon: React.ReactNode;
  label: string;
  sub?: string | undefined;
  value?: string | undefined;
  onClick?: (() => void) | undefined;
  danger?: boolean;
  children?: React.ReactNode;
}) {
  const body = (
    <>
      <span className="door-row__icon" aria-hidden="true">{icon}</span>
      <span className="door-row__text">
        <span className="door-row__label">{label}</span>
        {sub && <span className="door-row__sub">{sub}</span>}
      </span>
      {value && <span className="door-row__value">{value}</span>}
      {children}
      {onClick && !danger && <ChevronRight className="door-row__chev" size={16} strokeWidth={1.75} aria-hidden="true" />}
    </>
  );
  return onClick ? (
    <button type="button" className={`door-row door-row--button${danger ? ' door-row--danger' : ''}`} onClick={onClick}>{body}</button>
  ) : (
    <div className="door-row">{body}</div>
  );
}

// ---------------------------------------------------------------------------
// Head: picture, state, "Öffnen"
// ---------------------------------------------------------------------------

function DoorHead({ c, stem, cameraId }: { c: DoorController; stem: string | null; cameraId: string | null }) {
  const t = useT();
  const locale = useLocale();
  const cfg = useNvrConfig();
  const wall = useDeviceStore((s) => s.wallDisplay);
  const source = useDoorSource();
  const lockAction = useLockAction();
  const { lock, lastOpened, lockout, lockoutUntil } = useEntityStore(useShallow((s) => ({
    lock: s.entities[c.lock],
    lastOpened: s.entities[c.lastOpened],
    lockout: c.lockout ? s.entities[c.lockout] : undefined,
    lockoutUntil: c.lockoutUntil ? s.entities[c.lockoutUntil] : undefined,
  })));
  const state = doorLockState(lock);
  const now = useNow(1_000, state === 'buzzing');
  const buzzLeft = doorBuzzLeft(lock, now);
  const lockoutState = doorLockout(lockout, lockoutUntil);
  const who = doorLastOpened(lastOpened);
  const [opened, setOpened] = useState(false);
  const [busy, setBusy] = useState(false);
  // "Geöffnet ✓" until the buzzer stopped (or 15 s without the lock ever reporting it)
  useEffect(() => {
    if (!opened) return;
    if (state === 'locked' && !busy) {
      const id = setTimeout(() => setOpened(false), 15_000);
      return () => clearTimeout(id);
    }
  }, [opened, state, busy]);
  const [wasBuzzing, setWasBuzzing] = useState(false);
  useEffect(() => {
    if (state === 'buzzing') setWasBuzzing(true);
    else if (wasBuzzing) {
      setWasBuzzing(false);
      setOpened(false);
    }
  }, [state, wasBuzzing]);

  const timeFmt = new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' });
  const tone: TafelTone = state === 'locked' ? 'ok' : state === 'buzzing' ? 'danger' : 'warn';
  const title = state === 'locked'
    ? t('door.state.locked')
    : state === 'buzzing'
      ? t('door.state.buzzing', { s: buzzLeft })
      : state === 'offline' ? t('door.state.offline') : t('door.state.unknown');
  const lastAt = lastOpened ? Date.parse(lastOpened.last_changed) : NaN;
  const kicker = who
    ? t('door.lastOpened', { time: Number.isFinite(lastAt) ? timeFmt.format(lastAt) : '', name: who })
    : undefined;

  const open = () => {
    if (state === 'offline') return;
    lockAction.request('open', lock ? [lock] : [], {
      title: t('doorbell.openDoor'),
      question: t('doorbell.openQuestion', { name: c.name }),
      confirm: t('doorbell.openDoor'),
      perform: async () => {
        setBusy(true);
        try {
          await openDoor(c, stem, source);
        } finally {
          setBusy(false);
        }
      },
      onDone: () => setOpened(true),
    });
  };

  const fingerCell = {
    key: 'finger',
    icon: <Fingerprint size={15} strokeWidth={1.75} />,
    label: t('door.finger'),
    value: lockoutState.locked
      ? lockoutState.until ? t('door.lockedUntil', { time: timeFmt.format(lockoutState.until) }) : t('door.locked')
      : t('door.ready'),
    tone: (lockoutState.locked ? 'warn' : 'none') as TafelTone,
  };

  return (
    <Card className="g-tafel door-head">
      {cameraId && nvrUsable(cfg) && (
        <div className="door-head__picture">
          <DoorbellLive client={cfg.client} cameraId={cameraId} name={c.name} autoLive={wall} />
        </div>
      )}
      <TafelHead icon={<DoorClosed size={28} strokeWidth={1.75} />} tone={tone} kicker={kicker} title={title} />
      {c.lockout && <TafelGrid items={[fingerCell]} kind="text" max={2} />}
      <div className="door-head__actions">
        <button
          type="button"
          className="btn btn--primary door-head__open"
          onClick={open}
          disabled={state === 'offline' || busy || (opened && state !== 'locked')}
          data-door-open={opened ? 'done' : 'ready'}
        >
          {opened ? <Check size={18} strokeWidth={2} /> : <LockOpen size={18} strokeWidth={1.75} />}
          {opened ? t('doorbell.opened') : t('doorbell.openDoor')}
        </button>
        {lockoutState.locked && stem && (
          <button type="button" className="btn btn--secondary door-head__reset" onClick={() => void resetLockout(stem)}>
            {t('door.resetLockout')}
          </button>
        )}
      </div>
      {lockAction.dialog}
    </Card>
  );
}

// ---------------------------------------------------------------------------
// Activity
// ---------------------------------------------------------------------------

function DoorActivityCard({ c, doorbellId, cameraId }: { c: DoorController; doorbellId: string | null; cameraId: string | null }) {
  const t = useT();
  const { rows, fromAutomation, loaded } = useDoorActivity(c, doorbellId);
  const [all, setAll] = useState(false);
  const [filter, setFilter] = useState<DoorActivityFilter>('all');
  const shown = rows.filter((r) => doorActivityMatches(r, filter));
  return (
    <section className="door-section" data-door-section="activity">
      <SectionTitle
        icon={<History {...ICON} />}
        title={t('door.activity')}
        action={rows.length > ACTIVITY_ROWS ? (
          <button type="button" className="door-section__more" onClick={() => setAll(true)}>
            {t('door.details')}
            <ChevronRight size={14} strokeWidth={2} aria-hidden="true" />
          </button>
        ) : undefined}
      />
      <Card className="door-card">
        {rows.length === 0 ? (
          <p className="door-card__empty">{loaded ? t('door.activityEmpty') : t('door.loading')}</p>
        ) : (
          <DoorActivityList rows={rows} cameraId={cameraId} limit={ACTIVITY_ROWS} />
        )}
      </Card>
      {!fromAutomation && loaded && <p className="door-section__foot">{t('door.activityOnlyOpenings')}</p>}
      <Modal open={all} onClose={() => setAll(false)} title={t('door.activity')} subtitle={c.name} icon={<History size={18} strokeWidth={1.75} />}>
        <Segment<DoorActivityFilter>
          className="door-act__filter"
          label={t('door.activity')}
          value={filter}
          onChange={setFilter}
          options={[
            { value: 'all', label: t('door.filter.all') },
            { value: 'opened', label: t('door.filter.opened') },
            { value: 'rings', label: t('door.filter.rings') },
          ]}
        />
        {shown.length === 0
          ? <p className="door-card__empty">{t('door.activityEmpty')}</p>
          : <DoorActivityList rows={shown} cameraId={cameraId} />}
        <p className="door-section__foot">{t('door.activityFoot')}</p>
      </Modal>
    </section>
  );
}

// ---------------------------------------------------------------------------
// Light
// ---------------------------------------------------------------------------

function DoorLightCard({ c }: { c: DoorController }) {
  const t = useT();
  const entity = useEntityStore((s) => (c.brightness ? s.entities[c.brightness] : undefined));
  const value = entity ? Number(entity.state) : NaN;
  const min = Number(entity?.attributes['min'] ?? 10);
  const max = Number(entity?.attributes['max'] ?? 100);
  const step = Number(entity?.attributes['step'] ?? 5);
  const [v, setV] = useState(value);
  const [held, setHeld] = useState(false);
  useEffect(() => {
    if (!held) setV(value);
  }, [value, held]);
  if (!c.brightness || !entity || !Number.isFinite(value)) return null;
  const commit = () => {
    setHeld(false);
    if (v !== value) void setDoorBrightness(c.brightness!, v);
  };
  const pct = ((v - min) / (max - min)) * 100;
  const label = t('door.lightDark');
  return (
    <section className="door-section" data-door-section="light">
      <SectionTitle icon={<Sun {...ICON} />} title={t('door.light')} />
      <Card className="door-card">
        <Row icon={<Moon {...ICON} />} label={label} value={`${Math.round(v)} %`} />
        <div className="door-light">
          <SunDim className="door-light__icon" size={18} strokeWidth={1.75} aria-hidden="true" />
          <input
            type="range"
            className="slider doorbell-volume__slider door-light__slider"
            min={min}
            max={max}
            step={step}
            value={v}
            aria-label={label}
            onChange={(e) => {
              setHeld(true);
              setV(Number(e.target.value));
            }}
            onPointerUp={commit}
            onKeyUp={commit}
            onBlur={() => held && commit()}
            style={{ '--progress-pct': `${pct}%` } as React.CSSProperties}
          />
          <Sun className="door-light__icon" size={18} strokeWidth={1.75} aria-hidden="true" />
        </div>
      </Card>
      <p className="door-section__foot">{t('door.lightFoot')}</p>
    </section>
  );
}

// ---------------------------------------------------------------------------
// Admins: bell sound and technology
// ---------------------------------------------------------------------------

function formatUptime(seconds: number, locale: string): string {
  const days = Math.floor(seconds / 86_400);
  const hours = Math.floor((seconds % 86_400) / 3600);
  const nf = (n: number, unit: 'day' | 'hour') => new Intl.NumberFormat(locale, { style: 'unit', unit, unitDisplay: 'long' }).format(n);
  return days > 0 ? `${nf(days, 'day')}, ${nf(hours, 'hour')}` : nf(hours, 'hour');
}

function DoorAdmin({ c, stem }: { c: DoorController; stem: string | null }) {
  const t = useT();
  const locale = useLocale();
  const navigate = useNavigate();
  const { lock, lockout, fingers, uptime, ip, logAutomation } = useEntityStore(useShallow((s) => ({
    lock: s.entities[c.lock],
    lockout: c.lockout ? s.entities[c.lockout] : undefined,
    fingers: c.fingerCount ? s.entities[c.fingerCount] : undefined,
    uptime: c.uptime ? s.entities[c.uptime] : undefined,
    ip: c.ip ? s.entities[c.ip] : undefined,
    logAutomation: stem ? findDoorLogAutomation(s.entities, stem) : undefined,
  })));
  const [confirmRestart, setConfirmRestart] = useState(false);
  const [setup, setSetup] = useState<'idle' | 'busy' | 'done' | DoorLogSetupProblem>('idle');
  const online = !!lock && lock.state !== 'unavailable';
  const up = uptime ? Number(uptime.state) : NaN;

  const runSetup = async () => {
    if (!stem) return;
    setSetup('busy');
    try {
      await setUpDoorLog(c, stem);
      setSetup('done');
    } catch (err) {
      setSetup(err instanceof DoorLogSetupError ? err.problem : 'invalid');
    }
  };
  const setupText = setup === 'cors' ? `${t('heatingSetup.problem.cors')} ${window.location.origin}`
    : setup === 'denied' ? t('door.tech.logDenied')
      : setup === 'invalid' || setup === 'offline' ? t('door.tech.logFailed') : undefined;

  return (
    <>
      <section className="door-section" data-door-section="bell">
        <SectionTitle icon={<BellRing {...ICON} />} title={t('door.bell')} />
        <Card className="door-card">
          <Row icon={<Music {...ICON} />} label={t('door.bellSound')} onClick={() => void navigate('/settings')} />
        </Card>
      </section>
      <section className="door-section" data-door-section="tech">
        <SectionTitle icon={<Cpu {...ICON} />} title={t('door.tech')} />
        <Card className="door-card">
          <Row
            icon={<Cpu {...ICON} />}
            label={t('door.tech.controller')}
            value={online ? (ip?.state && ip.state !== 'unknown' ? ip.state : t('door.tech.connected')) : t('door.state.offline')}
          />
          {c.lockout && (
            <Row icon={<Fingerprint {...ICON} />} label={t('door.tech.sensor')} value={lockout?.state === 'on' ? t('door.locked') : t('door.ready')} />
          )}
          {fingers && Number.isFinite(Number(fingers.state)) && (
            <Row icon={<Fingerprint {...ICON} />} label={t('door.tech.fingers')} value={new Intl.NumberFormat(locale).format(Number(fingers.state))} />
          )}
          {Number.isFinite(up) && <Row icon={<History {...ICON} />} label={t('door.tech.uptime')} value={formatUptime(up, locale)} />}
          {stem && (
            <Row
              icon={<History {...ICON} />}
              label={t('door.tech.log')}
              sub={logAutomation ? undefined : setupText ?? t('door.tech.logHint')}
              value={logAutomation || setup === 'done' ? t('door.tech.logOn') : undefined}
            >
              {!logAutomation && setup !== 'done' && (
                <button type="button" className="btn btn--secondary door-row__btn" disabled={setup === 'busy'} onClick={() => void runSetup()}>
                  {t('door.tech.logSetUp')}
                </button>
              )}
            </Row>
          )}
          {c.restart && (
            <Row icon={<RotateCcw {...ICON} />} label={t('door.tech.restart')} danger onClick={() => setConfirmRestart(true)} />
          )}
        </Card>
        <p className="door-section__foot">{t('door.adminFoot')}</p>
      </section>
      <Modal
        open={confirmRestart}
        onClose={() => setConfirmRestart(false)}
        title={t('door.tech.restart')}
        icon={<RotateCcw size={18} strokeWidth={1.75} />}
        footer={
          <div className="g-confirm__actions">
            <button type="button" className="btn btn--secondary" onClick={() => setConfirmRestart(false)}>
              {t('glas.sheet.cancel')}
            </button>
            <button
              type="button"
              className="btn btn--danger"
              onClick={() => {
                setConfirmRestart(false);
                if (c.restart) void restartDoorController(c.restart);
              }}
            >
              {t('door.tech.restartAction')}
            </button>
          </div>
        }
      >
        <p className="g-confirm__text">{t('door.tech.restartQuestion')}</p>
      </Modal>
    </>
  );
}

// ---------------------------------------------------------------------------
// Page
// ---------------------------------------------------------------------------

export function Door() {
  const t = useT();
  const c = useDoorController();
  const stem = useDoorStem(c);
  const user = useConnectionStore((s) => s.currentUser);
  const rights = doorRights(user);
  const doorbells = useDoorbells();
  // the doorbell the admin gave this door's lock (Einstellungen → Klingel), else the only one
  const doorbell = (c ? doorbells.find((d) => d.lockEntity === c.lock) : undefined) ?? (doorbells.length === 1 ? doorbells[0] : undefined);
  const cfg = useNvrConfig();
  const cameraId = doorbell?.cameraId && nvrUsable(cfg) ? doorbell.cameraId : null;

  return (
    <div className="page door-page stagger-rise">
      <div className="page__header-row">
        <h1 className="page__title">{c?.name || t('door.title')}</h1>
        <PageHeaderActions />
      </div>
      {!c ? (
        <EmptyState icon={<DoorClosed size={28} strokeWidth={1.75} />} title={t('door.none.title')} description={t('door.none.desc')} />
      ) : (
        <div className="door-layout">
          <div className="door-layout__col">
            <DoorHead c={c} stem={stem} cameraId={cameraId} />
            {rights.activity && <DoorActivityCard c={c} doorbellId={doorbell?.id ?? null} cameraId={cameraId} />}
          </div>
          <div className="door-layout__col">
            {rights.light && <DoorLightCard c={c} />}
            {rights.admin && <DoorAdmin c={c} stem={stem} />}
          </div>
        </div>
      )}
    </div>
  );
}
