/**
 * [fork] Settings → Klingel, only for admins: the one place for the doorbells (Jannick 19.12.2026, "eine Klingel-Seite
 * für alles"). The doorbells HAPulse found in Home Assistant (core `findDoorbells`; nothing to fill in), each with a
 * switch (on for everybody) and its door lock, then per doorbell "Hier klingelt es": the doorbell's own chime (its volume
 * and visitor tone are Home Assistant entities, written straight there), the HAPulse gong on wall displays (on/off and a
 * volume), on phones and computers (on/off) and on speakers (a Home Assistant automation, DoorbellSpeakers.tsx). Stored GLOBAL in `customization.doorbells`. "Probeklingeln" opens the
 * window here only, nothing in Home Assistant. Every open device shows the ring window; a device itself only says
 * whether it is a wall display (components/settings/DeviceSettings.tsx).
 */

import { useEffect, useMemo, useState } from 'react';
import { Bell, BellRing, ChevronsUpDown, Lock, MonitorSmartphone, Play, Smartphone, Volume1, Volume2 } from 'lucide-react';
import {
  chimeTone,
  chimeVolume,
  DOORBELL_CHIME_DEFAULT_TONE,
  DOORBELL_SETTING_DEFAULTS,
  doorbellGongGain,
  lockCandidates,
  sanitizeDoorbellSettings,
  setDoorbellSetting,
} from '@hapulse/core';
import type { DoorbellChime, DoorbellSetting, FoundDoorbell } from '@hapulse/core';
import { callService } from '../ha/service';
import { Card } from '../components/ui/Card';
import { SettingsTitle } from '../components/settings/parts';
import { useCanEdit } from '../ha/hooks';
import { useEntityStore } from '../stores/entityStore';
import { useSettingsStore } from '../stores/settingsStore';
import { nvrUsable, useNvrConfig } from '../nvr/config';
import { useT } from '../i18n/useT';
import { useDoorbellUi } from './doorbellStore';
import { useDoorbells, useFoundDoorbells } from './useDoorbells';
import { doorbellGain, playChime, unlockChime } from './chime';
import { useDeviceStore } from '../stores/deviceStore';
import { SpeakerRows, speakerPlan, StatusLine } from './DoorbellSpeakers';
import { checkDoorbellSpeakers, SPEAKERS_IDLE, useSpeakerStatus, writeDoorbellSpeakers } from './speakerSync';
import './doorbell.css';

export function SettingsSwitch({ checked, onChange, label, disabled }: { checked: boolean; onChange: (v: boolean) => void; label: string; disabled?: boolean }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      className={`admin-toggle${checked ? ' admin-toggle--on' : ''}`}
      disabled={disabled}
      onClick={() => onChange(!checked)}
    >
      <span className="admin-toggle__thumb" />
    </button>
  );
}

export function SettingsRow({ lead, label, hint, children }: {
  lead: React.ReactNode;
  label: string;
  hint?: string | undefined;
  children?: React.ReactNode;
}) {
  return (
    <div className="settings-card__row settings-card__row--inline">
      <span className="settings-card__row-label">
        {lead}
        <span className="doorbell-settings__text">
          {label}
          {hint && <span className="doorbell-settings__hint">{hint}</span>}
        </span>
      </span>
      {children}
    </div>
  );
}

export function Chip({ tone, children }: { tone: 'accent' | 'info' | 'positive'; children: React.ReactNode }) {
  return (
    <span className="settings-card__icon-chip" style={{ background: `var(--${tone}-soft)`, color: `var(--${tone})` }}>{children}</span>
  );
}

/** The admin's stored choice for one doorbell, with the defaults where none is stored yet. */
export function useDoorbellSetting(entityId: string): [DoorbellSetting, (patch: Partial<Omit<DoorbellSetting, 'entityId'>>) => void] {
  const raw = useSettingsStore((s) => s.customization.doorbells);
  const update = useSettingsStore((s) => s.updateCustomization);
  const setting = sanitizeDoorbellSettings(raw).find((s) => s.entityId === entityId) ?? { entityId, ...DOORBELL_SETTING_DEFAULTS };
  return [setting, (patch) => update({ doorbells: setDoorbellSetting(raw, entityId, patch) })];
}

/** A volume like iOS's: small speaker, slider, big speaker. Sends on release (keyboard: on key up). */
export function VolumeRow({ value, min, max, step, label, onCommit, extra }: {
  value: number;
  min: number;
  max: number;
  step: number;
  label: string;
  onCommit: (v: number) => void;
  extra?: React.ReactNode;
}) {
  const [v, setV] = useState(value);
  const [held, setHeld] = useState(false);
  useEffect(() => {
    if (!held) setV(value);
  }, [value, held]);
  const commit = () => {
    setHeld(false);
    if (v !== value) onCommit(v);
  };
  const pct = ((v - min) / (max - min)) * 100;
  return (
    <div className="settings-card__row doorbell-volume">
      <Volume1 className="doorbell-volume__icon" size={18} strokeWidth={1.75} aria-hidden="true" />
      <input
        type="range"
        className="slider doorbell-volume__slider"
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
      <Volume2 className="doorbell-volume__icon" size={18} strokeWidth={1.75} aria-hidden="true" />
      {extra}
    </div>
  );
}

