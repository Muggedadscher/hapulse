/**
 * [fork] The page "Haustür" below "Sicherheit" (`/security/door`; draft 3, approved 2026-12-23) — the front-door
 * controller (ESPHome, repo Muggedadscher/tuercontroller; plan docs/hapulse-seite/plan.md there): the door camera's
 * picture, the state with the one orange button "Öffnen", the activity, the fingers and guests, the light, and for
 * admins the bell sound and the technology. The settings' building blocks carry the lists.
 * The way here (DoorRow on "Sicherheit") exists only where Home Assistant has such a controller (`useDoorController`).
 * Looks: styles/glas/door.css.
 */

import { useEffect, useState } from 'react';
import type { CSSProperties, ReactNode } from 'react';
import { useLocation, useNavigate } from 'react-router';
import { useShallow } from 'zustand/react/shallow';
import {
  Bell, Check, ChevronLeft, ChevronRight, CircleAlert, Clock, Cpu, DoorClosed, DoorOpen, Fingerprint, History, Lightbulb, Lock, LockOpen,
  Moon, Music, Package, RotateCcw, ShieldCheck, Sun, SunDim, WifiOff, Zap,
} from 'lucide-react';
import {
  doorActivityMatches, doorBuzzLeft, doorBuzzTime, doorContactState, doorHealth, doorLockout, doorLockState, doorNewestOpening,
  doorPersonName, doorRights, formatNumber, isDoorContact, splitDoorSource,
} from '@hapulse/core';
import type { DoorActivityFilter, DoorbellConfig, DoorController, HassEntity } from '@hapulse/core';
import { Card } from '../components/ui/Card';
import { EmptyState } from '../components/ui/EmptyState';
import { Modal } from '../components/ui/Modal';
import { Segment } from '../components/glas/Segment';
import { TafelGrid, TafelHead } from '../components/glas/tafel/Tafel';
import type { TafelFigure, TafelTone } from '../components/glas/tafel/Tafel';
import { SettingsGroup, SettingsTitle } from '../components/settings/parts';
import { openSettingsFrom } from '../components/settings/SettingsLink';
import { useEntityStore } from '../stores/entityStore';
import { useConnectionStore } from '../stores/connectionStore';
import { useSettingsStore } from '../stores/settingsStore';
import { useDeviceStore } from '../stores/deviceStore';
import { useLocale, useT } from '../i18n/useT';
import { useDoorbells } from '../doorbell/useDoorbells';
import { DoorbellLive } from '../doorbell/DoorbellLive';
import { nvrUsable, useNvrConfig } from '../nvr/config';
import { useCameraTalks } from '../nvr/store';
import { useToastStore } from '../stores/toastStore';
import type { TKey } from '../i18n/useT';
import { useDoorContact, useDoorContactId, useDoorController, useDoorStem, usePersonNames } from '../door/useDoor';
import { keepOverview } from '../lib/lastOverview';
import { useNow } from '../lib/useNow';
import { useDoorActivity } from '../door/useDoorActivity';
import type { DoorActivity } from '../door/useDoorActivity';
import { useDoorOpen } from '../door/useDoorOpen';
import { DoorActivityList } from '../door/DoorActivityList';
import { DoorPeople } from '../door/DoorPeople';
import { DOOR_PATH, leaveDoorPage } from '../door/doorNav';
import { doorStateKey, doorWhen } from '../door/doorText';
import {
  DoorLogSetupError, findDoorLogAutomation, resetLockout, restartDoorController, setDoorBrightness, setUpDoorLog, switchOnDoorLog,
} from '../door/doorActions';
import type { DoorLogSetupProblem } from '../door/doorActions';
import { GreyRows, Loading } from '../components/glas/Grey';
import { waits } from '../components/glas/waits';
import './Page.css';
import './Settings.css';

const ROW = { size: 22, strokeWidth: 1.75 } as const;
const TITLE = { size: 18, strokeWidth: 2 } as const;
const CELL = { size: 15, strokeWidth: 2 } as const;
const HEAD = { size: 28, strokeWidth: 1.75 } as const;
/** Rows of the activity on the page; "Alle" shows all of the last 10 days. */
const ACTIVITY_ROWS = 5;
/** why talking to the door did not begin; anything else: it does not work right now */
const TALK_TOAST: Record<string, TKey> = { denied: 'nvr.talk.micOffWeb', insecure: 'nvr.talk.needsHttps' };
/** Circumference of the countdown around the head's symbol (r = 30). */
const RING = 2 * Math.PI * 30;

