/**
 * SecurityCard — alarm state, locks, motion sensors, cameras.
 * Doors and windows are shown as two separate rows.
 */
import React from 'react';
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
}

export function SecurityCard({ entities }: SecurityCardProps) {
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

  /** Returns the CSS colour key for the alarm dot/value based on state. */
  function alarmColorKey(state: string | null): 'ok' | 'info' | 'danger' | 'muted' | 'warn' {
    switch (state) {
      case 'armed_home':     return 'ok';
      case 'armed_night':    return 'info';
      case 'armed_away':
      case 'armed_vacation':
      case 'triggered':
      case 'pending':        return 'danger';
      case 'arming':         return 'warn';
      default:               return 'muted'; // disarmed or null
    }
  }

  const alarmColor = alarmColorKey(alarmState);
  // [fork] unused alarmOk removed (lint)

  // Locks
  const locks = all.filter((e) => e.entity_id.startsWith('lock.'));
  // [fork] Shared rule with the chip and the hero: open → red, jammed/unreachable → amber, else calm.
  const lockSum = lockSummary(locks);
  const lockState = lockTone(lockSum);
  const lockColor = lockState === 'locked' ? 'ok' : lockState === 'open' ? 'danger' : 'warn';

  // [fork] Garage doors / gates (cover device_class garage|gate) — like locks
  const garages = all.filter(isGarageDoor);
  const garage = garageSummary(garages);
  const garageTone = summaryTone(garage);
  const garageColor = garageTone === 'closed' ? 'ok' : garageTone === 'open' ? 'danger' : 'warn';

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
  const doorColor = doorTone === 'closed' ? 'ok' : doorTone === 'open' ? 'danger' : 'warn';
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
      {/* Alarm row */}
      {alarm && (
        <div className="security-row" data-g-tone={gTone.alarm}>{/* [fork] */}
          <span
            className={`security-row__dot security-row__dot--${alarmColor}`}
            aria-hidden="true"
          />
          <span className="security-row__icon" aria-hidden="true">
            <Shield size={15} strokeWidth={1.75} />
          </span>
          <span className="security-row__label">{t('home.security.alarmLabel')}</span>
          <span className={`security-row__value security-row__value--${alarmColor}`}>
            {alarmLabel}
          </span>
        </div>
      )}

      {/* Locks */}
      {locks.length > 0 && (
        <div className="security-row" data-g-tone={gTone.locks}>{/* [fork] */}
          <span className={`security-row__dot security-row__dot--${lockColor}`} aria-hidden="true" />{/* [fork] */}
          <span className="security-row__icon" aria-hidden="true">
            {lockState === 'open' /* [fork] */
              ? <Unlock size={15} strokeWidth={1.75} />
              : <Lock size={15} strokeWidth={1.75} />}
          </span>
          <span className="security-row__label">
            {locks.length === 1
              ? nameOf(locks[0]!, t('home.security.doorFallback')).replace(/_/g, ' ')
              : t('home.security.locksLabel')}
          </span>
          <span className={`security-row__value security-row__value--${lockColor}`}>{/* [fork] */}
            {lockSummaryText(t, lockSum, t('home.security.allLocked'))}
          </span>
        </div>
      )}

      {/* [fork] Garage doors / gates */}
      {garage.total > 0 && (
        <div className="security-row" data-g-tone={gTone.garage}>{/* [fork] */}
          <span className={`security-row__dot security-row__dot--${garageColor}`} aria-hidden="true" />
          <span className="security-row__icon" aria-hidden="true">
            <GarageSummaryIcon tone={garageTone} size={15} />
          </span>
          <span className="security-row__label">
            {garages.length === 1
              ? nameOf(garages[0]!, t('garage.title'))
              : t('garage.title')}
          </span>
          <span className={`security-row__value security-row__value--${garageColor}`}>
            {summaryText(t, garage, t('home.security.allClosed'))}
          </span>
        </div>
      )}

      {/* Windows */}
      {windowSensors.length > 0 && (
        <div className="security-row" data-g-tone={gTone.windows}>{/* [fork] */}
          <span
            className={`security-row__dot security-row__dot--${windowTone === 'closed' ? 'ok' : 'warn'}`}
            aria-hidden="true"
          />
          <span className="security-row__icon" aria-hidden="true">
            <Columns2 size={15} strokeWidth={1.75} />
          </span>
          <span className="security-row__label">{t('home.security.windowsLabel')}</span>
          <span
            className={`security-row__value security-row__value--${windowTone === 'closed' ? 'ok' : 'warn'}`}
          >
            {contactText(windowSum) /* [fork] */}
          </span>
        </div>
      )}

      {/* Doors */}
      {doorSensors.length > 0 && (
        <div className="security-row" data-g-tone={gTone.doors}>{/* [fork] */}
          <span
            className={`security-row__dot security-row__dot--${doorColor}`}
            aria-hidden="true"
          />
          <span className="security-row__icon" aria-hidden="true">
            {doorTone === 'open' /* [fork] */
              ? <DoorOpen size={15} strokeWidth={1.75} />
              : <DoorClosed size={15} strokeWidth={1.75} />}
          </span>
          <span className="security-row__label">{t('home.security.doorsLabel')}</span>
          <span
            className={`security-row__value security-row__value--${doorColor}`}
          >
            {contactText(doorSum) /* [fork] */}
          </span>
        </div>
      )}

      {/* Motion */}
      {motionSensors.length > 0 && (
        <div className="security-row" data-g-tone={gTone.motion}>{/* [fork] */}
          <span
            className={`security-row__dot${activeMotion.length === 0 ? ' security-row__dot--ok' : ' security-row__dot--warn'}`}
            aria-hidden="true"
          />
          <span className="security-row__icon" aria-hidden="true">
            <Activity size={15} strokeWidth={1.75} />
          </span>
          <span className="security-row__label">{t('home.security.motionLabel')}</span>
          <span className={`security-row__value${activeMotion.length > 0 ? ' security-row__value--warn' : ''}`}>
            {activeMotion.length > 0 ? t('home.security.detectedCount', { count: activeMotion.length }) : t('home.security.noMotion')}
          </span>
        </div>
      )}

      {/* Cameras */}
      {cameraCount.total > 0 && ( // [fork]
        <div className="security-row" data-g-tone={gTone.cameras}>{/* [fork] */}
          <span className={`security-row__dot security-row__dot--${cameraCount.active < cameraCount.total ? 'warn' : 'ok'}`} aria-hidden="true" />
          <span className="security-row__icon" aria-hidden="true">
            <Camera size={15} strokeWidth={1.75} />
          </span>
          <span className="security-row__label">{t('home.security.camerasLabel')}</span>
          <span className="security-row__value">
            {t('home.security.activeCount', { count: cameraCount.active })}
          </span>
        </div>
      )}

      {/* Summary line when no entities trigger an alert */}
      {!anyAlert && !alarmTriggered && (
        <p className="security-card__summary">
          <span className="security-card__summary-dot" aria-hidden="true" />
          {t('home.security.allNormal')}
        </p>
      )}
      </div>
    </Card>
  );
}
