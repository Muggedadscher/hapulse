/**
 * [fork] Admins set up the doorbells (GLOBAL `customization.doorbells`, everybody gets the same): per door the Home
 * Assistant entity that reports a press, the Sentinel camera that shows the door, the quick-reply select and when the
 * ring window closes itself. Nothing is tied to one brand or one house: the lists offer the entities of THIS Home
 * Assistant, likely ones first (core `doorbellCandidates`, `quickReplyCandidates`), the camera is suggested by name.
 */

import { useEffect, useMemo, useState } from 'react';
import { Bell, ChevronDown, Plus, Trash2 } from 'lucide-react';
import {
  DOORBELL_AUTO_CLOSE_DEFAULT,
  doorbellCandidates,
  formatNumber,
  quickReplyCandidates,
  lockCandidates,
  sanitizeDoorbells,
  suggestDoorbellCamera,
} from '@hapulse/core';
import type { DoorbellConfig } from '@hapulse/core';
import { Modal } from '../components/ui/Modal';
import { useEntityStore } from '../stores/entityStore';
import { useSettingsStore } from '../stores/settingsStore';
import { nvrUsable, useNvrConfig } from '../nvr/config';
import { useNvrPolling, useNvrStore } from '../nvr/store';
import { useT, useLocale } from '../i18n/useT';
import type { TKey } from '../i18n/useT';
import '../nvr/nvr.css';
import './doorbell.css';

const AUTO_CLOSE: { sec: number; key: TKey }[] = [
  { sec: 30, key: 'doorbell.setup.close30s' },
  { sec: 60, key: 'doorbell.setup.close1m' },
  { sec: 120, key: 'doorbell.setup.close2m' },
  { sec: 300, key: 'doorbell.setup.close5m' },
  { sec: 0, key: 'doorbell.setup.closeNever' },
];

function Select({ value, onChange, label, children }: {
  value: string;
  onChange: (v: string) => void;
  label: string;
  children: React.ReactNode;
}) {
  return (
    <span className="nvr-select">
      <select className="nvr-select__native" value={value} onChange={(e) => onChange(e.target.value)} aria-label={label}>
        {children}
      </select>
      <ChevronDown size={14} strokeWidth={2} className="nvr-select__chevron" aria-hidden="true" />
    </span>
  );
}

