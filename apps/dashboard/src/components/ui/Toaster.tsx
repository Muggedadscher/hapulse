/**
 * [fork] Renders the toast stack (stores/toastStore) above the mobile tab bar. Glas (plan
 * docs/glas/PLAN-ETAPPE-2.md §3.7): a failure is an alert; what was done (`toast.done`) is told politely, with the cover it is
 * about, and goes by itself.
 */

import { X } from 'lucide-react';
import { useToastStore } from '../../stores/toastStore';
import { useT } from '../../i18n/useT';
import { Cover } from '../music/Cover';
import './Toaster.css';

export function Toaster() {
  const toasts = useToastStore((s) => s.toasts);
  const dismiss = useToastStore((s) => s.dismiss);
  const t = useT();
  return (
    <div className="toaster">
      {toasts.map((toast) => (toast.done ? (
        <div key={toast.id} className="toaster__item toaster__item--done" role="status">
          <Cover url={toast.done.cover} size={16} />
          <span className="toaster__text">{t(toast.key, toast.vars)}</span>
        </div>
      ) : (
        <div key={toast.id} className="toaster__item" role="alert">
          <span className="toaster__text">{t(toast.key, toast.vars)}</span>
          <button
            type="button"
            className="toaster__close"
            aria-label={t('toast.dismiss')}
            onClick={() => dismiss(toast.id)}
          >
            <X size={16} strokeWidth={2} />
          </button>
        </div>
      )))}
    </div>
  );
}
