/**
 * [fork] "Verbindungen" → "Mitteilungen" (admins), after the native app: is the service there, when did it last send
 * something, does it have Apple's key; below it everybody's devices, so one sees who gets nothing. A try needs the
 * device itself and stays in the app.
 */

import { useCallback, useEffect, useState } from 'react';
import { useLocation, useNavigate } from 'react-router';
import { Bell, ChevronRight, CircleCheck, Clock, KeyRound, Send, Smartphone, Tablet, User } from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import { create } from 'zustand';
import { timeText } from '../components/automation/automationText';
import { relativeTime } from '../components/security/roomUtils';
import { SettingsLink, backToSettings } from '../components/settings/SettingsLink';
import { SettingsGroup } from '../components/settings/parts';
import { settingsPath } from '../components/settings/settingsNav';
import { Modal } from '../components/ui/Modal';
import { useLocale, useT } from '../i18n/useT';
import { pushService } from './client';
import type { PushOverview } from './client';
import { loadPush } from './pushStore';

/** The page itself, and what one device's page below it is called: `/settings/connections/push.<id>`. */
export const PUSH_PAGE = `${settingsPath('connections')}/push`;
const DEVICE = 'push.';

/** The device an address names below "Verbindungen", null for anything else. */
export function pushDeviceOf(sub: string): string | null {
  if (!sub.startsWith(DEVICE)) return null;
  try {
    return decodeURIComponent(sub.slice(DEVICE.length)) || null;
  } catch {
    return null;
  }
}

/** The list and a device's page show the same answer. */
const useOverview = create<{ overview: PushOverview | null; failed: boolean }>(() => ({ overview: null, failed: false }));

async function loadOverview(): Promise<void> {
  try {
    useOverview.setState({ overview: await pushService().overview(), failed: false });
  } catch {
    useOverview.setState({ overview: null, failed: true });
  }
}

function ValueRow({ icon: Icon, title, value, warn }: { icon: LucideIcon; title: string; value: string; warn?: boolean }) {
  return (
    <div className="g-set-row">
      <span className="g-set-row__icon" aria-hidden="true"><Icon size={22} strokeWidth={1.75} /></span>
      <span className="g-set-row__label">{title}</span>
      <span className="g-set-row__value g-push-value" data-warn={warn ? '' : undefined}>{value}</span>
    </div>
  );
}

/** Today the time, before that how long ago. */
function useLastText(at: number | null): string {
  const t = useT();
  const locale = useLocale();
  if (at === null) return t('notify.admin.none');
  return new Date(at).toDateString() === new Date().toDateString() ? timeText(at, locale) : relativeTime(t, new Date(at).toISOString());
}

export function PushConnection() {
  const t = useT();
  const { overview: o, failed } = useOverview();
  useEffect(() => void loadOverview(), []);
  const last = useLastText(o?.lastAt ?? null);
  return (
    <>
      <SettingsGroup
        foot={(
          <>
            {o && !o.homeConnected && <span className="g-push-failed">{t('notify.admin.homeLost')}</span>}
            {o?.problem && <span className="g-push-failed">{t('notify.admin.problem')}</span>}
            {t('notify.admin.foot')}
          </>
        )}
      >
        <ValueRow
          icon={CircleCheck}
          title={t('notify.admin.service')}
          value={t(failed ? 'connections.unreachable' : o ? 'connections.connected' : 'connections.checking')}
          warn={failed}
        />
        {o && <ValueRow icon={Send} title={t('notify.admin.last')} value={last} />}
        {o && <ValueRow icon={KeyRound} title={t('notify.admin.key')} value={t(o.hasKey ? 'notify.admin.key.there' : 'notify.admin.key.missing')} warn={!o.hasKey} />}
      </SettingsGroup>
      {o && (
        <SettingsGroup
          icon={<Smartphone size={18} strokeWidth={2} />}
          title={t('notify.devices')}
          foot={t('notify.devices.foot')}
          card={o.devices.length > 0}
        >
          {o.devices.map((d) => {
            const Icon = d.pad ? Tablet : Smartphone;
            return (
              <SettingsLink key={d.id} page="connections" sub={DEVICE + encodeURIComponent(d.id)} from={PUSH_PAGE} className="g-set-row g-set-row--two" data-device={d.id}>
                <span className="g-set-row__icon" aria-hidden="true"><Icon size={22} strokeWidth={1.75} /></span>
                <span className="g-set-row__label">
                  {d.name}
                  <span className="g-set-row__sub">{`${d.user} · ${t(`notify.device.${d.state}`)}`}</span>
                </span>
                <ChevronRight className="g-set-row__chevron" size={17} strokeWidth={2} aria-hidden="true" />
              </SettingsLink>
            );
          })}
        </SettingsGroup>
      )}
    </>
  );
}

/** What a device's page is called, '' while it is not known. */
export const usePushDeviceName = (id: string | null): string => useOverview((s) => s.overview?.devices.find((d) => d.id === id)?.name ?? '');

/** One device: whose it is, whether it gets anything, when the app was last opened there, and taking it off the list. */
export function PushDevicePage({ id }: { id: string }) {
  const t = useT();
  const navigate = useNavigate();
  const { state } = useLocation();
  const { overview, failed: unreachable } = useOverview();
  const device = overview?.devices.find((d) => d.id === id);
  const [asking, setAsking] = useState(false);
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  const back = useCallback(() => backToSettings(navigate, state, PUSH_PAGE), [navigate, state]);

  // reloaded on this page, or somebody else took the device away meanwhile
  useEffect(() => {
    if (!useOverview.getState().overview) void loadOverview();
  }, []);
  const gone = unreachable || (overview !== null && !device);
  useEffect(() => {
    if (gone) back();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- once it is gone, not with every address on the way back
  }, [gone]);

  if (!device) return null;
  const remove = async () => {
    if (busy) return;
    setBusy(true);
    setFailed(false);
    try {
      await pushService().forget(id);
      setAsking(false);
      void loadPush();
      await loadOverview(); // the page closes itself
    } catch {
      setAsking(false);
      setFailed(true);
    } finally {
      setBusy(false);
    }
  };
  return (
    <>
      <SettingsGroup>
        <ValueRow icon={User} title={t('notify.device.person')} value={device.user} />
        <ValueRow icon={Bell} title={t('notify.device.state')} value={t(`notify.device.${device.state}`)} warn={device.state !== 'active'} />
        <ValueRow icon={Clock} title={t('notify.device.seen')} value={relativeTime(t, new Date(device.seenAt).toISOString())} />
      </SettingsGroup>
      <SettingsGroup foot={failed ? <span className="g-push-failed" role="alert">{t('notify.test.failed')}</span> : t('notify.device.remove.foot')}>
        <button type="button" className="g-set-row g-set-row--danger" aria-haspopup="dialog" onClick={() => setAsking(true)}>
          <span className="g-set-row__label">{t('notify.device.remove')}</span>
        </button>
      </SettingsGroup>
      <Modal
        open={asking}
        onClose={() => setAsking(false)}
        title={t('notify.device.remove')}
        icon={device.pad ? <Tablet size={18} strokeWidth={1.75} /> : <Smartphone size={18} strokeWidth={1.75} />}
        footer={(
          <div className="lock-confirm__actions">
            <button type="button" className="btn btn--secondary" onClick={() => setAsking(false)}>{t('globalSettings.cancel')}</button>
            <button type="button" className="btn btn--danger" disabled={busy} onClick={() => void remove()}>{t('notify.device.remove')}</button>
          </div>
        )}
      >
        <p className="g-set-ask">{t('notify.device.remove.foot')}</p>
      </Modal>
    </>
  );
}
