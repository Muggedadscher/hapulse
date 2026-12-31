/** [fork] Switching the two-factor sign-in off: a question like the other ones. */

import { useEffect, useState } from 'react';
import { ShieldCheck } from 'lucide-react';
import { GuideProblem } from '../components/guide/GuidePage';
import { Modal } from '../components/ui/Modal';
import { useT } from '../i18n/useT';
import { turnOffTwoFactor } from './twoFactorApi';
import { useTwoFactorStore } from './twoFactorStore';

export function TwoFactorOff() {
  const t = useT();
  const open = useTwoFactorStore((s) => s.window === 'off');
  const close = useTwoFactorStore((s) => s.close);
  const [turning, setTurning] = useState<'idle' | 'busy' | 'failed'>('idle');
  useEffect(() => { if (!open) setTurning('idle'); }, [open]);
  const turnOff = () => {
    setTurning('busy');
    void turnOffTwoFactor().then(close, () => setTurning('failed'));
  };
  return (
    <Modal
      open={open}
      onClose={close}
      title={t('twoFactor.offTitle')}
      icon={<ShieldCheck size={18} strokeWidth={1.75} />}
      footer={(
        <div className="lock-confirm__actions">
          <button type="button" className="btn btn--secondary" onClick={close}>{t('globalSettings.cancel')}</button>
          <button type="button" className="btn btn--danger" disabled={turning === 'busy'} onClick={turnOff}>{t('twoFactor.turnOff')}</button>
        </div>
      )}
    >
      <p className="g-set-ask">{t('twoFactor.offBody')}</p>
      {turning === 'failed' && <GuideProblem text={t('twoFactor.unreachable')} />}
    </Modal>
  );
}
