/** [fork] Settings → Sicherung: export and import of the settings, as upstream's section had it, now a page (draft 2). */

import { useRef, useState } from 'react';
import type { ChangeEvent } from 'react';
import { useShallow } from 'zustand/react/shallow';
import { Download, Upload } from 'lucide-react';
import type { Locale } from '@hapulse/core';
import { useSettingsStore } from '../../stores/settingsStore';
import { useConnectionStore } from '../../stores/connectionStore';
import { useIsManaged, useSettingsLocked } from '../../ha/managedHooks';
import { isDefaultPersistenceAdapter } from '../../persistence';
import { THEME_NAMES } from '../../theme/themes';
import { useT } from '../../i18n/useT';
import type { TFunction } from '../../i18n/useT';
import { SettingsGroup } from './parts';

const VALID_THEMES = new Set<string>([...THEME_NAMES, 'dusk', 'dawn', 'midnight', 'sage']);

function validateImport(data: unknown, t: TFunction): string | null {
  if (typeof data !== 'object' || data === null) return t('settings.backup.error.notObject');
  const d = data as Record<string, unknown>;
  if (d['theme'] !== undefined && !VALID_THEMES.has(String(d['theme']))) {
    return t('settings.backup.error.invalidTheme', { theme: String(d['theme']), validThemes: THEME_NAMES.join(', ') });
  }
  if (d['mode'] !== undefined && !['light', 'dark', 'auto'].includes(String(d['mode']))) {
    return t('settings.backup.error.invalidMode', { mode: String(d['mode']) });
  }
  if (d['accentHue'] !== undefined && typeof d['accentHue'] !== 'number') {
    return t('settings.backup.error.invalidAccentHue');
  }
  if (d['customization'] !== undefined) {
    const c = d['customization'] as Record<string, unknown>;
    if (!Array.isArray(c['roomOrder'])) return t('settings.backup.error.invalidRoomOrder');
    if (!Array.isArray(c['hiddenRooms'])) return t('settings.backup.error.invalidHiddenRooms');
    if (!Array.isArray(c['hiddenEntities'])) return t('settings.backup.error.invalidHiddenEntities');
    if (typeof c['entityOverrides'] !== 'object' || c['entityOverrides'] === null || Array.isArray(c['entityOverrides'])) {
      return t('settings.backup.error.invalidEntityOverrides');
    }
  }
  return null;
}

export function BackupPage() {
  const t = useT();
  const { exportSettings, importSettings } = useSettingsStore(
    useShallow((s) => ({ exportSettings: s.exportSettings, importSettings: s.importSettings }))
  );
  const applyUser = useSettingsStore((s) => s.applyUser);
  const locked = useSettingsLocked();
  const managed = useIsManaged();
  const { connMode, connDemo, connStatus } = useConnectionStore(
    useShallow((s) => ({ connMode: s.mode, connDemo: s.demo, connStatus: s.status }))
  );

  // Open-source only: the hosted build syncs settings via Supabase instead
  // (see ha/settingsSync.ts) — never show this line there.
  const showHASyncStatus = isDefaultPersistenceAdapter();
  const haSyncConnected = (connMode === 'oauth' || connMode === 'token') && !connDemo && connStatus === 'connected';

  const [importError, setImportError] = useState<string | null>(null);
  const [importSuccess, setImportSuccess] = useState(false);
  const fileInputRef = useRef<HTMLInputElement>(null);

  function handleExport() {
    const json = exportSettings();
    const blob = new Blob([json], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = 'hapulse-settings.json';
    a.click();
    URL.revokeObjectURL(url);
  }

  function handleImportClick() {
    setImportError(null);
    setImportSuccess(false);
    fileInputRef.current?.click();
  }

  function handleFileChange(e: ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = (ev) => {
      const text = ev.target?.result;
      if (typeof text !== 'string') {
        setImportError(t('settings.backup.error.readFail'));
        return;
      }
      let parsed: unknown;
      try {
        parsed = JSON.parse(text);
      } catch {
        setImportError(t('settings.backup.error.invalidJson'));
        return;
      }
      const error = validateImport(parsed, t);
      if (error) {
        setImportError(error);
        return;
      }
      // Under global management: a non-admin imports only their own (USER) settings;
      // an admin's import changes the shared settings for everybody, so ask first.
      if (locked) {
        const d = parsed as { language?: unknown; userName?: unknown; customization?: Record<string, unknown> };
        const c = d.customization ?? {};
        applyUser({
          ...(typeof d.language === 'string' ? { language: d.language as Locale | 'auto' } : {}),
          ...(typeof d.userName === 'string' ? { userName: d.userName } : {}),
          ...(Array.isArray(c['favorites']) ? { favorites: c['favorites'] as string[] } : {}),
          ...(typeof c['libraryPlayerId'] === 'string' ? { libraryPlayerId: c['libraryPlayerId'] } : {}),
          ...(typeof c['detailHistoryRange'] === 'string' ? { detailHistoryRange: c['detailHistoryRange'] } : {}),
        });
      } else {
        if (managed && !window.confirm(t('globalSettings.backup.adminConfirm'))) return;
        importSettings(text);
      }
      setImportError(null);
      setImportSuccess(true);
    };
    reader.readAsText(file);
    e.target.value = '';
  }

  return (
    <SettingsGroup>
        <p className="backup-hint">
          {t('settings.backup.hint')}
        </p>
        {locked && <p className="backup-hint">{t('globalSettings.backup.userOnlyHint')}</p>}
        <div className="backup-row">
          <button type="button" className="btn btn--secondary" onClick={handleExport}>
            <Download size={15} strokeWidth={1.75} />
            {t('settings.backup.exportBtn')}
          </button>
          <button type="button" className="btn btn--ghost" onClick={handleImportClick}>
            <Upload size={15} strokeWidth={1.75} />
            {t('settings.backup.importBtn')}
          </button>
          <input
            ref={fileInputRef}
            type="file"
            accept="application/json,.json"
            className="file-input-hidden"
            onChange={handleFileChange}
            aria-label={t('settings.backup.importFileAria')}
            tabIndex={-1}
          />
        </div>
        {importError && <p className="import-error" role="alert">{importError}</p>}
        {importSuccess && (
          <p role="status">
            {t('settings.backup.importSuccess')}
          </p>
        )}
        {showHASyncStatus && (
          <p className="backup-hint g-set-sync">
            {haSyncConnected
              ? t('settings.backup.syncStatus.connected')
              : t('settings.backup.syncStatus.pending')}
          </p>
        )}
    </SettingsGroup>
  );
}
