/** [fork] The connection's state as the settings show it (head card and "Konto und Verbindung"). */

import type { useConnectionStore } from '../../stores/connectionStore';
import type { TFunction } from '../../i18n/useT';

type StoreStatus = ReturnType<typeof useConnectionStore.getState>['status'];

/** green connected, yellow while it is not */
export const statusDot = (status: StoreStatus): 'ok' | 'warn' => (status === 'connected' ? 'ok' : 'warn');

export function statusText(status: StoreStatus, demo: boolean, t: TFunction): string {
  if (demo) return t('settings.status.demo');
  switch (status) {
    case 'connected':
      return t('settings.status.connected');
    case 'reconnecting':
      return t('settings.status.reconnecting');
    case 'disconnected':
      return t('settings.status.disconnected');
    case 'error':
      return t('settings.status.error');
    default:
      return t('settings.status.idle');
  }
}
