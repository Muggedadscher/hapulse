/**
 * [fork] PoolAdminCard — the controller itself, past mode and schedule: the pump switch, the hardware bypass and the
 * restart, which asks first. Rendered only for admins (see `useCanEdit`).
 */

import { useState } from 'react';
import { Power, RotateCcw, ShieldCheck, Unplug } from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import { Modal } from '../ui/Modal';
import { useEntity } from '../../ha/hooks';
import { useT } from '../../i18n/useT';
import { setSwitch, pressButton } from '../../ha/pool';
import { PoolCard } from './PoolCard';
import { PoolSwitch } from './PoolSwitch';
import { POOL_ENTITIES, isPumpReachable } from './poolConfig';

function AdminToggle({ entityId, icon: Icon, label }: { entityId: string; icon: LucideIcon; label: string }) {
  const entity = useEntity(entityId);
  if (!entity) return null;
  const reachable = isPumpReachable(entity); // both switches sit on the pump's controller
  return (
    <label className={`pool-row${reachable ? '' : ' pool-row--off'}`}>
      <span className="pool-row__icon" aria-hidden="true"><Icon size={20} strokeWidth={2} /></span>
      <span className="pool-row__title">{label}</span>
      <PoolSwitch label={label} on={entity.state === 'on'} disabled={!reachable} onChange={(on) => setSwitch(entityId, on)} />
    </label>
  );
}

export function PoolAdminCard() {
  const t = useT();
  const restart = useEntity(POOL_ENTITIES.restartButton);
  const [confirming, setConfirming] = useState(false);

  return (
    <PoolCard className="pool-admin" icon={ShieldCheck} title={t('pool.admin.title')} spread>
      <AdminToggle entityId={POOL_ENTITIES.pump} icon={Power} label={t('pool.admin.pump')} />
      <AdminToggle entityId={POOL_ENTITIES.bypass} icon={Unplug} label={t('pool.admin.bypass')} />
      {restart && (
        <button type="button" className="pool-row pool-row--danger" onClick={() => setConfirming(true)} disabled={restart.state === 'unavailable'}>
          <span className="pool-row__icon" aria-hidden="true"><RotateCcw size={20} strokeWidth={2} /></span>
          <span className="pool-row__title">{t('pool.admin.restart')}</span>
        </button>
      )}

      <Modal
        open={confirming}
        onClose={() => setConfirming(false)}
        title={t('pool.admin.restart')}
        icon={<RotateCcw size={18} strokeWidth={1.75} />}
        footer={
          <div className="g-confirm__actions">
            <button type="button" className="btn btn--secondary" onClick={() => setConfirming(false)}>
              {t('glas.sheet.cancel')}
            </button>
            <button
              type="button"
              className="btn btn--danger"
              onClick={() => {
                setConfirming(false);
                void pressButton(POOL_ENTITIES.restartButton).catch(() => { /* toast shown */ });
              }}
            >
              {t('glas.pool.restartAction')}
            </button>
          </div>
        }
      >
        <p className="g-confirm__text">{t('pool.admin.restartConfirm')}</p>
      </Modal>
    </PoolCard>
  );
}
