/**
 * [fork] WasteCard — the Home overview's "Waste collection" card.
 *
 * A row per bin with its colour dot, name and date and the countdown, the next
 * pickup first and stressed (docs/GLAS-DESIGN.md §7.14). Every row opens
 * {@link WasteBinModal} with that bin's upcoming dates, the title a window with all bins. Looks in styles/glas/home-lists.css.
 *
 * The card is intentionally thin — detection/de-duplication happens in
 * `@hapulse/core` (`detectWasteBins`) and is passed in as `bins`; Home hides the
 * whole section when there are none, so this component never renders empty.
 */

import React, { useState } from 'react';
import { ChevronRight, Trash2 } from 'lucide-react';
import type { WasteBin } from '@hapulse/core';
import { Card } from '../ui/Card';
import { Modal } from '../ui/Modal';
import { HomeCardHead } from '../glas/home/HomeCardHead'; // [fork]
import { useT, useLocale } from '../../i18n/useT';
import { WasteBinModal } from './WasteBinModal';
import { wasteTone, formatWasteDate, countdownLabel } from './wasteDisplay';
import './WasteCard.css';

interface WasteCardProps {
  bins: WasteBin[];
}

/** The bins, the next pickup first; a tap opens a bin's dates. `level`: beside other cards as many as end on their line. */
function WasteRows({ bins, level = false, onOpen }: { bins: WasteBin[]; level?: boolean; onOpen: (bin: WasteBin) => void }) {
  const t = useT();
  const locale = useLocale();
  const refYear = new Date().getFullYear();
  return (
    <ul className="g-waste" data-level={level ? 'rows' : undefined} data-level-least={level ? 3 : undefined}>
      {bins.map((bin, i) => {
        const date = bin.nextDate ? formatWasteDate(bin.nextDate, locale, refYear) : null;
        const countdown = countdownLabel(bin.daysTo, t);
        return (
          <li key={bin.entityId}>
            <button
              type="button"
              className="g-waste__row"
              data-next={i === 0 ? '' : undefined}
              onClick={() => onOpen(bin)}
              aria-haspopup="dialog"
            >
              <span className="g-waste__dot" data-tone={wasteTone(bin.name, bin.icon)} aria-hidden="true" />
              <span className="g-waste__line">
                <span className="g-waste__body">
                  <span className="g-waste__text">
                    <span className="g-waste__name">{bin.name}</span>
                    {date && <span className="g-waste__date">{date}</span>}
                  </span>
                  {countdown && <span className="g-waste__count">{countdown}</span>}
                </span>
                <ChevronRight className="g-waste__chev" size={16} strokeWidth={2.25} aria-hidden="true" />
              </span>
            </button>
          </li>
        );
      })}
    </ul>
  );
}

export function WasteCard({ bins }: WasteCardProps) {
  const t = useT();
  const [openBin, setOpenBin] = useState<WasteBin | null>(null);
  const [allOpen, setAllOpen] = useState(false);

  if (bins.length === 0) return null; // Home already hides the section; belt & braces.

  return (
    <Card className="waste-card">
      <HomeCardHead title={t('waste.title')} onOpen={() => setAllOpen(true)} dialog />
      <WasteRows bins={bins} level onOpen={setOpenBin} />
      <WasteBinModal bin={openBin} onClose={() => setOpenBin(null)} />
      <WasteAllModal bins={bins} open={allOpen} onClose={() => setAllOpen(false)} />
    </Card>
  );
}

/** Every bin with its next date, however few the card has room for (Jannick, 30.12.2026). */
function WasteAllModal({ bins, open, onClose }: { bins: WasteBin[]; open: boolean; onClose: () => void }) {
  const t = useT();
  const [openBin, setOpenBin] = useState<WasteBin | null>(null);
  return (
    <Modal open={open} onClose={onClose} title={t('waste.title')} icon={<Trash2 size={18} strokeWidth={1.75} />}>
      <div className="waste-all">
        <WasteRows bins={bins} onOpen={setOpenBin} />
      </div>
      <WasteBinModal bin={openBin} onClose={() => setOpenBin(null)} />
    </Modal>
  );
}