/** The doorbell's own chime: rings or not (visitor tone), and how loud. Written straight to Home Assistant. */
function ChimeRows({ chime, setting, save }: { chime: DoorbellChime; setting: DoorbellSetting; save: (p: Partial<DoorbellSetting>) => void }) {
  const t = useT();
  const toneState = useEntityStore((s) => s.entities[chime.toneEntity]);
  const volState = useEntityStore((s) => (chime.volumeEntity ? s.entities[chime.volumeEntity] : undefined));
  const { on, tone } = chimeTone(toneState);
  const vol = chimeVolume(volState);
  const usable = !!toneState && toneState.state !== 'unavailable';
  const label = t('doorbell.settings.chime');
  const setOn = (next: boolean) => {
    if (next === on) return;
    if (!next && tone) save({ chimeTone: tone }); // given back when switched on again
    const option = next ? (setting.chimeTone ?? DOORBELL_CHIME_DEFAULT_TONE) : 'off';
    void callService('select', 'select_option', { option }, { entity_id: chime.toneEntity }).catch(() => undefined);
  };
  const listen = () => {
    void callService('reolink', 'play_chime', { device_id: chime.deviceId, ringtone: tone ?? setting.chimeTone ?? DOORBELL_CHIME_DEFAULT_TONE })
      .catch(() => undefined); // callService has shown Home Assistant's error
  };
  return (
    <>
      <SettingsRow
        lead={<Chip tone="info"><Bell size={14} strokeWidth={1.75} /></Chip>}
        label={label}
        hint={usable ? chime.name : t('doorbell.settings.chimeUnavailable')}
      >
        <SettingsSwitch checked={on} onChange={setOn} label={label} />
      </SettingsRow>
      {on && vol && chime.volumeEntity && (
        <VolumeRow
          value={vol.value}
          min={vol.min}
          max={vol.max}
          step={1}
          label={t('doorbell.settings.volumeOf', { name: label })}
          onCommit={(v) => void callService('number', 'set_value', { value: v }, { entity_id: chime.volumeEntity! }).catch(() => undefined)}
          extra={(
            <button type="button" className="doorbell-volume__play" onClick={listen} aria-label={t('doorbell.settings.listen', { name: label })}>
              <Play size={14} strokeWidth={2} />
            </button>
          )}
        />
      )}
    </>
  );
}

/** "Hier klingelt es" for one doorbell: its chime, the wall displays (with volume), phones and computers. */
function SoundCard({ found, many }: { found: FoundDoorbell; many: boolean }) {
  const t = useT();
  const [setting, save] = useDoorbellSetting(found.entityId);
  const wallLabel = t('doorbell.settings.walls');
  const otherLabel = t('doorbell.settings.phones');
  return (
    <>
      <SettingsTitle icon={<Volume2 size={18} strokeWidth={2} />}>{many ? t('doorbell.settings.soundOf', { name: found.name }) : t('doorbell.settings.sound')}</SettingsTitle>
      <Card className="settings-card">
        {found.chime && <ChimeRows chime={found.chime} setting={setting} save={save} />}
        <SettingsRow lead={<Chip tone="info"><MonitorSmartphone size={14} strokeWidth={1.75} /></Chip>} label={wallLabel}>
          <SettingsSwitch checked={setting.wallSound} onChange={(v) => save({ wallSound: v })} label={wallLabel} />
        </SettingsRow>
        {setting.wallSound && (
          <VolumeRow
            value={setting.wallVolume}
            min={0}
            max={100}
            step={5}
            label={t('doorbell.settings.volumeOf', { name: wallLabel })}
            onCommit={(v) => {
              save({ wallVolume: v });
              unlockChime();
              playChime(doorbellGongGain(v)); // hear it at once, as iOS does
            }}
          />
        )}
        <SettingsRow lead={<Chip tone="info"><Smartphone size={14} strokeWidth={1.75} /></Chip>} label={otherLabel}>
          <SettingsSwitch checked={setting.otherSound} onChange={(v) => save({ otherSound: v })} label={otherLabel} />
        </SettingsRow>
      </Card>
      <p className="doorbell-settings__foot">{t('doorbell.settings.soundHint')}</p>
      <SpeakerRows found={found} many={many} setting={setting} save={save} />
    </>
  );
}

