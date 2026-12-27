/**
 * [fork] The heading above a card of the overview, as in the native app (GLAS-DESIGN §4.3): the title in large type; when
 * it leads somewhere, the title itself is the button, with a chevron behind it. No symbol, unless its colour tells
 * something (a camera that does not record). While editing the heading only names the card.
 */

import type { ReactNode } from 'react';
import { ChevronRight } from 'lucide-react';
import { useUIStore } from '../../../stores/uiStore';

interface HomeCardHeadProps {
  title: string;
  id?: string | undefined;
  /** A symbol that tells what is wrong. */
  alert?: ReactNode;
  onOpen?: (() => void) | undefined;
  /** What opens is a window, not a page. */
  dialog?: boolean | undefined;
}

export function HomeCardHead({ title, id, alert, onOpen, dialog = false }: HomeCardHeadProps) {
  const editMode = useUIStore((s) => s.editMode);
  const content = (
    <>
      {alert && <span className="g-card-head__alert" aria-hidden="true">{alert}</span>}
      <span className="g-card-head__text" id={id}>{title}</span>
    </>
  );
  return (
    <div className="g-card-head g-card-head--home">
      <h2 className="g-card-head__title">
        {onOpen && !editMode ? (
          <button type="button" className="g-card-head__open" onClick={onOpen} aria-haspopup={dialog ? 'dialog' : undefined}>
            {content}
            <ChevronRight className="g-card-head__chevron" size={16} strokeWidth={2.5} aria-hidden="true" />
          </button>
        ) : content}
      </h2>
    </div>
  );
}
