/**
 * [fork] The window "Eigener Server": address and token of a Music Assistant that does not run in Home Assistant, built
 * like the one for Sentinel (nvr/components/NvrSetup.tsx), with a test. A saved one can be removed; that asks first.
 */

import { useState } from 'react';
import { Check, KeyRound, Link2, RefreshCw, Server } from 'lucide-react';
import { useT } from '../../i18n/useT';
import { useGlobalSettingsStore } from '../../stores/globalSettingsStore';
import { useConnectionStore } from '../../stores/connectionStore';
import { useSettingsStore } from '../../stores/settingsStore';
import { Modal } from '../ui/Modal';
import { musicAddressSuggestion } from './connections';
import { askMusicServer } from './connectionsStore';

type Probe = 'idle' | 'busy' | 'ok' | 'refused' | 'noAnswer';

export function MusicServerModal({ open, onClose }: { open: boolean; onClose: () => void }) {
  const t = useT();
  const [asking, setAsking] = useState(false);
  return (
    <Modal
      open={open}
      onClose={onClose}
      title={t('connections.ownServer')}
      icon={<Server size={18} strokeWidth={1.75} />}
    >
      <MusicServerForm onDone={onClose} onRemove={() => setAsking(true)} />
      <RemoveServer open={asking} onClose={() => setAsking(false)} onDone={onClose} />
    </Modal>
  );
}

function MusicServerForm({ onDone, onRemove }: { onDone: () => void; onRemove: () => void }) {
  const t = useT();
  const { maServerUrl, maToken } = useSettingsStore((s) => s.customization);
  const update = useSettingsStore((s) => s.updateCustomization);
  const { managed, shareSecrets } = useGlobalSettingsStore((s) => s.meta);
  const home = useConnectionStore((s) => s.url);
  const [url, setUrl] = useState(() => maServerUrl || musicAddressSuggestion(home));
  const [token, setToken] = useState(maToken ?? '');
  const [probe, setProbe] = useState<Probe>('idle');
  const complete = url.trim() !== '' && token.trim() !== '';
  const busy = probe === 'busy';

  const test = async () => {
    setProbe('busy');
    const answer = await askMusicServer(url.trim(), token.trim());
    setProbe(typeof answer === 'string' ? answer : 'ok');
  };
  const save = () => {
    update({ maServerUrl: url.trim(), maToken: token.trim() });
    onDone();
  };
  const probeText =
    probe === 'ok' ? t('connections.connected') : probe === 'refused' ? t('connections.own.refused') : probe === 'noAnswer' ? t('connections.own.noAnswer') : null;

  return (
    <>
      <form
        noValidate
        onSubmit={(e) => {
          e.preventDefault();
          if (complete && !busy) save();
        }}
      >
        <div className="nvr-setup__fields">
          <label className="nvr-setup__field">
            <span className="nvr-setup__label"><Link2 size={14} strokeWidth={2} />{t('glas.nvr.setup.address')}</span>
            <input
              className="nvr-input"
              type="url"
              inputMode="url"
              autoComplete="off"
              spellCheck={false}
              placeholder="http://192.0.2.10:8095"
              disabled={busy}
              value={url}
              onChange={(e) => { setUrl(e.target.value); setProbe('idle'); }}
            />
          </label>
          <p className="nvr-setup__hint nvr-setup__hint--inline">{t('connections.own.addressHint')}</p>
          <label className="nvr-setup__field">
            <span className="nvr-setup__label"><KeyRound size={14} strokeWidth={2} />{t('glas.nvr.setup.token')}</span>
            <input
              className="nvr-input data-font"
              type="password"
              autoComplete="off"
              spellCheck={false}
              disabled={busy}
              value={token}
              onChange={(e) => { setToken(e.target.value); setProbe('idle'); }}
            />
          </label>
          <p className="nvr-setup__hint nvr-setup__hint--inline">{t('connections.own.tokenHint')}</p>
          {probeText && <p className={`nvr-setup__probe nvr-setup__probe--${probe === 'ok' ? 'ok' : 'fail'}`} role="status">{probeText}</p>}
        </div>
        <div className="nvr-setup__actions g-set-window__actions">
          <button type="button" className="btn btn--ghost" disabled={!complete || busy} onClick={() => void test()}>
            <RefreshCw size={16} strokeWidth={1.75} className={busy ? 'nvr-spin' : undefined} />
            {t('nvr.setup.test')}
          </button>
          <button type="submit" className="btn btn--primary" disabled={!complete || busy}>
            <Check size={16} strokeWidth={2} />
            {t('nvr.setup.save')}
          </button>
        </div>
      </form>
      <p className="nvr-setup__hint">
        {t(shareSecrets ? 'glas.nvr.setup.storedShared' : managed ? 'glas.nvr.setup.storedManaged' : 'glas.nvr.setup.storedDevice')}
      </p>
      {maServerUrl && (
        <button type="button" className="g-set-window__remove" aria-haspopup="dialog" onClick={onRemove}>{t('connections.own.remove')}</button>
      )}
    </>
  );
}

function RemoveServer({ open, onClose, onDone }: { open: boolean; onClose: () => void; onDone: () => void }) {
  const t = useT();
  const update = useSettingsStore((s) => s.updateCustomization);
  return (
    <Modal
      open={open}
      onClose={onClose}
      title={t('connections.own.remove')}
      footer={(
        <div className="lock-confirm__actions">
          <button type="button" className="btn btn--secondary" onClick={onClose}>{t('globalSettings.cancel')}</button>
          <button
            type="button"
            className="btn btn--danger"
            onClick={() => {
              update({ maServerUrl: null, maToken: null });
              onDone();
            }}
          >
            {t('connections.own.remove')}
          </button>
        </div>
      )}
    >
      <p className="g-set-ask">{t('connections.own.removeHint')}</p>
    </Modal>
  );
}
