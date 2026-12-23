/**
 * [fork] Confirmation (and code entry) for lock actions.
 *
 * Unlocking a door is never a single accidental tap: every unlock asks first;
 * locking asks only when the lock needs a code. The
 * dialog stays open when HA rejects the call (wrong code), the error itself is
 * shown by callService's toast.
 */

import React, { useCallback, useRef, useState } from 'react';
import { Lock, LockOpen } from 'lucide-react';
import type { HassEntity } from '@hapulse/core';
import { Modal } from '../ui/Modal';
import { callService } from '../../ha/service';
import { openDoorLock } from '../../door/doorActions'; // [fork]
import { useT } from '../../i18n/useT';
import { useEntityName } from '../../lib/entityName';
import { lockCodeIsNumeric, lockNeedsCode, lockNeedsDialog } from './lockLogic';
import { shake } from '../glas/sheet/shake';
import './LockConfirm.css';

const stopBubble = (e: React.SyntheticEvent) => e.stopPropagation();

/** [fork] `open` = HA `lock.open` (door opener / latch, the doorbell's "Öffnen"); asks like unlock. */
export type LockService = 'lock' | 'unlock' | 'open';

/** [fork] Own words for one caller (the doorbell asks "Haustür öffnen?") and a callback once HA accepted the call. */
export interface LockRequestOptions {
  title?: string;
  question?: string;
  confirm?: string;
  onDone?: () => void;
}

interface Request {
  service: LockService;
  entities: HassEntity[];
  opts?: LockRequestOptions | undefined;
}

function LockConfirmDialog({ request, onClose }: { request: Request; onClose: () => void }) {
  const t = useT();
  const nameOf = useEntityName();
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const codeRef = useRef<HTMLInputElement>(null);
  const { service, entities, opts } = request;
  const withCode = entities.some(lockNeedsCode);
  const numeric = withCode && entities.filter(lockNeedsCode).every(lockCodeIsNumeric);
  const unlock = service !== 'lock'; // open asks and looks like unlock

  const confirm = useCallback(async () => {
    if (busy || (withCode && !code)) return;
    setBusy(true);
    const results = await Promise.allSettled(
      entities.map((e) =>
        // [fork] the front-door controller's opener opens with its own action, so the activity knows who (door/doorActions.ts)
        (unlock && !lockNeedsCode(e) ? openDoorLock(e.entity_id) : null)
          ?? callService('lock', service, lockNeedsCode(e) ? { code } : {}, { entity_id: e.entity_id }),
      ),
    );
    setBusy(false);
    if (results.every((r) => r.status === 'fulfilled')) {
      onClose();
      opts?.onDone?.();
    } else {
      setCode('');
      shake(codeRef.current); // Glas only: a wrong code shakes the field (docs/glas/PLAN-ETAPPE-3.md K56)
    }
  }, [busy, withCode, code, entities, service, unlock, onClose, opts]);

  // [fork] unlocking is always one lock since "Alle entriegeln" is gone (F98: a door opener looks like any lock)
  const question = opts?.question ?? (
    unlock || entities.length === 1
      ? t(unlock ? 'security.locks.confirmUnlockOne' : 'security.locks.confirmLockOne', { name: nameOf(entities[0]!) })
      : t('security.locks.confirmLockAll', { count: entities.length }));
  const label = opts?.confirm ?? (unlock ? t('security.locks.unlock') : t('security.locks.lock'));

  return (
    <Modal
      open
      onClose={onClose}
      title={opts?.title ?? (unlock ? t('security.locks.unlock') : t('security.locks.lock'))}
      icon={unlock ? <LockOpen size={18} strokeWidth={1.75} /> : <Lock size={18} strokeWidth={1.75} />}
      footer={
        <div className="lock-confirm__actions">
          <button type="button" className="btn btn--secondary" onClick={onClose}>
            {t('security.locks.cancel')}
          </button>
          <button
            type="button"
            className={`btn ${unlock ? 'btn--danger' : 'btn--primary'}`}
            onClick={() => void confirm()}
            disabled={busy || (withCode && !code)}
          >
            {label}
          </button>
        </div>
      }
    >
      <form
        onSubmit={(e) => {
          e.preventDefault();
          void confirm();
        }}
        className="lock-confirm"
      >
        <p className="lock-confirm__text">{question}</p>
        {withCode && (
          <input
            type="password"
            className="lock-confirm__code"
            ref={codeRef}
            autoComplete="off"
            autoFocus
            inputMode={numeric ? 'numeric' : 'text'}
            placeholder={t('security.locks.codePlaceholder')}
            aria-label={t('security.locks.codePlaceholder')}
            value={code}
            onChange={(e) => setCode(e.target.value)}
          />
        )}
      </form>
    </Modal>
  );
}

/**
 * Lock actions with the confirmation rules above.
 * `request(service, entities)` either calls HA directly (plain lock) or opens the dialog;
 * render `dialog` somewhere in the component.
 */
export function useLockAction(): {
  request: (service: LockService, entities: HassEntity[], opts?: LockRequestOptions) => void;
  dialog: React.ReactNode;
} {
  const [pending, setPending] = useState<Request | null>(null);
  const request = useCallback((service: LockService, entities: HassEntity[], opts?: LockRequestOptions) => {
    if (entities.length === 0) return;
    if (service === 'open' || lockNeedsDialog(service, entities)) {
      setPending({ service, entities, opts });
      return;
    }
    void Promise.all(entities.map((e) => callService('lock', service, {}, { entity_id: e.entity_id })))
      .then(() => opts?.onDone?.())
      .catch(() => {});
  }, []);
  const close = useCallback(() => setPending(null), []);
  // The Modal is a portal, but React events still bubble through the component tree:
  // without this host a click in the dialog (or on its backdrop) also reached a
  // surrounding EntityCard and opened the entity detail on top.
  return {
    request,
    dialog: pending ? (
      <div className="lock-confirm-host" onClick={stopBubble} onPointerDown={stopBubble} onContextMenu={stopBubble}>
        <LockConfirmDialog request={pending} onClose={close} />
      </div>
    ) : null,
  };
}
