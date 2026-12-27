/**
 * [fork] Settings → Konto und Verbindung (draft 2): status, address and sign-in as rows, and "Abmelden", which asks in
 * a sheet first. The demo connects instead: nothing is lost there, so it does not ask.
 */

import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router';
import { useShallow } from 'zustand/react/shallow';
import { ChevronRight, LogOut } from 'lucide-react';
import { formatNumber } from '@hapulse/core';
import { useConnectionStore } from '../../stores/connectionStore';
import { useEntityStore } from '../../stores/entityStore';
import { useLocale, useT } from '../../i18n/useT';
import { Modal } from '../ui/Modal';
import { refreshTwoFactor } from '../../account/twoFactorApi';
import { useTwoFactorStore } from '../../account/twoFactorStore';
import { SettingsGroup } from './parts';
import { statusDot, statusText } from './connectionStatus';

export function AccountPage() {
  const t = useT();
  const locale = useLocale();
  const navigate = useNavigate();
  const [asking, setAsking] = useState(false);
  const { url, token, demo, mode, status, currentUser } = useConnectionStore(
    useShallow((s) => ({ url: s.url, token: s.token, demo: s.demo, mode: s.mode, status: s.status, currentUser: s.currentUser })),
  );
  const disconnect = useConnectionStore((s) => s.disconnect);
  const { entityCount, roomCount } = useEntityStore(
    useShallow((s) => ({ entityCount: Object.keys(s.entities).length, roomCount: s.rooms.length })),
  );
  const twoFactor = currentUser?.twoFactor;
  // set up or switched off elsewhere meanwhile?
  useEffect(() => void refreshTwoFactor().catch(() => null), []);
  const isDemo = mode === 'demo' || demo;
  const leave = () => {
    disconnect();
    navigate('/onboarding');
  };

  const how = t(isDemo ? 'settings.connection.badge.demo' : mode === 'oauth' ? 'settings.connection.badge.oauth' : 'settings.connection.badge.token');
  const role = !isDemo && currentUser
    ? t(currentUser.is_owner ? 'settings.connection.role.owner' : 'settings.connection.role.user')
    : null;
  const leaveLabel = t(mode === 'oauth' ? 'settings.connection.signOut' : 'settings.connection.disconnect');

  return (
    <>
      <SettingsGroup foot={isDemo ? t('settings.connection.demoHint') : undefined}>
        <div className="g-set-row">
          <span className="g-set-row__label">{t('settings.connection.row.status')}</span>
          <span className="g-set-row__value">
            <span className="g-set-dot" data-tone={statusDot(status)} aria-hidden="true" />
            {statusText(status, isDemo, t)}
          </span>
        </div>
        {!isDemo && url && (
          <div className="g-set-row">
            <span className="g-set-row__label">{t('settings.account.address')}</span>
            <span className="g-set-row__value g-set-row__value--long">{url}</span>
          </div>
        )}
        <div className="g-set-row">
          <span className="g-set-row__label">{t('settings.account.signIn')}</span>
          <span className="g-set-row__value">{role ? `${how} · ${role}` : how}</span>
        </div>
        {!isDemo && mode !== 'oauth' && (
          <div className="g-set-row">
            <span className="g-set-row__label">{t('settings.connection.row.token')}</span>
            <span className="g-set-row__value">{token.length > 4 ? `••••••••${token.slice(-4)}` : '••••'}</span>
          </div>
        )}
        {(twoFactor === 'on' || twoFactor === 'off') && (
          <button type="button" className="g-set-row" aria-haspopup="dialog" onClick={() => useTwoFactorStore.getState().open(twoFactor === 'on' ? 'off' : 'setup')}>
            <span className="g-set-row__label">{t('twoFactor.row')}</span>
            <span className="g-set-row__value">{t(twoFactor === 'on' ? 'twoFactor.on' : 'twoFactor.off')}</span>
            <ChevronRight className="g-set-row__chevron" size={17} strokeWidth={2} aria-hidden="true" />
          </button>
        )}
        <div className="g-set-row">
          <span className="g-set-row__label">{t('settings.connection.row.data')}</span>
          <span className="g-set-row__value">
            {`${formatNumber(roomCount, locale)} ${t('settings.connection.rooms')} · ${formatNumber(entityCount, locale)} ${t('settings.connection.entities')}`}
          </span>
        </div>
      </SettingsGroup>

      <SettingsGroup>
        {isDemo ? (
          <button type="button" className="g-set-row g-set-row--action" onClick={leave}>
            <span className="g-set-row__label">{t('settings.connection.connectHA')}</span>
          </button>
        ) : (
          <button type="button" className="g-set-row g-set-row--danger" aria-haspopup="dialog" onClick={() => setAsking(true)}>
            <span className="g-set-row__label">{leaveLabel}</span>
          </button>
        )}
      </SettingsGroup>

      <Modal
        open={asking}
        onClose={() => setAsking(false)}
        title={t('settings.account.signOutTitle')}
        icon={<LogOut size={18} strokeWidth={1.75} />}
        footer={(
          <div className="lock-confirm__actions">
            <button type="button" className="btn btn--secondary" onClick={() => setAsking(false)}>{t('globalSettings.cancel')}</button>
            <button type="button" className="btn btn--danger" onClick={leave}>{leaveLabel}</button>
          </div>
        )}
      >
        <p className="g-set-ask">{t('settings.account.signOutBody')}</p>
      </Modal>
    </>
  );
}
