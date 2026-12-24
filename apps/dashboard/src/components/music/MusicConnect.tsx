/**
 * [fork] The direct line to Music Assistant: with its address and token the queue can be put in another order, and covers it
 * alone can reach are found (lib/maArtwork.ts). Asked for in the queue's window.
 */

import { useState } from 'react';
import { Plug } from 'lucide-react';
import { useT } from '../../i18n/useT';
import { useSettingsStore } from '../../stores/settingsStore';

const orNull = (text: string) => (text.trim() === '' ? null : text.trim());

export function MusicConnect({ failed, onSaved }: { failed: boolean; onSaved: () => void }) {
  const t = useT();
  const { maServerUrl, maToken } = useSettingsStore((s) => s.customization);
  const updateCustomization = useSettingsStore((s) => s.updateCustomization);
  const [open, setOpen] = useState(false);
  const [url, setUrl] = useState(maServerUrl ?? '');
  const [token, setToken] = useState(maToken ?? '');
  return (
    <div className="g-mus-connect">
      <button type="button" className="g-mus-connect__toggle" onClick={() => setOpen(!open)} aria-expanded={open}>
        <Plug size={16} strokeWidth={1.75} aria-hidden="true" />
        {t(failed ? 'music.queue.connect.failed' : 'music.queue.connect.prompt')}
      </button>
      {open && (
        <form
          className="g-mus-connect__form"
          onSubmit={(e) => {
            e.preventDefault();
            updateCustomization({ maServerUrl: orNull(url), maToken: orNull(token) });
            setOpen(false);
            onSaved();
          }}
        >
          <p className="g-mus-connect__hint">{t('music.queue.connect.hint')}</p>
          <input type="url" className="g-mus-connect__input" placeholder="http://homeassistant.local:8095" value={url} onChange={(e) => setUrl(e.target.value)} aria-label={t('music.queue.connect.urlLabel')} />
          <input type="password" className="g-mus-connect__input" autoComplete="off" placeholder={t('music.queue.connect.tokenLabel')} value={token} onChange={(e) => setToken(e.target.value)} aria-label={t('music.queue.connect.tokenLabel')} />
          <button type="submit" className="btn btn--primary g-mus-connect__save">{t('music.queue.connect.save')}</button>
        </form>
      )}
    </div>
  );
}
