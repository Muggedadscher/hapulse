/**
 * [fork] Date + time picker in HAPulse's Modal primitive; the content comes from
 * the shared package (useDatePicker), the check mark in the head goes there (as in the app).
 */
import React from 'react';
import { Calendar, Check } from 'lucide-react';
import { useDatePicker } from '@sentinel-nvr/web/ui';
import { Modal } from '../../components/ui/Modal';
import { useT } from '../../i18n/useT';

export function DatePickerModal({ open, dayStart, timeTs, oldestAllowed, onGo, onClose }: {
  open: boolean; dayStart: number; timeTs: number; oldestAllowed: number;
  onGo: (dayStart: number, time: string | null) => void; onClose: () => void;
}) {
  const t = useT();
  const { content, submit } = useDatePicker({ dayStart, timeTs, oldestAllowed, onGo });
  return (
    <Modal
      open={open}
      onClose={onClose}
      title={t('nvr.date.title')}
      icon={<Calendar size={18} strokeWidth={1.75} />}
      className="nvr-date-panel"
      trailing={
        <button type="button" className="g-sched-done" aria-label={t('nvr.date.go')} onClick={submit}>
          <span className="g-sched-done__circle" aria-hidden="true">
            <Check size={18} strokeWidth={2.5} />
          </span>
        </button>
      }
    >
      {content}
    </Modal>
  );
}
