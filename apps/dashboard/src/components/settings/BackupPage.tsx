/**
 * [fork] Settings → Sicherung, for everybody who is no admin (an admin has the same rows under "Einstellungen für alle").
 */

import { isDefaultPersistenceAdapter } from '../../persistence';
import { useSettingsLocked } from '../../ha/managedHooks';
import { useT } from '../../i18n/useT';
import { useConnectionStore } from '../../stores/connectionStore';
import { SettingsGroup } from './parts';
import { useBackup } from './useBackup';

export function BackupPage() {
  const t = useT();
  const locked = useSettingsLocked();
  const backup = useBackup();
  const synced = useConnectionStore((s) => (s.mode === 'oauth' || s.mode === 'token') && !s.demo && s.status === 'connected');
  return (
    <>
      <SettingsGroup foot={t(locked ? 'globalSettings.backup.userOnlyHint' : 'manage.backup.foot')}>{backup.rows}</SettingsGroup>
      {backup.note}
      {/* the hosted build keeps the settings elsewhere (ha/settingsSync.ts) */}
      {isDefaultPersistenceAdapter() && (
        <p className="g-set-foot">{t(synced ? 'settings.backup.syncStatus.connected' : 'settings.backup.syncStatus.pending')}</p>
      )}
      {backup.window}
    </>
  );
}
