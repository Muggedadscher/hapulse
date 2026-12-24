/**
 * [fork] The window behind the chip "Medien": the speakers in use, with their volume, then the others; from there on to the
 * page. A speaker with several entities stands there once, as on the page. Looks in styles/glas/music.css.
 */

import { ChevronRight, Music, Music2 } from 'lucide-react';
import { useNavigate } from 'react-router';
import { orderSpeakers, speakerActive, speakerAvailable } from '@hapulse/core';
import type { Speaker } from '@hapulse/core';
import { sendSpeakerCalls } from '../../../ha/music';
import { useT } from '../../../i18n/useT';
import { MusicPlainRow, SpeakerRow } from '../../music/MusicParts';
import { useSpeakers } from '../../music/useMusic';
import { useFormatNumber } from '../../music/words';
import { EmptyState } from '../../ui/EmptyState';
import { Modal } from '../../ui/Modal';
import { useChipWindow } from '../chipLabels';

interface MediaModalProps {
  open: boolean;
  onClose: () => void;
}

export function MediaModal({ open, onClose }: MediaModalProps) {
  const t = useT();
  const subtitle = useChipWindow('media', open);
  return (
    <Modal open={open} onClose={onClose} title={t('home.chipmodals.media.title')} subtitle={subtitle} icon={<Music2 size={20} strokeWidth={1.75} />} className="g-mus-window">
      <MediaLists onClose={onClose} />
    </Modal>
  );
}

function MediaLists({ onClose }: { onClose: () => void }) {
  const t = useT();
  const navigate = useNavigate();
  const speakers = useSpeakers().filter((s) => !s.hidden);
  if (speakers.length === 0) {
    return <EmptyState icon={<Music2 size={32} strokeWidth={1.5} />} title={t('home.chipmodals.media.emptyTitle')} description={t('home.chipmodals.media.emptyDescription')} />;
  }
  return (
    <div className="g-mus-media">
      <MediaGroup title={t('home.chipmodals.media.activeLabel')} speakers={orderSpeakers(speakers.filter(speakerActive))} />
      <MediaGroup title={t('home.chipmodals.media.idleLabel')} speakers={speakers.filter((s) => speakerAvailable(s) && !speakerActive(s))} />
      <ul className="g-mus-list">
        <MusicPlainRow
          icon={<Music size={20} strokeWidth={1.75} aria-hidden="true" />}
          name={t('home.chipmodals.media.footerLink')}
          end={<ChevronRight size={18} strokeWidth={2} aria-hidden="true" />}
          onOpen={() => {
            onClose();
            void navigate('/music');
          }}
        />
      </ul>
    </div>
  );
}

function MediaGroup({ title, speakers }: { title: string; speakers: Speaker[] }) {
  const number = useFormatNumber();
  if (speakers.length === 0) return null;
  return (
    <section>
      <div className="g-mus-media__head"><h3>{title}</h3><span>{number(speakers.length)}</span></div>
      <ul className="g-mus-list">{speakers.map((s) => <SpeakerRow key={s.id} speaker={s} send={(calls) => sendSpeakerCalls([calls].flat())} volume />)}</ul>
    </section>
  );
}
