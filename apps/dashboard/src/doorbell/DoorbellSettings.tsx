/**
 * [fork] Settings → Klingel. What THIS device does when it rings (window, chime, live picture at once, screen awake;
 * stored on the device only, a wall tablet and a phone answer differently), the list of rings, "Probeklingeln"
 * (opens the window here only, nothing in Home Assistant) and for admins the setup of the doors.
 * Hidden for non-admins while no doorbell is set up.
 */

import { useState } from 'react';
import { Bell, BellRing, ChevronRight, History, MonitorSmartphone, Settings2, Sun, Video, Volume2 } from 'lucide-react';
import { Card } from '../components/ui/Card';
import { SectionLabel } from '../components/ui/SectionLabel';
import { useCanEdit } from '../ha/hooks';
import { useT } from '../i18n/useT';
import { useDoorbellDevice, useDoorbellUi } from './doorbellStore';
import { useDoorbells } from './useDoorbells';
import { playChime, unlockChime } from './chime';
import { DoorbellSetupModal } from './DoorbellSetupModal';
import './doorbell.css';

function Switch({ checked, onChange, label }: { checked: boolean; onChange: (v: boolean) => void; label: string }) {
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

function Row({ icon, tone, label, hint, children }: {
  icon: React.ReactNode;
  tone: 'accent' | 'info' | 'positive';
  label: string;
  hint?: string | undefined;
  children: React.ReactNode;
}) {
  return (
    <div className="settings-card__row settings-card__row--inline">
      <span className="settings-card__row-label">
        <span className="settings-card__icon-chip" style={{ background: `var(--${tone}-soft)`, color: `var(--${tone})` }}>{icon}</span>
        <span className="doorbell-settings__text">
          {label}
          {hint && <span className="doorbell-settings__hint">{hint}</span>}
        </span>
      </span>
      {children}
    </div>
  );
}

const wakeLockSupported = typeof navigator !== 'undefined' && 'wakeLock' in navigator;

export function DoorbellSettings() {
  const t = useT();
  const canEdit = useCanEdit();
  const doorbells = useDoorbells();
  const dev = useDoorbellDevice();
  const openRing = useDoorbellUi((s) => s.openRing);
  const setHistoryOpen = useDoorbellUi((s) => s.setHistoryOpen);
  const [setupOpen, setSetupOpen] = useState(false);
  if (doorbells.length === 0 && !canEdit) return null; // after all hooks

  const testRing = () => {
    const d = doorbells[0];
    if (!d) return;
    unlockChime();
    openRing(d.id, Date.now(), true);
    if (dev.sound) playChime();
  };
  const ic = { size: 14, strokeWidth: 1.75 } as const;

  return (
    <section className="settings-page__section" data-doorbell-settings="">
      <SectionLabel>{t('doorbell.settings.section')}</SectionLabel>
      <Card className="settings-card">
        {doorbells.length > 0 && (
          <>
            <Row icon={<BellRing {...ic} />} tone="accent" label={t('doorbell.settings.popup')} hint={t('doorbell.settings.deviceHint')}>
              <Switch checked={dev.popup} onChange={(v) => dev.set({ popup: v })} label={t('doorbell.settings.popup')} />
            </Row>
            <Row icon={<Volume2 {...ic} />} tone="accent" label={t('doorbell.settings.sound')}>
              <Switch checked={dev.sound} onChange={(v) => { unlockChime(); dev.set({ sound: v }); }} label={t('doorbell.settings.sound')} />
            </Row>
            <Row icon={<Video {...ic} />} tone="info" label={t('doorbell.settings.liveAuto')} hint={t('doorbell.settings.liveAutoHint')}>
              <Switch checked={dev.live === 'auto'} onChange={(v) => dev.set({ live: v ? 'auto' : 'tap' })} label={t('doorbell.settings.liveAuto')} />
            </Row>
            {wakeLockSupported && (
              <Row icon={<Sun {...ic} />} tone="info" label={t('doorbell.settings.keepAwake')} hint={t('doorbell.settings.keepAwakeHint')}>
                <Switch checked={dev.keepAwake} onChange={(v) => dev.set({ keepAwake: v })} label={t('doorbell.settings.keepAwake')} />
              </Row>
            )}
            <Row icon={<History {...ic} />} tone="positive" label={t('doorbell.settings.history')}>
              <button type="button" className="btn btn--ghost admin-entities-btn" onClick={() => setHistoryOpen(true)}>
                {t('doorbell.settings.historyBtn')}<ChevronRight size={14} strokeWidth={2} />
              </button>
            </Row>
            <Row icon={<MonitorSmartphone {...ic} />} tone="positive" label={t('doorbell.settings.test')} hint={t('doorbell.settings.testHint')}>
              <button type="button" className="btn btn--ghost admin-entities-btn" onClick={testRing}>
                <Bell size={14} strokeWidth={2} />{t('doorbell.settings.testBtn')}
              </button>
            </Row>
          </>
        )}
        {canEdit && (
          <Row
            icon={<Settings2 {...ic} />}
            tone="accent"
            label={t('doorbell.settings.setup')}
            hint={doorbells.length === 0 ? t('doorbell.settings.setupHint') : t('doorbell.settings.setupCount', { count: doorbells.length })}
          >
            <button type="button" className="btn btn--ghost admin-entities-btn" onClick={() => setSetupOpen(true)}>
              {t('doorbell.settings.setupBtn')}<ChevronRight size={14} strokeWidth={2} />
            </button>
          </Row>
        )}
      </Card>
      {canEdit && <DoorbellSetupModal open={setupOpen} onClose={() => setSetupOpen(false)} />}
    </section>
  );
}
