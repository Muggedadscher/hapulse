/** [fork] A search or filter that finds nothing, and the way out of it. Looks in styles/glas/automations.css. */

import { SearchX } from 'lucide-react';
import { useT } from '../../i18n/useT';

export function NoResults({ text, onReset }: { text: string; onReset: () => void }) {
  const t = useT();
  return (
    <div className="g-no-results" role="status">
      <SearchX size={44} strokeWidth={1.6} aria-hidden="true" />
      <strong>{t('devices.results.none')}</strong>
      <span>{text}</span>
      <button type="button" onClick={onReset}>{t('devices.results.reset')}</button>
    </div>
  );
}
