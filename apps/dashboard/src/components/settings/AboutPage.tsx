/** [fork] Settings → Über HAPulse: version (tap copies it), what is new, and this fork's source. */

import { useState } from 'react';
import { ChevronRight, Copy, ExternalLink } from 'lucide-react';
import { ForkChangelogModal } from '../changelog/ForkChangelogModal';
import { useT } from '../../i18n/useT';
import { SettingsGroup } from './parts';
import { VERSION_TEXT, copyVersion } from './version';

const SOURCE = 'https://github.com/Muggedadscher/hapulse';

export function AboutPage() {
  const t = useT();
  const [open, setOpen] = useState(false);
  const [copied, setCopied] = useState(false);
  return (
    <SettingsGroup foot={t('settings.about.tagline')}>
      <button type="button" className="g-set-row" aria-label={`${t('settings.version.copyAria')}: ${VERSION_TEXT}`} onClick={() => void copyVersion().then(setCopied)}>
        <span className="g-set-row__label">{t('settings.tafel.version')}</span>
        <span className="g-set-row__value" role="status">{copied ? t('settings.version.copied') : VERSION_TEXT}</span>
        <Copy className="g-set-row__chevron" size={17} strokeWidth={2} aria-hidden="true" />
      </button>
      <button type="button" className="g-set-row" aria-haspopup="dialog" onClick={() => setOpen(true)}>
        <span className="g-set-row__label">{t('settings.about.whatsNew')}</span>
        <ChevronRight className="g-set-row__chevron" size={17} strokeWidth={2} aria-hidden="true" />
      </button>
      <a className="g-set-row" href={SOURCE} target="_blank" rel="noopener noreferrer">
        <span className="g-set-row__label">{t('settings.about.source')}</span>
        <ExternalLink className="g-set-row__chevron" size={17} strokeWidth={2} aria-hidden="true" />
      </a>
      <ForkChangelogModal open={open} onClose={() => setOpen(false)} mode="history" />
    </SettingsGroup>
  );
}
