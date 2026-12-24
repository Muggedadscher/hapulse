/**
 * SecurityCard — alarm state, locks, motion sensors, cameras.
 * Doors and windows are shown as two separate rows.
 */
import React from 'react';
import type { ReactNode } from 'react';
import { useNavigate } from 'react-router';
import {
  Shield, Lock, Unlock, Activity, Camera, ChevronRight, ShieldCheck,
  DoorOpen, DoorClosed, Columns2,
} from 'lucide-react';
import { Card } from '../ui/Card';
import { useSettingsStore } from '../../stores/settingsStore';
import { useShallow } from 'zustand/react/shallow';
import { pickAlarmPanel } from '@hapulse/core';
import type { HassEntityMap } from '@hapulse/core';
import { useT, useStateLabel } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName'; // [fork]
import type { HintWindow } from './HintsCard';
import './SecurityCard.css';
import { useCameraCount } from '../../nvr/cameraSource'; // [fork]
import { garageSummary, isGarageDoor } from '@hapulse/core'; // [fork]
import { GarageSummaryIcon } from '../garage/GarageIcon'; // [fork]
import { summaryText, summaryTone } from '../garage/garageText'; // [fork]
import { lockSummary, lockSummaryText, lockTone } from '../security/lockLogic'; // [fork]
import { contactSummaryText } from '../security/contactText'; // [fork]
import { contactSummary, contactTone } from '@hapulse/core'; // [fork]
import type { ContactSummary } from '@hapulse/core'; // [fork]

interface SecurityCardProps {
  entities: HassEntityMap;
  /** Opens a row's window (Home renders it with `HintWindows`). */
  onOpen: (target: HintWindow) => void;
}