/** One found doorbell: picture, name, area, on/off for everybody, and its door lock. */
function FoundRow({ found, locks }: { found: FoundDoorbell; locks: { entityId: string; name: string; likely: boolean }[] }) {
  const t = useT();
  const cfg = useNvrConfig();
  const [setting, save] = useDoorbellSetting(found.entityId);
  /** Off, its speakers fall silent too: their automation goes and comes back with the doorbell. */
  const setOn = (on: boolean) => {
    if (setting.speakers.length > 0) void writeDoorbellSpeakers(speakerPlan(t, found, setting.speakers, setting.speakerVolume, on));
    save({ enabled: on });
  };
  // off, nothing may ring: an automation left behind in Home Assistant (switched off by an older version, or its removal
  // failed) is reported here, the only place that is left for it
  const off = !setting.enabled;
  useEffect(() => {
    if (off) void checkDoorbellSpeakers({ entityId: found.entityId, speakers: [], speakerVolume: DOORBELL_SETTING_DEFAULTS.speakerVolume });
  }, [off, found.entityId]);
  const speakers = useSpeakerStatus((s) => s.of[found.entityId]) ?? SPEAKERS_IDLE;
  const lock = setting.lockEntity ?? '';
  const thumb = found.cameraId && nvrUsable(cfg) ? cfg.client.snapshotUrl(found.cameraId, Math.floor(Date.now() / 300_000), 160) : null;
  const sub = [found.area, found.cameraId ? null : t('doorbell.settings.noCamera')].filter(Boolean).join(' · ');
  const lockName = locks.find((l) => l.entityId === lock)?.name ?? t('doorbell.settings.noLock');
  return (
    <>
      <SettingsRow
        lead={thumb ? <img className="doorbell-settings__thumb" src={thumb} alt="" crossOrigin="anonymous" /> : <Chip tone="accent"><BellRing size={14} strokeWidth={1.75} /></Chip>}
        label={found.name}
        hint={sub || undefined}
      >
        <SettingsSwitch checked={setting.enabled} onChange={setOn} label={found.name} />
      </SettingsRow>
      {off && (speakers.kind === 'missing' || speakers.kind === 'error') && (
        <StatusLine
          off
          picture={!!thumb}
          status={speakers}
          onRetry={() => void writeDoorbellSpeakers(speakerPlan(t, found, setting.speakers, setting.speakerVolume, false))}
        />
      )}
      {setting.enabled && locks.length > 0 && (
        <SettingsRow lead={<Chip tone="info"><Lock size={14} strokeWidth={1.75} /></Chip>} label={t('doorbell.settings.lock')}>
          <label className="doorbell-settings__pick">
            <span className="doorbell-settings__pick-value">{lockName}</span>
            <ChevronsUpDown size={14} strokeWidth={2} aria-hidden="true" />
            <select
              value={lock}
              aria-label={t('doorbell.settings.lock')}
              onChange={(e) => save({ lockEntity: e.target.value || null })}
            >
              <option value="">{t('doorbell.settings.noLock')}</option>
              {lock && !locks.some((l) => l.entityId === lock) && <option value={lock}>{lock}</option>}
              {locks.map((l) => <option key={l.entityId} value={l.entityId}>{l.name}</option>)}
            </select>
          </label>
        </SettingsRow>
      )}
    </>
  );
}

export function DoorbellSettings() {
  const t = useT();
  const canEdit = useCanEdit();
  const doorbells = useDoorbells();
  const found = useFoundDoorbells();
  const openRing = useDoorbellUi((s) => s.openRing);
  const count = useEntityStore((s) => Object.keys(s.entities).length);
  // eslint-disable-next-line react-hooks/exhaustive-deps
  const locks = useMemo(() => lockCandidates(Object.values(useEntityStore.getState().entities)), [count]);
  if (!canEdit) return null; // after all hooks

  const enabled = found.filter((f) => doorbells.some((d) => d.id === f.entityId));
  const testRing = () => {
    const d = doorbells[0];
    if (!d) return;
    unlockChime();
    openRing(d.id, Date.now(), true);
    playChime(doorbellGain(d, useDeviceStore.getState().wallDisplay));
  };

  return (
    <section className="settings-page__section" data-doorbell-settings="">
      <Card className="settings-card">
        {found.length === 0 && (
          <SettingsRow lead={<Chip tone="info"><BellRing size={14} strokeWidth={1.75} /></Chip>} label={t('doorbell.settings.noneFound')} />
        )}
        {found.map((f) => <FoundRow key={f.entityId} found={f} locks={locks} />)}
      </Card>
      <p className="doorbell-settings__foot">{t('doorbell.settings.adminHint')}</p>
      {enabled.map((f) => <SoundCard key={f.entityId} found={f} many={enabled.length > 1} />)}
      {doorbells.length > 0 && (
        <Card className="settings-card">
          <SettingsRow lead={<Chip tone="accent"><BellRing size={14} strokeWidth={1.75} /></Chip>} label={t('doorbell.settings.test')} hint={t('doorbell.settings.testHint')}>
            <button type="button" className="btn btn--ghost admin-entities-btn" onClick={testRing}>
              {t('doorbell.settings.testBtn')}
            </button>
          </SettingsRow>
        </Card>
      )}
    </section>
  );
}
