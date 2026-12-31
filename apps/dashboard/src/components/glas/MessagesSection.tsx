/**
 * [fork] The messages from people in the house, sent by the house assistant (`push/client.ts`), on top of the
 * notifications: in the phone's sheet and the desktop's popover. Who, the whole text, when; a red dot while unread. The
 * newest three, then all. Deleted one by one, with × or by swiping, never all at once. As the app's `MessagesSection`
 * (`Shell/Frame.swift`).
 */

import { X } from 'lucide-react';
import type { PushMessage } from '../../push/client';
import { deletePushMessage } from '../../push/pushStore';
import { useToastStore } from '../../stores/toastStore';
import { useT } from '../../i18n/useT';
import { relativeTime } from '../security/roomUtils';
import { RowsMotion } from './RowsMotion';
import { SwipeRow } from './SwipeRow';

interface MessagesSectionProps {
  /** around the section, also while it is not there */
  rootRef: React.RefObject<HTMLElement | null>;
  messages: PushMessage[];
  total: number;
  onAll: () => void;
  /** The focus sits on the × of this row, which goes away. */
  onDelete?: (index: number) => void;
  /** in a sheet, which glides to its new height itself */
  sheet?: boolean;
}

export function MessagesSection({ rootRef, messages, total, onAll, onDelete, sheet = false }: MessagesSectionProps) {
  const t = useT();
  const remove = async (id: string) => {
    if (!(await deletePushMessage(id))) useToastStore.getState().push('glas.messages.deleteFailed');
  };
  if (total === 0) return null;
  return (
    <section className="g-msgs">
      <h3 className="g-msgs__title">{t('glas.messages.title')}</h3>
      <ul className="g-msgs__list">
        {messages.map((m, i) => (
          <SwipeRow key={m.id} label={t('glas.swipe.delete')} tone="del" width={104} onAction={() => void remove(m.id)}>
            <li className="g-msgs__row">
              <div className="g-msgs__body">
                <p className="g-msgs__from">
                  {!m.read && <span className="g-msgs__dot" role="img" aria-label={t('glas.messages.unread')} />}
                  {m.from}
                </p>
                <p className="g-msgs__text">{m.text}</p>
                <p className="g-msgs__time">{relativeTime(t, new Date(m.at).toISOString())}</p>
              </div>
              <button
                type="button"
                className="g-msgs__delete"
                aria-label={t('glas.messages.deleteOne', { name: m.from })}
                onClick={(e) => {
                  if (document.activeElement === e.currentTarget) onDelete?.(i);
                  void remove(m.id);
                }}
              >
                <X size={sheet ? 16 : 14} strokeWidth={sheet ? 2.5 : 2} aria-hidden="true" />
              </button>
            </li>
          </SwipeRow>
        ))}
        {total > messages.length && (
          <li className="g-msgs__row g-msgs__more">
            <button type="button" className="g-msgs__all" onClick={onAll}>
              {t('glas.messages.all', { total })}
            </button>
          </li>
        )}
      </ul>
      <RowsMotion of={rootRef} within=".g-msgs__list" order={messages.map((m) => m.id).join()} height={sheet ? 'sheet' : true} />
    </section>
  );
}