/** A row like the settings' (GLAS-DESIGN §7.30): symbol, name, value; with `onClick` a button that leads on. */
function Row({ icon, label, sub, value, warn, onClick, tone }: {
  icon: ReactNode;
  label: string;
  sub?: string | undefined;
  value?: string | undefined;
  /** the value (and its symbol) report a fault */
  warn?: boolean | undefined;
  onClick?: (() => void) | undefined;
  /** the row acts instead of leading somewhere */
  tone?: 'action' | 'danger' | undefined;
}) {
  const body = (
    <>
      <span className={`g-set-row__icon${warn ? ' g-door-warn' : ''}`} aria-hidden="true">{icon}</span>
      <span className="g-set-row__label">
        {label}
        {sub && <span className="g-set-row__sub">{sub}</span>}
      </span>
      {value && <span className={`g-set-row__value${warn ? ' g-door-warn' : ''}`}>{value}</span>}
      {onClick && !tone && <ChevronRight className="g-set-row__chevron" size={18} strokeWidth={2} aria-hidden="true" />}
    </>
  );
  const cls = `g-set-row${tone ? ` g-set-row--${tone}` : ''}`;
  return onClick ? <button type="button" className={cls} onClick={onClick}>{body}</button> : <div className={cls}>{body}</div>;
}

// ---------------------------------------------------------------------------
// Head: picture, state, "Öffnen"
// ---------------------------------------------------------------------------

