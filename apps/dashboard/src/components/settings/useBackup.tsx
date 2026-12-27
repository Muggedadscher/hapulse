/**
 * [fork] The settings as a file, as the app has them under "Einstellungen für alle": save, load after a window that says
 * what changes, and take the loading back. The same rows stand on "Sicherung" for everybody else. Rules in core
 * `settingsBackup.ts`, saving in `ha/settingsBackup.ts`.
 */

import { useEffect, useRef, useState } from 'react';
import type { ReactNode } from 'react';
import {
  EyeOff, FolderOpen, LayoutGrid, PanelBottom, Palette, Pencil, Shapes, Share, SlidersHorizontal, Star, Type, Undo2,
} from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import {
  BACKUP_FILE_NAME, BACKUP_MAX_BYTES, accentPresetOf, backupChange, backupDifferences, formatNumber, isEmptyChange, readBackup,
} from '@hapulse/core';
import type { BackupChange, BackupDifference, BackupKind } from '@hapulse/core';
import { doorDate } from '../../door/doorText';
import { useSettingsLocked, useIsManaged } from '../../ha/managedHooks';
import { loadBackup, undoBackup, useLoadedBackup } from '../../ha/settingsBackup';
import { useLocale, useT } from '../../i18n/useT';
import type { TFunction, TKey } from '../../i18n/useT';
import { useConnectionStore } from '../../stores/connectionStore';
import { useSettingsStore } from '../../stores/settingsStore';
import { Modal } from '../ui/Modal';

type Note = 'bad' | 'nothing' | 'partly' | 'undone' | 'failed';

interface Request {
  name: string;
  saved: number;
  change: BackupChange;
  differences: BackupDifference[];
}