export function SecurityCard({ entities, onOpen }: SecurityCardProps) {
  const navigate = useNavigate();
  const nameOf = useEntityName(); // [fork]
  const t = useT();
  const sl = useStateLabel();
  const hiddenEntities = useSettingsStore(
    useShallow((s) => s.customization.hiddenEntities)
  );
  const all = Object.values(entities).filter(
    (e) => !hiddenEntities.includes(e.entity_id)
  );

  // Alarm
  const alarm = pickAlarmPanel(all);
  const alarmState = alarm?.state ?? null;
  const alarmLabel = alarmState
    ? sl('alarm_control_panel', alarmState)
    : t('home.security.notConfigured');

  // Locks
  const locks = all.filter((e) => e.entity_id.startsWith('lock.'));
  // [fork] Shared rule with the chip and the hero: open → red, jammed/unreachable → amber, else calm.
  const lockSum = lockSummary(locks);
  const lockState = lockTone(lockSum);

  // [fork] Garage doors / gates (cover device_class garage|gate) — like locks
  const garages = all.filter(isGarageDoor);
  const garage = garageSummary(garages);
  const garageTone = summaryTone(garage);

  // Motion sensors
  const motionSensors = all.filter(
    (e) => e.entity_id.startsWith('binary_sensor.') && e.attributes.device_class === 'motion'
  );
  const activeMotion = motionSensors.filter((e) => e.state === 'on');

  // Window sensors (device_class: window or opening)
  const windowSensors = all.filter(
    (e) =>
      e.entity_id.startsWith('binary_sensor.') &&
      (e.attributes.device_class === 'window' || e.attributes.device_class === 'opening')
  );
  // [fork] open, closed or without a connection (never "all closed" then)
  const windowSum = contactSummary(windowSensors);
  const windowTone = contactTone(windowSum);

  // Door sensors (device_class: door or garage_door)
  const doorSensors = all.filter(
    (e) =>
      e.entity_id.startsWith('binary_sensor.') &&
      (e.attributes.device_class === 'door' || e.attributes.device_class === 'garage_door')
  );
  const doorSum = contactSummary(doorSensors); // [fork]
  const doorTone = contactTone(doorSum);
  const contactText = (sum: ContactSummary) =>
    contactSummaryText(t, sum, (count) => t('home.security.openCount', { count }), t('home.security.allClosed'));

  // Cameras
  const cameras = all.filter((e) => e.entity_id.startsWith('camera.'));
  const cameraCount = useCameraCount(cameras.length); // [fork] Sentinel's cameras when it is the source

  // Overall status: positive if alarm disarmed/absent, no unlocked locks, no active motion, no open sensors
  const anyAlert =
    lockState !== 'locked' || // [fork] (was: only state 'unlocked')
    (garage.total > 0 && garageTone !== 'closed') || // [fork]
    activeMotion.length > 0 ||
    doorTone !== 'closed' || // [fork]
    windowTone !== 'closed'; // [fork]
  const alarmTriggered = alarmState === 'triggered' || alarmState === 'pending';

  const hasAnySecurityEntity =
    alarm ||
    locks.length > 0 ||
    garages.length > 0 || // [fork]
    motionSensors.length > 0 ||
    cameraCount.total > 0 || // [fork]
    windowSensors.length > 0 ||
    doorSensors.length > 0;
  if (!hasAnySecurityEntity) return null;

  // [fork] Glas (styles/glas/home-lists.css, GLAS-DESIGN §7.13): calm rows stay grey, a problem row gets a tone.
  // An armed alarm is calm; triggered or pending is the alarm, arming a warning. Open lock or gate = alarm.
  type Row = 'alarm' | 'locks' | 'garage' | 'windows' | 'doors' | 'motion' | 'cameras';
  const gTone: Partial<Record<Row, string | undefined>> = {
    alarm: alarmTriggered ? 'alarm' : alarmState === 'arming' ? 'warn' : undefined,
    locks: lockState === 'open' ? 'alarm' : lockState === 'problem' ? 'warn' : undefined,
    garage: garageTone === 'open' ? 'alarm' : garageTone === 'unavailable' ? 'warn' : undefined,
    windows: windowTone !== 'closed' ? 'warn' : undefined,
    doors: doorTone !== 'closed' ? 'warn' : undefined,
    motion: activeMotion.length > 0 ? 'info' : undefined,
    cameras: cameraCount.active < cameraCount.total ? 'warn' : undefined,
  };

  return (
    <Card className="security-card card--scroll-body">{/* [fork] */}
      <div className="security-card__header">
        <div className="security-card__title-row">
          <span
            className={`security-card__shield-chip${alarmTriggered ? ' security-card__shield-chip--danger' : anyAlert ? ' security-card__shield-chip--warn' : ' security-card__shield-chip--ok'}`}
            aria-hidden="true"
          >
            {alarmTriggered
              ? <Shield size={16} strokeWidth={1.75} />
              : anyAlert
              ? <Shield size={16} strokeWidth={1.75} />
              : <ShieldCheck size={16} strokeWidth={1.75} />}
          </span>
          <span className="security-card__title">{t('home.security.title')}</span>
        </div>
        <button
          className="security-card__view-link"
          onClick={() => void navigate('/security')}
          type="button"
          aria-label={t('home.security.detailsAria')}
        >
          {t('home.security.details')}
          <ChevronRight size={14} strokeWidth={2} />
        </button>
      </div>

      <div className="card-scroll-body card-scroll-wrap">
      {alarm && <SecurityRow icon={<Shield />} label={t('home.security.alarmLabel')} value={alarmLabel} tone={gTone.alarm} />}
      {locks.length > 0 && (
        <SecurityRow
          icon={lockState === 'open' ? <Unlock /> : <Lock />}
          label={locks.length === 1 ? nameOf(locks[0]!, t('home.security.doorFallback')).replace(/_/g, ' ') : t('home.security.locksLabel')}
          value={lockSummaryText(t, lockSum, t('home.security.allLocked'))}
          tone={gTone.locks}
          onOpen={() => onOpen({ kind: 'locks' })}
        />
      )}
      {garage.total > 0 && (
        <SecurityRow
          icon={<GarageSummaryIcon tone={garageTone} size={22} />}
          label={garages.length === 1 ? nameOf(garages[0]!, t('garage.title')) : t('garage.title')}
          value={summaryText(t, garage, t('home.security.allClosed'))}
          tone={gTone.garage}
          onOpen={() => onOpen({ kind: 'garage' })}
        />
      )}
      {windowSensors.length > 0 && (
        <SecurityRow
          icon={<Columns2 />}
          label={t('home.security.windowsLabel')}
          value={contactText(windowSum)}
          tone={gTone.windows}
          onOpen={() => onOpen({ kind: 'doors' })}
        />
      )}
      {doorSensors.length > 0 && (
        <SecurityRow
          icon={doorTone === 'open' ? <DoorOpen /> : <DoorClosed />}
          label={t('home.security.doorsLabel')}
          value={contactText(doorSum)}
          tone={gTone.doors}
          onOpen={() => onOpen({ kind: 'doors' })}
        />
      )}
      {motionSensors.length > 0 && (
        <SecurityRow
          icon={<Activity />}
          label={t('home.security.motionLabel')}
          value={activeMotion.length > 0 ? t('home.security.detectedCount', { count: activeMotion.length }) : t('home.security.noMotion')}
          tone={gTone.motion}
        />
      )}
      {cameraCount.total > 0 && (
        <SecurityRow
          icon={<Camera />}
          label={t('home.security.camerasLabel')}
          value={t('home.security.activeCount', { count: cameraCount.active })}
          tone={gTone.cameras}
        />
      )}
      {!anyAlert && !alarmTriggered && <p className="security-card__summary">{t('home.security.allNormal')}</p>}
      </div>
    </Card>
  );
}

interface SecurityRowProps {
  icon: ReactNode;
  label: string;
  value: string;
  tone?: string | undefined;
  /** Opens the row's window (locks, garage, windows and doors); the other rows open nothing. */
  onOpen?: () => void;
}

/** [fork] One line; the value goes below the label where both do not fit beside each other. */
function SecurityRow({ icon, label, value, tone, onOpen }: SecurityRowProps) {
  const line = (
    <>
      <span className="security-row__icon" aria-hidden="true">{icon}</span>
      <span className="security-row__line">
        <span className="security-row__label">{label}</span>
        <span className="security-row__value">{value}</span>
      </span>
    </>
  );
  return (
    <div className="security-row" data-g-tone={tone}>
      {onOpen ? (
        <button type="button" className="security-row__open" aria-haspopup="dialog" onClick={onOpen}>
          {line}
          <ChevronRight className="security-row__chevron" size={16} strokeWidth={2.25} aria-hidden="true" />
        </button>
      ) : line}
    </div>
  );
}
