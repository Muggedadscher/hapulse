/**
 * [fork] Settings → Einstellungen für alle (admins), as the app's: whether one admin's settings hold for the whole home
 * (activated once, for good), what new users start with, and the settings as a file. The tokens are shared under
 * "Verbindungen".
 */

import { useEffect, useMemo, useState } from 'react';
import { Check, Info, Star, User, Users } from 'lucide-react';
import { activateGlobalSettings, updateUserDefaults } from '../../ha/globalSettings';
import { useLocale, useT } from '../../i18n/useT';
import { useConnectionStore } from '../../stores/connectionStore';
import { useEntityStore } from '../../stores/entityStore';
import { useGlobalSettingsStore } from '../../stores/globalSettingsStore';
import { Card } from '../ui/Card';
import { Modal } from '../ui/Modal';
import { LinksDrawing, useDrawnLines } from './LinksDrawing';
import { SettingsGroup } from './parts';
import { RowText, useBackup } from './useBackup';
import './GlobalSettings.css';

export function EveryonePage() {
  const t = useT();
  const managed = useGlobalSettingsStore((s) => s.meta.managed);
  const loaded = useGlobalSettingsStore((s) => s.loaded);
  const writeError = useGlobalSettingsStore((s) => s.writeError);
  const connected = useConnectionStore((s) => s.status === 'connected' && !s.demo);
  const [asking, setAsking] = useState(false);
  const [otherAdmin, setOtherAdmin] = useState(false);
  const [defaults, setDefaults] = useState<'idle' | 'busy' | 'done' | 'failed'>('idle');
  const backup = useBackup();

  const shareDefaults = async () => {
    setDefaults('busy');
    backup.clear();
    try {
      await updateUserDefaults();
      setDefaults('done');
    } catch (err) {
      console.warn('[HAPulse] saving the start of new users failed:', err);
      setDefaults('failed');
    }
  };

  return (
    <>
      <section className="settings-page__section g-set-group">
        <EveryoneHead managed={managed} />
        {otherAdmin && <p className="g-set-foot" role="status">{t('globalSettings.admin.exists')}</p>}
        {writeError && <p className="g-set-foot" data-tone="danger" role="alert">{t('globalSettings.admin.writeError')}</p>}
      </section>
      {!managed && (
        <button
          type="button"
          className="btn btn--primary g-set-wide"
          aria-haspopup="dialog"
          disabled={!connected || !loaded}
          onClick={() => setAsking(true)}
        >
          {t('manage.all.activate')}
        </button>
      )}
      <SettingsGroup foot={managed ? `${t('manage.all.foot')} ${t('manage.backup.foot')}` : t('manage.backup.foot')}>
        {managed && (
          <button
            type="button"
            className="g-set-row g-set-row--two"
            data-defaults={defaults}
            disabled={!connected || defaults === 'busy'}
            onClick={() => void shareDefaults()}
          >
            <RowText icon={Star} title={t('manage.all.defaults')} sub={t(defaults === 'done' ? 'globalSettings.admin.defaultsDone' : 'manage.all.defaultsSub')} />
            {defaults === 'done' && <Check className="g-set-row__done" size={20} strokeWidth={2.4} aria-hidden="true" />}
          </button>
        )}
        {backup.rows}
      </SettingsGroup>
      <span className="g-set-spoken" role="status">{defaults === 'done' ? t('globalSettings.admin.defaultsDone') : ''}</span>
      {defaults === 'failed' && <p className="g-set-note" data-tone="danger" role="alert">{t('manage.backup.failed')}</p>}
      {backup.note}
      {backup.window}
      <ActivateWindow open={asking} onClose={() => setAsking(false)} onDone={(mine) => setOtherAdmin(!mine)} />
    </>
  );
}

/** "Heute, 00:12", "Montag, 21. Dezember, 08:46" */
function useChangedAt(iso: string | null): string {
  const t = useT();
  const locale = useLocale();
  const at = iso ? new Date(iso) : null;
  if (!at || Number.isNaN(at.getTime())) return '';
  const now = new Date();
  const yesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1);
  const day =
    at.toDateString() === now.toDateString() ? t('door.act.today')
      : at.toDateString() === yesterday.toDateString() ? t('door.act.yesterday')
        : new Intl.DateTimeFormat(locale, { weekday: 'long', day: 'numeric', month: 'long' }).format(at);
  return `${day}, ${new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit' }).format(at)}`;
}

/** HAPulse and who lives in the home: lines run to everybody while one admin's settings hold for all. */
function EveryoneHead({ managed }: { managed: boolean }) {
  const t = useT();
  const { updatedAt, updatedBy } = useGlobalSettingsStore((s) => s.meta);
  const changed = useChangedAt(updatedAt);
  const me = useConnectionStore((s) => s.currentUser?.name ?? '');
  const names = useEntityStore((s) =>
    Object.keys(s.entities).filter((id) => id.startsWith('person.')).sort().slice(0, 4)
      .map((id) => `${id}\t${s.entities[id]!.attributes.friendly_name ?? id}`).join('\n'));
  const people = useMemo(
    () => (names ? names.split('\n').map((l) => ({ id: l.split('\t')[0]!, name: l.split('\t')[1]! })) : [{ id: 'me', name: me }]),
    [names, me],
  );
  const drawn = useDrawnLines(managed ? people.map((p) => p.id) : []);
  const line = !managed ? t('manage.all.offText') : changed && updatedBy?.name ? t('manage.all.changed', { date: changed, name: updatedBy.name }) : null;
  return (
    <Card className="g-set-head">
      <LinksDrawing drawn={drawn} nodes={people.map((p) => ({ ...p, link: managed ? 'line' : 'dotted' }))} />
      <p className="g-set-head__title">{t(managed ? 'manage.all.on' : 'manage.all.off')}</p>
      {line && <p className="g-set-head__note">{line}</p>}
    </Card>
  );
}

/** "Für alle übernehmen?": what everybody shares from then on, what stays one's own, and that there is no way back. */
function ActivateWindow({ open, onClose, onDone }: { open: boolean; onClose: () => void; onDone: (mine: boolean) => void }) {
  const t = useT();
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  useEffect(() => { if (open) setFailed(false); }, [open]);

  const activate = async () => {
    setBusy(true);
    setFailed(false);
    try {
      const outcome = await activateGlobalSettings({ shareSecrets: false });
      onDone(outcome === 'activated');
      onClose();
    } catch (err) {
      console.warn('[HAPulse] global settings action failed:', err);
      setFailed(true);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Modal
      open={open}
      onClose={() => { if (!busy) onClose(); }}
      title={t('globalSettings.confirm.title')}
      footer={(
        <div className="global-admin__actions">
          <button type="button" className="btn btn--primary" disabled={busy} onClick={() => void activate()}>{t('globalSettings.confirm.ok')}</button>
        </div>
      )}
    >
      <ul className="g-set-window__list">
        <li className="g-set-row g-set-row--two"><RowText icon={Users} title={t('manage.all.same')} sub={t('manage.all.sameList')} /></li>
        <li className="g-set-row g-set-row--two"><RowText icon={User} title={t('manage.all.own')} sub={t('manage.all.ownList')} /></li>
      </ul>
      <p className="g-set-window__box" data-tone={failed ? 'danger' : 'warn'} role={failed ? 'alert' : undefined}>
        {!failed && <Info size={18} strokeWidth={2} aria-hidden="true" />}
        <span>{t(failed ? 'globalSettings.admin.failed' : 'manage.all.warn')}</span>
      </p>
    </Modal>
  );
}
