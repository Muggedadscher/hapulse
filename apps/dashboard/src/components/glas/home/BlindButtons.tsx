/**
 * [fork] Open, Stop, Close as round buttons; what a blind already is cannot be asked again (the native app's
 * `BlindButtons`). `name` says which blind, where several stand below each other.
 */

import { ChevronDown, ChevronUp, Square } from 'lucide-react';
import { useT } from '../../../i18n/useT';
import type { TKey } from '../../../i18n/useT';

export type BlindService = 'open_cover' | 'stop_cover' | 'close_cover';

interface BlindButtonsProps {
  canOpen: boolean;
  canClose: boolean;
  /** Accessible name of the group. */
  label: string;
  name?: string | undefined;
  onRun: (service: BlindService) => void;
}

export function BlindButtons({ canOpen, canClose, label, name, onRun }: BlindButtonsProps) {
  const t = useT();
  const words = (one: TKey, all: TKey) => (name ? `${t(one)}: ${name}` : t(all));
  return (
    <div className="g-round-row" role="group" aria-label={label}>
      <button type="button" className="g-round" disabled={!canOpen} onClick={() => onRun('open_cover')} aria-label={words('cards.cover.open', 'home.blinds.openAria')}>
        <ChevronUp size={22} strokeWidth={2} aria-hidden="true" />
      </button>
      <button type="button" className="g-round" onClick={() => onRun('stop_cover')} aria-label={words('cards.cover.stop', 'home.blinds.stopAria')}>
        <Square size={15} strokeWidth={2.25} aria-hidden="true" />
      </button>
      <button type="button" className="g-round" disabled={!canClose} onClick={() => onRun('close_cover')} aria-label={words('cards.cover.close', 'home.blinds.closeAria')}>
        <ChevronDown size={22} strokeWidth={2} aria-hidden="true" />
      </button>
    </div>
  );
}