function DoorHero({ c, stem, cameraId, activity }: {
  c: DoorController;
  stem: string | null;
  cameraId: string | null;
  activity: DoorActivity;
}) {
  const t = useT();
  const locale = useLocale();
  const cfg = useNvrConfig();
  const wall = useDeviceStore((s) => s.wallDisplay);
  const names = usePersonNames();
  const { lock, lastOpened, lockout, lockoutUntil, health } = useEntityStore(useShallow((s) => ({
    lock: s.entities[c.lock],
    lastOpened: s.entities[c.lastOpened],
    lockout: c.lockout ? s.entities[c.lockout] : undefined,
    lockoutUntil: c.lockoutUntil ? s.entities[c.lockoutUntil] : undefined,
    health: c.health ? s.entities[c.health] : undefined,
  })));
  const talks = useCameraTalks(cameraId);
  const { state, canOpen, contact, mine, open, dialog } = useDoorOpen(c, lock);
  const buzzing = state === 'buzzing';
  const offline = state === 'offline';
  const now = useNow(500, buzzing);
  const buzzTime = doorBuzzTime(contact);
  const left = doorBuzzLeft(lock, now, buzzTime);
  const door = doorContactState(contact);
  const locked = doorLockout(lockout, lockoutUntil);
  const sensorDown = offline || doorHealth(health).sensor;

  const personOf = (source: string | undefined): string | null => {
    const { name } = splitDoorSource(source ?? '');
    return name ? doorPersonName(name, names) : null;
  };
  const changed = lock ? Date.parse(lock.last_changed) : NaN;
  const newest = doorNewestOpening(activity.rows);
  // a line above the state that comes a moment later must not push the rest down
  let kicker: ReactNode = activity.loaded ? undefined : <span {...waits(true)}>{t('door.lastOpenedAt', { time: '08:08' })}</span>;
  if (buzzing && Number.isFinite(changed)) {
    const time = doorWhen(changed, now, locale);
    // "Zuletzt geöffnet" of this opening, not of the one before
    const fresh = lastOpened && Math.abs(Date.parse(lastOpened.last_updated) - changed) < 5_000 ? personOf(lastOpened.state) : null;
    kicker = mine ? t('door.openedByYou', { time }) : fresh ? t('door.openedByName', { name: fresh, time }) : t('door.openedAt', { time });
  } else if (offline) {
    kicker = Number.isFinite(changed) ? t('door.lastSeen', { time: doorWhen(changed, Date.now(), locale) }) : undefined;
  } else if (state === 'open' && contact) {
    const since = Date.parse(contact.last_changed);
    const time = doorWhen(since, Date.now(), locale);
    // who opened just before the door moved
    const by = newest && since - newest.at > -5_000 && since - newest.at < 60_000 ? personOf(newest.person) : null;
    kicker = !Number.isFinite(since) ? undefined : by ? t('door.sinceBy', { time, name: by }) : t('door.since', { time });
  } else if (newest) {
    const time = doorWhen(newest.at, Date.now(), locale);
    const name = personOf(newest.person);
    kicker = name ? t('door.lastOpened', { time, name }) : t('door.lastOpenedAt', { time });
  }

  const cells: TafelFigure[] = door
    ? [{
        key: 'contact',
        icon: door === 'open' ? <DoorOpen {...CELL} /> : <DoorClosed {...CELL} />,
        label: t('door.contact'),
        value: t(door === 'open' ? 'door.contactOpen' : door === 'closed' ? 'door.contactClosed' : 'door.state.offline'),
        tone: door === 'closed' ? 'none' : 'warn',
      }]
    : [];
  if (buzzing) {
    cells.push({ key: 'buzz', icon: <Clock {...CELL} />, label: t('door.buzzer'), value: left > 0 ? t('door.buzzLeft', { s: left }) : t('door.buzzOn') });
  } else if (c.lockout) {
    cells.push({
      key: 'finger',
      icon: <Fingerprint {...CELL} />,
      label: t('door.finger'),
      value: sensorDown ? t('door.state.offline') : locked.locked ? t('door.locked') : t('door.ready'),
      tone: sensorDown || locked.locked ? 'warn' : 'none',
    });
  }
  const tone: TafelTone = state === 'locked' ? 'ok' : buzzing ? 'danger' : 'warn';
  const done = buzzing || mine;

  return (
    <Card className={`g-tafel g-door-hero${cameraId ? '' : ' g-door-hero--nocam'}`} data-door-state={state}>
      {cameraId && nvrUsable(cfg) && (
        <div className="g-door-hero__pic">
          <DoorbellLive client={cfg.client} cameraId={cameraId} name={c.name} autoLive={wall} stamp mic={talks} onTalkFail={(why) => useToastStore.getState().push(TALK_TOAST[why] ?? 'nvr.talk.failed')} />
        </div>
      )}
      <div className="g-door-hero__body">
        <div className="g-door-hero__head">
          <TafelHead
            icon={offline ? <WifiOff {...HEAD} /> : buzzing ? <LockOpen {...HEAD} /> : state === 'open' ? <DoorOpen {...HEAD} /> : <Lock {...HEAD} />}
            tone={tone}
            kicker={kicker}
            title={t(doorStateKey(state))}
          />
          {buzzing && left > 0 && (
            <svg className="g-door-ring" viewBox="0 0 64 64" aria-hidden="true">
              <circle cx="32" cy="32" r="30" />
              <circle cx="32" cy="32" r="30" strokeDasharray={`${(left / buzzTime) * RING} ${RING}`} transform="rotate(-90 32 32)" />
            </svg>
          )}
        </div>
        {cells.length > 0 && <TafelGrid items={cells} kind="text" min={140} max={2} />}
        <div className="g-door-hero__actions">
          <button
            type="button"
            className={`g-door-btn ${done ? 'g-door-btn--plain' : 'g-door-btn--main'}`}
            aria-disabled={done || undefined}
            disabled={!done && !canOpen}
            onClick={done ? undefined : open}
            data-door-open={done ? 'done' : 'ready'}
          >
            {done
              ? <Check className="g-door-ok" size={18} strokeWidth={2.4} aria-hidden="true" />
              : <LockOpen size={18} strokeWidth={2.2} aria-hidden="true" />}
            {done ? t('doorbell.opened') : t('doorbell.openDoor')}
          </button>
          {locked.locked && stem && !offline && (
            <button type="button" className="g-door-btn g-door-btn--plain" onClick={() => void resetLockout(stem)}>{t('door.resetLockout')}</button>
          )}
        </div>
        {locked.locked && !offline && (
          <p className="g-door-hero__note">
            {locked.until ? t('door.lockoutNote', { time: doorWhen(locked.until, Date.now(), locale) }) : t('door.lockoutNoteNow')}
          </p>
        )}
        {offline && <p className="g-door-hero__note">{t('door.offlineNote')}</p>}
      </div>
      {dialog}
    </Card>
  );
}

