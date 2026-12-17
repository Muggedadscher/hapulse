/**
 * Modal — portal-based dialog primitive.
 *
 * Features:
 * - createPortal to document.body
 * - Dimmed + blurred backdrop; click closes
 * - Esc key closes, focus moves in on open and back on close ([fork] by the Glas sheet runtime)
 * - aria-modal, role=dialog, aria-labelledby
 * - Page scroll locked while open
 * - [fork] Glas: a sheet below 900 px, a dialog from 900 px, a page inside another window
 * - prefers-reduced-motion: transitions disabled by CSS
 */

import React, { useRef, useId, useCallback } from 'react';
import { createPortal } from 'react-dom';
import { useGlasSheet } from '../glas/sheet/useGlasSheet'; // [fork] Glas sheets (docs/glas/PLAN-ETAPPE-3.md §3.1)
import { SheetContext } from '../glas/sheet/SheetContext'; // [fork]
import { SheetHeader } from '../glas/sheet/SheetHeader'; // [fork]
import { SheetGrabber } from '../glas/sheet/SheetGrabber'; // [fork]
import './Modal.css';

interface ModalProps {
  open: boolean;
  onClose: () => void;
  title: string;
  icon?: React.ReactNode;
  children: React.ReactNode;
  footer?: React.ReactNode;
  /** Extra class on the panel (e.g. a width modifier). */
  className?: string | undefined;
  /** [fork] second line under the title (K53). */
  subtitle?: string | undefined;
  /** [fork] false = the sheet never closes by dragging (alarm keypad, K51). */
  swipeToClose?: boolean | undefined;
  /** [fork] a new value while open swaps the content in place (K70). */
  contentKey?: string | undefined;
  /** [fork] where the focus goes back on close, if not to the trigger (K55). */
  returnFocus?: (() => HTMLElement | null) | undefined;
  /** [fork] 'inspector' = from 1100 px a panel at the right that leaves the page usable (K60). */
  presentation?: 'auto' | 'inspector' | undefined;
  /** [fork] a new value while open asks for the window again; one under another window comes up (K60). */
  requestKey?: number | undefined;
  /** [fork] before the title instead of the icon, also on the phone (the detail's state tile, K79). */
  lead?: React.ReactNode;
  /** [fork] at the end of the head (the detail's star, K79). */
  trailing?: React.ReactNode;
}

export function Modal({ open, onClose, title, icon, children, footer, className, subtitle, swipeToClose, contentKey, returnFocus, presentation, requestKey, lead, trailing }: ModalProps) { // [fork] Glas props
  const titleId = useId();
  const panelRef = useRef<HTMLDivElement>(null);
  // [fork] Glas: the sheet runtime moves the focus in and back (K55), listens for Esc once for all windows (K72) and
  // locks the page scroll by CSS (K63).
  const sheet = useGlasSheet({ open, onClose, swipeToClose, contentKey, returnFocus, presentation, requestKey, panelRef }); // [fork]

  const handleBackdropClick = useCallback(
    (e: React.MouseEvent<HTMLDivElement>) => {
      if (e.target === e.currentTarget) {
        onClose();
      }
    },
    [onClose]
  );

  if (!open) return null;

  return createPortal(
    <SheetContext.Provider value={sheet.context}>{/* [fork] the content knows its Glas window (pages, K48) */}
    <div
      className="modal-backdrop"
      onClick={handleBackdropClick}
      aria-hidden="false"
      ref={sheet.backdropRef} // [fork] Glas: the ghost closes the window animated (K47)
    >
      <div className="g-sheet-scrim" aria-hidden="true" />{/* [fork] */}
      <div
        className={`modal-panel${className ? ` ${className}` : ''}`}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        ref={panelRef}
        tabIndex={-1}
      >
        {!sheet.page && <SheetGrabber control={sheet.grabber} />}{/* [fork] */}
        <SheetHeader title={title} titleId={titleId} subtitle={subtitle} icon={icon} lead={lead} trailing={trailing} page={sheet.page} onClose={onClose} />{/* [fork] Glas head (K53) */}

        <div className="modal-body">
          {children}
        </div>

        {footer && (
          <div className="modal-footer">
            {footer}
          </div>
        )}
      </div>
    </div>
    </SheetContext.Provider>,
    document.body
  );
}
