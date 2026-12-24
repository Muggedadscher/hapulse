/**
 * [fork] "Wo soll es spielen?", as Apple's AirPlay window: who plays together, each with its volume, and where the music can
 * move to. While nothing plays it chooses the speaker the page is about.
 */

import { ArrowRight, Check, ChevronRight } from 'lucide-react';
import { groupLeader, musicCall, musicCompanions, musicMoves } from '@hapulse/core';
import type { MusicCompanion, Speaker } from '@hapulse/core';
import { useT } from '../../i18n/useT';
import { Modal } from '../ui/Modal';
import { MusicHeading, MusicPlainRow, SpeakerIcon, SpeakerVolume, SpeakerWords } from './MusicParts';
import type { MusicModel } from './useMusic';

interface PlacesProps {
  music: MusicModel;
  open: boolean;
  onClose: () => void;
}

export function MusicPlacesWindow({ music, open, onClose }: PlacesProps) {
  const t = useT();
  return (
    <Modal open={open} onClose={onClose} title={t('music.place.title')} className="g-mus-window">
      {music.head && <Places head={music.head} music={music} onClose={onClose} />}
    </Modal>
  );
}

function Places({ head, music, onClose }: { head: Speaker; music: MusicModel; onClose: () => void }) {
  const t = useT();
  const companions = musicCompanions(head, music.all).filter((c) => !c.speaker.hidden || c.joined);
  const moves = musicMoves(head, music.shown, companions);
  // with neither, or while nothing plays: which speaker the page is about
  const others = moves.length === 0 ? music.players : [];
  const go = (then: () => void) => () => {
    onClose();
    then();
  };
  return (
    <div className="g-mus-places">
      {companions.length > 0 && <Together head={head} companions={companions} music={music} />}
      {moves.length > 0 && (
        <section className="g-mus-section">
          <MusicHeading title={t('music.place.move')} />
          <ul className="g-mus-list">
            {moves.map((s) => (
              <MusicPlainRow key={s.id} icon={<SpeakerIcon speaker={s} size={20} />} name={s.name} end={<ArrowRight size={18} strokeWidth={2} aria-hidden="true" />} onOpen={go(() => music.move(head, s))} />
            ))}
          </ul>
          <p className="g-mus-foot">{t('music.place.moveHint')}</p>
        </section>
      )}
      {others.length > 0 && (
        <section className="g-mus-section">
          <MusicHeading title={t('music.place.choose')} />
          <ul className="g-mus-list">
            {others.map((s) => (
              <MusicPlainRow key={s.id} icon={<SpeakerIcon speaker={s} size={20} />} name={s.name} end={<ChevronRight size={18} strokeWidth={2} aria-hidden="true" />} onOpen={go(() => music.choose(s))} />
            ))}
          </ul>
        </section>
      )}
    </div>
  );
}

function Together({ head, companions, music }: { head: Speaker; companions: MusicCompanion[]; music: MusicModel }) {
  const t = useT();
  const joined = companions.filter((c) => c.joined).length;
  const leads = groupLeader(head) === head.lead.entity.entity_id;
  return (
    <section className="g-mus-section">
      <MusicHeading title={t('music.place.together')} count={joined > 0 ? t('music.place.count', { count: joined + 1 }) : undefined} />
      <ul className="g-mus-list">
        <PlaceRow speaker={head} on line={joined > 0 ? t(leads ? 'music.place.leads' : 'music.place.joined') : undefined} music={music} />
        {companions.map((c) => (
          <PlaceRow key={c.speaker.id} speaker={c.speaker} on={c.joined} line={c.joined ? t('music.place.joined') : undefined} music={music} onToggle={() => music.send(musicCall.toggleCompanion(c, head))} />
        ))}
      </ul>
    </section>
  );
}

function PlaceRow({ speaker, on, line, music, onToggle }: { speaker: Speaker; on: boolean; line: string | undefined; music: MusicModel; onToggle?: () => void }) {
  return (
    <li className="g-mus-row" data-speaker={speaker.id}>
      <button type="button" role="checkbox" aria-checked={on} aria-disabled={!onToggle} className="g-mus-row__main" onClick={onToggle}>
        <SpeakerWords speaker={speaker} line={line} />
        <span className="g-mus-check" aria-hidden="true"><Check size={15} strokeWidth={3} /></span>
      </button>
      {on && <SpeakerVolume speaker={speaker} send={music.send} />}
    </li>
  );
}