// ---------------------------------------------------------------------------
// Activity
// ---------------------------------------------------------------------------

function DoorActivityGroup({ c, stem, activity, doorbell, cameraId }: {
  c: DoorController;
  stem: string | null;
  activity: DoorActivity;
  doorbell: DoorbellConfig | undefined;
  cameraId: string | null;
}) {
  const t = useT();
  const { rows, fromAutomation, loaded } = activity;
  // names and wrong fingers come only while the automation is on; without its name (`stem`) the lines tell
  const named = useEntityStore((s) => (stem ? findDoorLogAutomation(s.entities, stem)?.state === 'on' : fromAutomation));
  const [all, setAll] = useState(false);
  const [filter, setFilter] = useState<DoorActivityFilter>('all');
  const shown = rows.filter((r) => doorActivityMatches(r, filter));
  return (
    <section className="settings-page__section g-set-group" data-door-section="activity">
      <div className="g-door-title">
        <SettingsTitle icon={<History {...TITLE} />}>{t('door.activity')}</SettingsTitle>
        {loaded && rows.length > 0 && (
          <button type="button" className="g-door-more" aria-label={`${t('door.activity')}: ${t('door.all')}`} onClick={() => setAll(true)}>
            {t('door.all')}
            <ChevronRight size={14} strokeWidth={2} aria-hidden="true" />
          </button>
        )}
      </div>
      <Card className="settings-card">
        {/* rings alone would read as if nobody had opened */}
        {!loaded
          ? <><Loading text={t('door.loading')} /><GreyRows count={ACTIVITY_ROWS} height={58} sub bare /></>
          : rows.length === 0
            ? <p className="g-door-none">{t('door.activityEmpty')}</p>
            : <DoorActivityList rows={rows} doorbell={doorbell} cameraId={cameraId} limit={ACTIVITY_ROWS} />}
      </Card>
      {!named && loaded && <p className="g-set-foot">{t('door.activityOnlyOpenings')}</p>}
      <Modal open={all} onClose={() => setAll(false)} title={t('door.activity')} subtitle={c.name} icon={<History size={18} strokeWidth={1.75} />}>
        <div className="g-door-w">
          <Segment<DoorActivityFilter>
            label={t('door.activity')}
            value={filter}
            onChange={setFilter}
            options={[
              { value: 'all', label: t('door.filter.all') },
              { value: 'opened', label: t('door.filter.opened') },
              { value: 'rings', label: t('door.filter.rings') },
            ]}
          />
          <Card className="settings-card">
            {shown.length === 0
              ? <p className="g-door-none">{t('door.activityEmpty')}</p>
              : <DoorActivityList rows={shown} doorbell={doorbell} cameraId={cameraId} />}
          </Card>
          <p className="g-set-foot">{t('door.activityFoot')}</p>
        </div>
      </Modal>
    </section>
  );
}

// ---------------------------------------------------------------------------
// Light
// ---------------------------------------------------------------------------