export function useBackup(): { rows: ReactNode; note: ReactNode; window: ReactNode; clear: () => void } {
  const t = useT();
  const locale = useLocale();
  const locked = useSettingsLocked();
  const connected = useConnectionStore((s) => s.status === 'connected');
  const loaded = useLoadedBackup((s) => s.backup);
  const [note, setNote] = useState<Note | null>(null);
  const [request, setRequest] = useState<Request | null>(null);
  const [undoing, setUndoing] = useState(false);
  const input = useRef<HTMLInputElement>(null);

  const save = () => {
    const url = URL.createObjectURL(new Blob([useSettingsStore.getState().exportSettings()], { type: 'application/json' }));
    const a = document.createElement('a');
    a.href = url;
    a.download = BACKUP_FILE_NAME;
    a.click();
    URL.revokeObjectURL(url);
  };

  const read = async (file: File) => {
    // a huge file is none of ours: not even read
    const data = file.size <= BACKUP_MAX_BYTES ? readBackup(await file.text().catch(() => '')) : null;
    if (!data) {
      setNote('bad');
      return;
    }
    const current = useSettingsStore.getState();
    const all = backupChange(data, current);
    // under the shared settings somebody who is no admin loads only their own
    const change = locked ? { top: {}, custom: {}, own: all.own } : all;
    const differences = backupDifferences(change, current);
    if (isEmptyChange(change) || differences.length === 0) setNote('nothing');
    else setRequest({ name: file.name, saved: file.lastModified, change, differences });
  };

  const undo = async () => {
    setUndoing(true);
    setNote(null);
    const done = await undoBackup();
    setUndoing(false);
    setNote(done ? 'undone' : 'failed');
  };

  const shown: Note | null = note ?? (loaded && !loaded.complete ? 'partly' : null);
  const good = shown === 'undone' || shown === 'nothing';
  return {
    clear: () => setNote(null),
    rows: (
      <>
        <button type="button" className="g-set-row g-set-row--two" onClick={save}>
          <RowText icon={Share} title={t('manage.backup.save')} sub={t('manage.backup.saveSub')} />
        </button>
        <button
          type="button"
          className="g-set-row g-set-row--two"
          disabled={!connected}
          onClick={() => {
            setNote(null);
            input.current?.click();
          }}
        >
          <RowText icon={FolderOpen} title={t('manage.backup.load')} sub={t('manage.backup.loadSub')} />
        </button>
        {loaded && (
          <button type="button" className="g-set-row g-set-row--two" data-backup="undo" disabled={!connected || undoing} onClick={() => void undo()}>
            <RowText
              icon={Undo2}
              title={t('manage.backup.undo')}
              sub={t('manage.backup.undoSub', { time: new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' }).format(loaded.at) })}
            />
          </button>
        )}
        <input
          ref={input}
          type="file"
          accept="application/json,.json"
          className="file-input-hidden"
          aria-label={t('settings.backup.importFileAria')}
          tabIndex={-1}
          onChange={(e) => {
            const file = e.target.files?.[0];
            e.target.value = '';
            if (file) void read(file);
          }}
        />
      </>
    ),
    note: shown && (
      <p className="g-set-note" data-tone={good ? 'ok' : 'danger'} role={good ? 'status' : 'alert'}>{t(`manage.backup.${shown}`)}</p>
    ),
    window: <BackupWindow request={request} onClose={() => setRequest(null)} onLoaded={() => setNote(null)} />,
  };
}

export function RowText({ icon: Icon, title, sub }: { icon: LucideIcon; title: string; sub: string }) {
  return (
    <>
      <span className="g-set-row__icon" aria-hidden="true"><Icon size={22} strokeWidth={1.75} /></span>
      <span className="g-set-row__label">
        {title}
        <span className="g-set-row__sub">{sub}</span>
      </span>
    </>
  );
}

const KIND_ICONS: Record<BackupKind, LucideIcon> = {
  rooms: LayoutGrid,
  hidden: EyeOff,
  names: Pencil,
  color: Palette,
  homeName: Type,
  symbol: Shapes,
  layout: PanelBottom,
  rest: SlidersHorizontal,
  favorites: Star,
};

function differenceText(d: BackupDifference, locale: string, t: TFunction): { from?: string; to: string } {
  switch (d.detail) {
    case 'changed':
      return { to: t(d.kind === 'rooms' ? 'manage.diff.order' : 'manage.diff.changed') };
    case 'count':
      return { from: formatNumber(d.from, locale), to: formatNumber(d.to, locale) };
    case 'hue': {
      const color = (hue: number | undefined) => t(`settings.accent.${accentPresetOf(hue) ?? 'custom'}` as TKey);
      return { from: color(d.from), to: color(d.to) };
    }
    case 'text':
      return { from: d.from?.trim() || 'HAPulse', to: d.to?.trim() || 'HAPulse' };
  }
}

/** "Sicherung laden?": what changes, line by line, before anything does. */
function BackupWindow({ request, onClose, onLoaded }: { request: Request | null; onClose: () => void; onLoaded: () => void }) {
  const t = useT();
  const locale = useLocale();
  const managed = useIsManaged();
  const locked = useSettingsLocked();
  const forAll = managed && !locked;
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  useEffect(() => setFailed(false), [request]);

  const load = async () => {
    if (!request || busy) return;
    setBusy(true);
    setFailed(false);
    const done = await loadBackup(request.change);
    setBusy(false);
    if (!done) {
      setFailed(true);
      return;
    }
    onLoaded();
    onClose();
  };

  return (
    <Modal
      open={request !== null}
      onClose={() => { if (!busy) onClose(); }}
      title={t('manage.backup.ask')}
      subtitle={request ? `${request.name} · ${doorDate(request.saved, Date.now(), locale)}` : undefined}
      footer={(
        <div className="global-admin__actions">
          <button type="button" className="btn btn--primary" disabled={busy} onClick={() => void load()}>
            {t(forAll ? 'manage.backup.loadAll' : 'manage.backup.loadMine')}
          </button>
        </div>
      )}
    >
      <ul className="g-set-window__list">
        {request?.differences.map((d) => {
          const Icon = KIND_ICONS[d.kind];
          const { from, to } = differenceText(d, locale, t);
          return (
            <li key={d.kind} className="g-set-row" data-diff={d.kind}>
              <span className="g-set-row__icon" aria-hidden="true"><Icon size={22} strokeWidth={1.75} /></span>
              <span className="g-set-row__label">{t(`manage.diff.${d.kind}`)}</span>
              <span className="g-set-diff">
                {from === undefined ? <b>{to}</b> : (
                  <>
                    <span aria-hidden="true">{`${from} → `}<b>{to}</b></span>
                    <span className="g-set-spoken">{t('manage.diff.fromTo', { from, to })}</span>
                  </>
                )}
              </span>
            </li>
          );
        })}
      </ul>
      <p className="g-set-window__foot">{t(forAll ? 'manage.backup.footAll' : 'manage.backup.footMine')}</p>
      {failed && <p className="g-set-window__box" data-tone="danger" role="alert">{t('manage.backup.failed')}</p>}
    </Modal>
  );
}
