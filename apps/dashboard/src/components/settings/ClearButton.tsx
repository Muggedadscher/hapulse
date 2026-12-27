/** [fork] The × in a name's field that empties it; its parent is `position: relative`. */

import { X } from 'lucide-react';
import { useT } from '../../i18n/useT';

export function ClearButton({ onClick }: { onClick: () => void }) {
  const t = useT();
  return (
    <button type="button" className="g-set-clear" aria-label={t('manage.device.clear')} onClick={onClick}>
      <span className="g-set-clear__disc">
        <X size={12} strokeWidth={3} aria-hidden="true" />
      </span>
    </button>
  );
}