function DoorLight({ id }: { id: string }) {
  const t = useT();
  const locale = useLocale();
  const entity = useEntityStore((s) => s.entities[id]);
  const value = entity ? Number(entity.state) : NaN;
  const min = Number(entity?.attributes['min'] ?? 10);
  const max = Number(entity?.attributes['max'] ?? 100);
  const step = Number(entity?.attributes['step'] ?? 5);
  /** the slider's own value while it is moved and until Home Assistant reports it */
  const [moved, setMoved] = useState<number | null>(null);
  useEffect(() => setMoved(null), [value]);
  // unavailable with the controller: nothing to set
  if (!Number.isFinite(value)) return null;
  const v = moved ?? value;
  const commit = () => {
    if (moved === null || moved === value) return;
    setDoorBrightness(id, moved).catch((err: unknown) => {
      console.warn('[HAPulse] door: brightness failed:', err);
      setMoved(null);
    });
  };
  const label = t('door.lightDark');
  return (
    <SettingsGroup icon={<Lightbulb {...TITLE} />} title={t('door.light')} foot={t('door.lightFoot')}>
      <Row icon={<Moon {...ROW} />} label={label} value={`${formatNumber(Math.round(v), locale)} %`} />
      <div className="settings-card__row doorbell-volume g-door-slide">
        <SunDim className="doorbell-volume__icon" size={18} strokeWidth={1.75} aria-hidden="true" />
        <input
          type="range"
          className="slider doorbell-volume__slider"
          min={min}
          max={max}
          step={step}
          value={v}
          aria-label={label}
          aria-valuetext={`${Math.round(v)} %`}
          onChange={(e) => setMoved(Number(e.target.value))}
          onPointerUp={commit}
          onKeyUp={commit}
          onBlur={commit}
          style={{ '--progress-pct': `${((v - min) / (max - min)) * 100}%` } as CSSProperties}
        />
        <Sun className="doorbell-volume__icon" size={18} strokeWidth={1.75} aria-hidden="true" />
      </div>
    </SettingsGroup>
  );
}

// ---------------------------------------------------------------------------
// Admins: bell sound and technology
// ---------------------------------------------------------------------------

function DoorAdmin({ c, stem, hasBell }: { c: DoorController; stem: string | null; hasBell: boolean }) {
  const t = useT();
  const navigate = useNavigate();
  const [tech, setTech] = useState(false);
  const { lock, health } = useEntityStore(useShallow((s) => ({
    lock: s.entities[c.lock],
    health: c.health ? s.entities[c.health] : undefined,
  })));
  const online = doorLockState(lock) !== 'offline';
  const fault = !doorHealth(health).ok;
  return (
    <SettingsGroup icon={<ShieldCheck {...TITLE} />} title={t('door.admin')} foot={t('door.adminFoot')}>
      {hasBell && <Row icon={<Music {...ROW} />} label={t('door.bellSound')} onClick={() => openSettingsFrom(navigate, 'doorbell', DOOR_PATH)} />}
      <Row
        icon={online && !fault ? <Cpu {...ROW} /> : <CircleAlert {...ROW} />}
        label={t('door.tech')}
        value={!online ? t('door.state.offline') : fault ? t('door.tech.fault') : t('door.tech.ok')}
        warn={!online || fault}
        onClick={() => setTech(true)}
      />
      <DoorTech c={c} stem={stem} open={tech} onClose={() => setTech(false)} />
    </SettingsGroup>
  );
}

/** Which sensor is the door's contact: a list of Home Assistant's door sensors, with its battery beside it. */
function DoorContactRow({ c }: { c: DoorController }) {
  const t = useT();
  const locale = useLocale();
  const contact = useDoorContact(c);
  const chosen = useDoorContactId(c);
  const choices = useEntityStore(useShallow((s) => Object.values(s.entities).filter(isDoorContact)));
  const battery = useEntityStore((s) => {
    const device = contact && s.registries?.entities.find((e) => e.entity_id === contact.entity_id)?.device_id;
    if (!device) return null;
    const e = s.registries?.entities.find((r) => r.device_id === device && r.entity_id.startsWith('sensor.')
      && s.entities[r.entity_id]?.attributes['device_class'] === 'battery');
    const v = e ? Number.parseFloat(s.entities[e.entity_id]?.state ?? '') : NaN;
    return Number.isFinite(v) ? v : null;
  });
  if (!contact && choices.length === 0) return null;
  const nameOf = (e: HassEntity) => String(e.attributes['friendly_name'] ?? e.entity_id);
  const options = [...choices].sort((a, b) => nameOf(a).localeCompare(nameOf(b), locale));
  const own = contact?.entity_id ?? '';
  const offline = doorContactState(contact) === 'offline';
  const value = !contact ? t('door.tech.contactChoose')
    : offline ? t('door.state.offline')
      : battery !== null ? t('door.tech.contactBattery', { percent: `${formatNumber(Math.round(battery), locale)}\u00a0%` })
        : t('door.tech.connected');
  return (
    <label className="g-set-row g-door-pick">
      <span className={`g-set-row__icon${offline ? ' g-door-warn' : ''}`} aria-hidden="true"><DoorClosed {...ROW} /></span>
      <span className="g-set-row__label">{t('door.tech.contact')}</span>
      <span className={`g-set-row__value${offline ? ' g-door-warn' : ''}`}>{value}</span>
      <ChevronRight className="g-set-row__chevron" size={18} strokeWidth={2} aria-hidden="true" />
      <select
        value={own}
        aria-label={t('door.tech.contact')}
        onChange={(e) => {
          const { customization, updateCustomization } = useSettingsStore.getState();
          updateCustomization({ doorContacts: { ...customization.doorContacts, [c.deviceId]: e.target.value || null } });
        }}
      >
        <option value="">{t('door.tech.contactNone')}</option>
        {contact && !options.some((e) => e.entity_id === own) && <option value={own}>{nameOf(contact)}</option>}
        {/* chosen once, gone from Home Assistant: nothing to show but its id */}
        {!contact && chosen && <option value={chosen} disabled>{chosen}</option>}
        {options.map((e) => <option key={e.entity_id} value={e.entity_id}>{nameOf(e)}</option>)}
      </select>
    </label>
  );
}

