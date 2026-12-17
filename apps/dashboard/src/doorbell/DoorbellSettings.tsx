/**
 * [fork] Settings → Klingel. For everybody one switch: does THIS device show the ring window (with the chime). For
 * admins the doorbells HAPulse found in Home Assistant (core `findDoorbells`; nothing to fill in), each with a switch
 * (on for everybody, GLOBAL `customization.doorbells`) and its door lock, plus "Probeklingeln" (opens the window here
 * only, nothing in Home Assistant). Hidden for non-admins while no doorbell is in use. "Wand-Display" is a setting of
 * the device, not of the doorbell (components/settings/DeviceSettings.tsx).
 */

import { useMemo } from 'react';
import { Bell, BellRing, ChevronDown, Lock } from 'lucide-react';
import { lockCandidates, sanitizeDoorbellSettings, setDoorbellSetting } from '@hapulse/core';
import type { FoundDoorbell } from '@hapulse/core';
import { Card } from '../components/ui/Card';
import { SectionLabel } from '../components/ui/SectionLabel';
import { useCanEdit } from '../ha/hooks';
import { useEntityStore } from '../stores/entityStore';
import { useSettingsStore } from '../stores/settingsStore';
import { nvrUsable, useNvrConfig } from '../nvr/config';
import { useT } from '../i18n/useT';
import { useDoorbellDevice, useDoorbellUi } from './doorbellStore';
import { useDoorbells, useFoundDoorbells } from './useDoorbells';
import { playChime, unlockChime } from './chime';
import './doorbell.css';

export function SettingsSwitch({ checked, onChange, label }: { checked: boolean; onChange: (v: boolean) => void; label: string }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      className={`admin-toggle${checked ? ' admin-toggle--on' : ''}`}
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

export function Chip({ tone, children }: { tone: 'accent' | 'info'; children: React.ReactNode }) {
  return (
    <span className="settings-card__icon-chip" style={{ background: `var(--${tone}-soft)`, color: `var(--${tone})` }}>{children}</span>
  );
}

/** One found doorbell for the admin: picture, name, area, on/off for everybody, and its door lock. */
function FoundRow({ found, locks }: { found: FoundDoorbell; locks: { entityId: string; name: string; likely: boolean }[] }) {
  const t = useT();
  const raw = useSettingsStore((s) => s.customization.doorbells);
  const update = useSettingsStore((s) => s.updateCustomization);
  const cfg = useNvrConfig();
  const setting = sanitizeDoorbellSettings(raw).find((s) => s.entityId === found.entityId);
  const enabled = setting?.enabled !== false;
  const lock = setting?.lockEntity ?? '';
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
        <SettingsSwitch
          checked={enabled}
          onChange={(v) => update({ doorbells: setDoorbellSetting(raw, found.entityId, { enabled: v }) })}
          label={found.name}
        />
      </SettingsRow>
      {enabled && locks.length > 0 && (
        <SettingsRow lead={<Chip tone="info"><Lock size={14} strokeWidth={1.75} /></Chip>} label={t('doorbell.settings.lock')}>
          <label className="doorbell-settings__pick">
            <span className="doorbell-settings__pick-value">{lockName}</span>
            <ChevronDown size={14} strokeWidth={2} aria-hidden="true" />
            <select
              value={lock}
              aria-label={t('doorbell.settings.lock')}
              onChange={(e) => update({ doorbells: setDoorbellSetting(raw, found.entityId, { lockEntity: e.target.value || null }) })}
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
  const show = useDoorbellDevice((s) => s.show);
  const setShow = useDoorbellDevice((s) => s.setShow);
  const openRing = useDoorbellUi((s) => s.openRing);
  const count = useEntityStore((s) => Object.keys(s.entities).length);
  // eslint-disable-next-line react-hooks/exhaustive-deps
  const locks = useMemo(() => lockCandidates(Object.values(useEntityStore.getState().entities)), [count]);
  if (doorbells.length === 0 && !canEdit) return null; // after all hooks

  const testRing = () => {
    const d = doorbells[0];
    if (!d) return;
    unlockChime();
    openRing(d.id, Date.now(), true);
    playChime();
  };

  return (
    <section className="settings-page__section" data-doorbell-settings="">
      {doorbells.length > 0 && (
        <>
          <SectionLabel>{t('doorbell.settings.section')}</SectionLabel>
          <Card className="settings-card">
            <SettingsRow lead={<Chip tone="accent"><BellRing size={14} strokeWidth={1.75} /></Chip>} label={t('doorbell.settings.show')}>
              <SettingsSwitch checked={show} onChange={(v) => { unlockChime(); setShow(v); }} label={t('doorbell.settings.show')} />
            </SettingsRow>
          </Card>
          <p className="doorbell-settings__foot">{t('doorbell.settings.showHint')}</p>
        </>
      )}
      {canEdit && (
        <>
          <SectionLabel>{t('doorbell.settings.admin')}</SectionLabel>
          <Card className="settings-card">
            {found.length === 0 && (
              <SettingsRow lead={<Chip tone="info"><BellRing size={14} strokeWidth={1.75} /></Chip>} label={t('doorbell.settings.noneFound')} />
            )}
            {found.map((f) => <FoundRow key={f.entityId} found={f} locks={locks} />)}
            {doorbells.length > 0 && (
              <SettingsRow lead={<Chip tone="accent"><Bell size={14} strokeWidth={1.75} /></Chip>} label={t('doorbell.settings.test')}>
                <button type="button" className="btn btn--ghost admin-entities-btn" onClick={testRing}>
                  {t('doorbell.settings.testBtn')}
                </button>
              </SettingsRow>
            )}
          </Card>
          <p className="doorbell-settings__foot">{t('doorbell.settings.adminHint')}</p>
        </>
      )}
    </section>
  );
}