export function DoorbellSetupModal({ open, onClose }: { open: boolean; onClose: () => void }) {
  const t = useT();
  const locale = useLocale();
  const stored = useSettingsStore((s) => s.customization.doorbells);
  const updateCustomization = useSettingsStore((s) => s.updateCustomization);
  const entities = useEntityStore((s) => s.entities);
  const cfg = useNvrConfig();
  useNvrPolling(open && nvrUsable(cfg) ? cfg.client : null, 60_000, 'cameras');
  const cameras = useNvrStore((s) => s.cameras);
  const [draft, setDraft] = useState<DoorbellConfig[]>(() => sanitizeDoorbells(stored));

  useEffect(() => { if (open) setDraft(sanitizeDoorbells(stored)); }, [open, stored]);

  const list = useMemo(() => Object.values(entities), [entities]);
  const sensors = useMemo(() => doorbellCandidates(list), [list]);
  const replies = useMemo(() => quickReplyCandidates(list), [list]);
  const locks = useMemo(() => lockCandidates(list), [list]);
  const nameOf = (id: string) => sensors.find((s) => s.entityId === id)?.name ?? id;

  const patch = (id: string, p: Partial<DoorbellConfig>) => setDraft(draft.map((d) => (d.id === id ? { ...d, ...p } : d)));
  const add = () => {
    const used = new Set(draft.map((d) => d.entityId));
    const pick = sensors.find((s) => s.likely && !used.has(s.entityId)) ?? sensors.find((s) => !used.has(s.entityId));
    if (!pick) return;
    const reply = replies.find((r) => r.likely);
    setDraft([
      ...draft,
      {
        id: `door-${Date.now().toString(36)}`,
        name: '',
        entityId: pick.entityId,
        cameraId: suggestDoorbellCamera(pick.name, cameras),
        quickReplyEntity: reply?.entityId ?? null,
        // never preselected: opening a door is chosen on purpose
        lockEntity: null,
        autoCloseSec: DOORBELL_AUTO_CLOSE_DEFAULT,
      },
    ]);
  };
  const save = () => {
    updateCustomization({ doorbells: draft });
    onClose();
  };

  return (
    <Modal
      open={open}
      onClose={onClose}
      title={t('doorbell.setup.title')}
      icon={<Bell size={18} strokeWidth={1.75} />}
      footer={(
        <div className="nvr-setup__actions">
          <button type="button" className="btn btn--ghost" onClick={add} disabled={sensors.length === 0}>
            <Plus size={16} strokeWidth={1.75} />{t('doorbell.setup.add')}
          </button>
          <button type="button" className="btn btn--primary" onClick={save}>{t('doorbell.setup.save')}</button>
        </div>
      )}
    >
      <p className="nvr-setup__desc nvr-setup__desc--modal">{t('doorbell.setup.desc')}</p>
      {draft.length === 0 && (
        <p className="nvr-muted">{sensors.length === 0 ? t('doorbell.setup.noSensors') : t('doorbell.setup.empty')}</p>
      )}
      <div className="doorbell-setup">
        {draft.map((d) => {
          const fallback = nameOf(d.entityId);
          return (
            <fieldset key={d.id} className="doorbell-setup__door">
              <legend className="doorbell-setup__legend">{d.name || fallback}</legend>
              <label className="doorbell-setup__row">
                <span className="doorbell-setup__label">{t('doorbell.setup.name')}</span>
                <input
                  type="text"
                  className="doorbell-setup__input"
                  value={d.name}
                  placeholder={fallback}
                  onChange={(e) => patch(d.id, { name: e.target.value })}
                />
              </label>
              <div className="doorbell-setup__row">
                <span className="doorbell-setup__label">{t('doorbell.setup.sensor')}</span>
                <Select value={d.entityId} onChange={(v) => patch(d.id, { entityId: v })} label={t('doorbell.setup.sensor')}>
                  {!sensors.some((s) => s.entityId === d.entityId) && <option value={d.entityId}>{d.entityId}</option>}
                  {sensors.map((s) => (
                    <option key={s.entityId} value={s.entityId}>{s.likely ? `★ ${s.name}` : s.name}</option>
                  ))}
                </Select>
              </div>
              <div className="doorbell-setup__row">
                <span className="doorbell-setup__label">{t('doorbell.setup.camera')}</span>
                <Select value={d.cameraId ?? ''} onChange={(v) => patch(d.id, { cameraId: v || null })} label={t('doorbell.setup.camera')}>
                  <option value="">{t('doorbell.setup.none')}</option>
                  {d.cameraId && !cameras.some((c) => c.id === d.cameraId) && <option value={d.cameraId}>{d.cameraId}</option>}
                  {cameras.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
                </Select>
              </div>
              <div className="doorbell-setup__row">
                <span className="doorbell-setup__label">{t('doorbell.setup.quickReply')}</span>
                <Select value={d.quickReplyEntity ?? ''} onChange={(v) => patch(d.id, { quickReplyEntity: v || null })} label={t('doorbell.setup.quickReply')}>
                  <option value="">{t('doorbell.setup.none')}</option>
                  {d.quickReplyEntity && !replies.some((r) => r.entityId === d.quickReplyEntity) && (
                    <option value={d.quickReplyEntity}>{d.quickReplyEntity}</option>
                  )}
                  {replies.map((r) => <option key={r.entityId} value={r.entityId}>{r.likely ? `★ ${r.name}` : r.name}</option>)}
                </Select>
              </div>
              {(locks.length > 0 || d.lockEntity) && (
                <div className="doorbell-setup__row">
                  <span className="doorbell-setup__label">{t('doorbell.setup.lock')}</span>
                  <Select value={d.lockEntity ?? ''} onChange={(v) => patch(d.id, { lockEntity: v || null })} label={t('doorbell.setup.lock')}>
                    <option value="">{t('doorbell.setup.none')}</option>
                    {d.lockEntity && !locks.some((l) => l.entityId === d.lockEntity) && <option value={d.lockEntity}>{d.lockEntity}</option>}
                    {locks.map((l) => <option key={l.entityId} value={l.entityId}>{l.likely ? `★ ${l.name}` : l.name}</option>)}
                  </Select>
                </div>
              )}
              <div className="doorbell-setup__row">
                <span className="doorbell-setup__label">{t('doorbell.setup.autoClose')}</span>
                <Select value={String(d.autoCloseSec)} onChange={(v) => patch(d.id, { autoCloseSec: Number(v) })} label={t('doorbell.setup.autoClose')}>
                  {!AUTO_CLOSE.some((a) => a.sec === d.autoCloseSec) && <option value={String(d.autoCloseSec)}>{t('doorbell.setup.closeSeconds', { n: formatNumber(d.autoCloseSec, locale) })}</option>}
                  {AUTO_CLOSE.map((a) => <option key={a.sec} value={String(a.sec)}>{t(a.key)}</option>)}
                </Select>
              </div>
              <button type="button" className="btn btn--ghost doorbell-setup__remove" onClick={() => setDraft(draft.filter((x) => x.id !== d.id))}>
                <Trash2 size={16} strokeWidth={1.75} />{t('doorbell.setup.remove')}
              </button>
            </fieldset>
          );
        })}
      </div>
    </Modal>
  );
}