function DoorTech({ c, stem, open, onClose }: { c: DoorController; stem: string | null; open: boolean; onClose: () => void }) {
  const t = useT();
  const { lock, lockout, health, logAutomation } = useEntityStore(useShallow((s) => ({
    lock: s.entities[c.lock],
    lockout: c.lockout ? s.entities[c.lockout] : undefined,
    health: c.health ? s.entities[c.health] : undefined,
    logAutomation: open && stem ? findDoorLogAutomation(s.entities, stem) : undefined,
  })));
  const [confirmRestart, setConfirmRestart] = useState(false);
  const [setup, setSetup] = useState<'idle' | 'busy' | 'done' | DoorLogSetupProblem>('idle');
  const online = doorLockState(lock) !== 'offline';
  const found = doorHealth(health);
  // switched off or broken ("unavailable") it writes nothing: offered again
  const logOn = logAutomation ? logAutomation.state === 'on' : setup === 'done';
  // ESPHome reports "2026.12.1" or "2026.12.1 (build time)"; the window shows the version only
  const firmware = c.firmware?.split(/\s+/)[0];

  const runSetup = async () => {
    if (!stem || setup === 'busy') return;
    setSetup('busy');
    try {
      if (logAutomation?.state === 'off') await switchOnDoorLog(logAutomation);
      else await setUpDoorLog(c, stem);
      setSetup('done');
    } catch (err) {
      setSetup(err instanceof DoorLogSetupError ? err.problem : 'invalid');
    }
  };
  const problem = setup === 'cors' ? `${t('heatingSetup.problem.cors')} ${window.location.origin}`
    : setup === 'denied' ? t('door.tech.logDenied')
      : setup === 'invalid' || setup === 'offline' ? t('door.tech.logFailed') : undefined;

  return (
    <Modal open={open} onClose={onClose} title={t('door.tech')} subtitle={c.name} icon={<Cpu size={18} strokeWidth={1.75} />}>
      <div className="g-door-w">
        <Card className="settings-card">
          <Row
            icon={<Cpu {...ROW} />}
            label={t('door.tech.controller')}
            value={online ? t('door.tech.connected') : t('door.state.offline')}
            warn={!online}
          />
          {online && c.lockout && (
            <Row
              icon={<Fingerprint {...ROW} />}
              label={t('door.finger')}
              value={found.sensor ? t('door.tech.noAnswer') : lockout?.state === 'on' ? t('door.locked') : t('door.ready')}
              warn={found.sensor || lockout?.state === 'on'}
            />
          )}
          {online && found.button && <Row icon={<Bell {...ROW} />} label={t('door.tech.button')} value={t('door.tech.buttonStuck')} warn />}
          {online && found.buzzer && <Row icon={<Zap {...ROW} />} label={t('door.buzzer')} value={t('door.tech.buzzerCut')} warn />}
          <DoorContactRow c={c} />
          {stem && (logOn
            ? <Row icon={<History {...ROW} />} label={t('door.tech.log')} value={t('door.tech.logOn')} />
            : (
              <button type="button" className="g-set-row" disabled={setup === 'busy'} onClick={() => void runSetup()}>
                <span className="g-set-row__icon" aria-hidden="true"><History {...ROW} /></span>
                <span className="g-set-row__label">
                  {t('door.tech.log')}
                  {problem && <span className="g-set-row__sub" role="alert">{problem}</span>}
                </span>
                <span className="g-set-row__value g-door-do">{t('door.tech.logSetUp')}</span>
              </button>
            ))}
          {firmware && <Row icon={<Package {...ROW} />} label={t('door.tech.firmware')} value={firmware} />}
        </Card>
        <p className="g-set-foot">{t('door.tech.contactFoot')}</p>
        {c.restart && online && (
          <>
            <Card className="settings-card">
              <Row icon={<RotateCcw {...ROW} />} label={t('door.tech.restart')} tone="danger" onClick={() => setConfirmRestart(true)} />
            </Card>
            <p className="g-set-foot">{t('door.tech.foot')}</p>
          </>
        )}
      </div>
      <Modal
        open={confirmRestart}
        onClose={() => setConfirmRestart(false)}
        title={t('door.tech.restartAction')}
        icon={<RotateCcw size={18} strokeWidth={1.75} />}
        footer={
          <div className="lock-confirm__actions">
            <button type="button" className="btn btn--secondary" onClick={() => setConfirmRestart(false)}>{t('glas.sheet.cancel')}</button>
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
        <div className="lock-confirm"><p className="lock-confirm__text">{t('door.tech.restartQuestion')}</p></div>
      </Modal>
    </Modal>
  );
}

// ---------------------------------------------------------------------------
// Page
// ---------------------------------------------------------------------------

function DoorBody({ c }: { c: DoorController }) {
  const stem = useDoorStem(c);
  const rights = doorRights(useConnectionStore((s) => s.currentUser));
  const doorbells = useDoorbells();
  // the doorbell the admin gave this door's lock (Einstellungen → Türklingel), else the only one
  const doorbell = doorbells.find((d) => d.lockEntity === c.lock) ?? (doorbells.length === 1 ? doorbells[0] : undefined);
  const cfg = useNvrConfig();
  const cameraId = doorbell?.cameraId && nvrUsable(cfg) ? doorbell.cameraId : null;
  const activity = useDoorActivity(c, stem, doorbell?.id ?? null, useDoorContactId(c));
  useEffect(() => keepOverview({ doorCamera: cameraId !== null }), [cameraId]);
  return (
    <>
      <DoorHero c={c} stem={stem} cameraId={cameraId} activity={activity} />
      <div className="g-door-cols">
        {rights.activity && (
          <div className="g-door-col">
            <DoorActivityGroup c={c} stem={stem} activity={activity} doorbell={doorbell} cameraId={cameraId} />
          </div>
        )}
        <div className="g-door-col g-door-col--people"><DoorPeople c={c} log={activity.fingers} /></div>
        <div className="g-door-col g-door-col--more">
          {rights.light && c.brightness && <DoorLight id={c.brightness} />}
          {rights.admin && <DoorAdmin c={c} stem={stem} hasBell={doorbells.length > 0} />}
        </div>
      </div>
    </>
  );
}

export function Door() {
  const t = useT();
  const navigate = useNavigate();
  const { state } = useLocation();
  const c = useDoorController();
  const known = useEntityStore((s) => s.registries !== null);
  return (
    <div className="page settings-page g-set-sub g-door-page stagger-rise">
      <div className="g-set-sub__bar">
        <button type="button" className="g-back g-set-sub__back" aria-label={t('common.back')} onClick={() => leaveDoorPage(navigate, state)}>
          <ChevronLeft size={22} strokeWidth={2} />
        </button>
        <h1 className="g-set-sub__title">{c?.name || t('door.title')}</h1>
      </div>
      {c ? <DoorBody c={c} /> : known && (
        <EmptyState icon={<DoorClosed size={28} strokeWidth={1.75} />} title={t('door.none.title')} description={t('door.none.desc')} />
      )}
    </div>
  );
}
