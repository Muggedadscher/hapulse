/**
 * [fork] Settings → "Mitteilungen", after the native app: what this person's iPhone and iPad tell them while the app is
 * closed. Only what this home can report stands here; smoke, gas, water and alarm have no switch. The notifications
 * themselves are iOS's; a browser only chooses.
 */

import { useState } from 'react';
import type { ReactNode } from 'react';
import {
  BellOff, BellRing, ChevronRight, ChevronsUpDown, CircleAlert, Flame, Grid2x2, Image, MessageSquareText, Package, ShieldAlert,
  Smartphone, Trash2, Video, Volume2,
} from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import { DOORBELL_SETTING_DEFAULTS, doorbellGongGain, quickReplyOptions } from '@hapulse/core';
import { playChime, unlockChime } from '../doorbell/chime';
import { SettingsSwitch } from '../doorbell/DoorbellSettings';
import { useDoorbells } from '../doorbell/useDoorbells';
import { useLocale, useT } from '../i18n/useT';
import { useEntityStore } from '../stores/entityStore';
import { SettingsLink } from '../components/settings/SettingsLink';
import { SettingsGroup } from '../components/settings/parts';
import { Card } from '../components/ui/Card';
import { PUSH_SOUNDS } from './client';
import type { PushPrefs, PushSound } from './client';
import { changePush, loadPush, usePushStore } from './pushStore';
import { dangersText, isParcel, personText, pushReplies, pushSilence, ringText, setPushReply } from './pushText';
import { usePushOffers } from './usePushOffers';
import '../doorbell/doorbell.css';

/** The page below it, `/settings/notifications/ring`. */
export const PUSH_RING = 'ring';

export function PushSettings() {
  const t = useT();
  const locale = useLocale();
  const { phase, prefs } = usePushStore();
  const offers = usePushOffers();
  const foot = useFoot(t('notify.foot'));
  if (phase === 'failed') return <Unreachable />;

  const row = (key: 'rain' | 'waste' | 'person' | 'live' | 'faults', icon: LucideIcon, title: string, note: string) => (
    <SwitchRow icon={icon} title={title} note={note} id={key} checked={prefs[key]} onChange={(on) => void changePush({ [key]: on })} />
  );
  return (
    <>
      <Silence />
      <SettingsGroup foot={foot}>
        {offers.ring && (
          <SettingsLink page="notifications" sub={PUSH_RING} className="g-set-row" data-push="ring">
            <Icon icon={BellRing} />
            <span className="g-set-row__label">{t('notify.ring')}</span>
            <span className="g-set-row__value">{ringText(prefs, t)}</span>
            <ChevronRight className="g-set-row__chevron" size={17} strokeWidth={2} aria-hidden="true" />
          </SettingsLink>
        )}
        {offers.rain && row('rain', Grid2x2, t('notify.rain'), t('notify.rain.note'))}
        {offers.waste && row('waste', Trash2, t('notify.waste'), t('notify.waste.note'))}
        {offers.cameras.length > 0 && row('person', Video, t('notify.person'), personText(offers.cameras, locale, t))}
        {offers.live && row('live', Smartphone, t('notify.live'), t('notify.live.note'))}
        {row('faults', CircleAlert, t('notify.faults'), t('notify.faults.note'))}
      </SettingsGroup>
      {offers.dangers.length > 0 && (
        <SettingsGroup icon={<ShieldAlert size={18} strokeWidth={2} />} title={t('notify.danger')} foot={t('notify.danger.foot')}>
          <div className="g-set-row" data-push="danger">
            <Icon icon={Flame} />
            <span className="g-set-row__label">{dangersText(offers.dangers, locale, t)}</span>
            <span className="g-set-row__value g-push-always">{t('notify.danger.always')}</span>
          </div>
        </SettingsGroup>
      )}
    </>
  );
}

/** "Klingel": whether a ring is told, with a picture, with which sound, and which of the doorbell's own replies stand in it. */
export function PushRing() {
  const t = useT();
  const { phase, prefs } = usePushStore();
  const doorbells = useDoorbells();
  const entities = useEntityStore((s) => s.entities);
  const foot = useFoot(prefs.ring && prefs.ringSound === 'gong' ? t('notify.ring.sound.foot') : null);
  if (phase === 'failed') return <Unreachable />;

  // of all doorbells, each reply once
  const options = [...new Set(doorbells.flatMap((d) => quickReplyOptions(d.quickReplyEntity ? entities[d.quickReplyEntity] : undefined)))];
  return (
    <>
      <SettingsGroup foot={foot}>
        <SwitchRow icon={BellRing} title={t('notify.ring.on')} id="ring" checked={prefs.ring} onChange={(ring) => void changePush({ ring })} />
        {prefs.ring && (
          <>
            <SwitchRow
              icon={Image}
              title={t('notify.ring.picture')}
              id="ringPicture"
              checked={prefs.ringPicture}
              onChange={(ringPicture) => void changePush({ ringPicture })}
            />
            <SoundRow prefs={prefs} />
          </>
        )}
      </SettingsGroup>
      {prefs.ring && options.length > 0 && (
        <SettingsGroup icon={<MessageSquareText size={18} strokeWidth={2} />} title={t('notify.ring.replies')} foot={t('notify.ring.replies.foot')}>
          {pushReplies(options, prefs.ringRepliesOff).map(({ text, on }) => (
            <SwitchRow
              key={text}
              icon={isParcel(text) ? Package : MessageSquareText}
              title={text}
              id="reply"
              checked={on}
              onChange={(next) => void changePush({ ringRepliesOff: setPushReply(text, next, options, prefs.ringRepliesOff) })}
            />
          ))}
        </SettingsGroup>
      )}
    </>
  );
}

/** The gong is heard once it is chosen, as in the app. */
function SoundRow({ prefs }: { prefs: PushPrefs }) {
  const t = useT();
  const choose = (ringSound: PushSound) => {
    void changePush({ ringSound });
    if (ringSound !== 'gong') return;
    unlockChime();
    playChime(doorbellGongGain(DOORBELL_SETTING_DEFAULTS.wallVolume));
  };
  return (
    <div className="g-set-row" data-push="sound">
      <Icon icon={Volume2} />
      <span className="g-set-row__label">{t('notify.ring.sound')}</span>
      <label className="doorbell-settings__pick g-push-pick">
        <span className="doorbell-settings__pick-value">{t(`notify.ring.sound.${prefs.ringSound}`)}</span>
        <ChevronsUpDown size={14} strokeWidth={2} aria-hidden="true" />
        <select value={prefs.ringSound} aria-label={t('notify.ring.sound')} onChange={(e) => choose(e.target.value as PushSound)}>
          {PUSH_SOUNDS.map((s) => <option key={s} value={s}>{t(`notify.ring.sound.${s}`)}</option>)}
        </select>
      </label>
    </div>
  );
}

const Icon = ({ icon: I }: { icon: LucideIcon }) => (
  <span className="g-set-row__icon" aria-hidden="true"><I size={22} strokeWidth={1.75} /></span>
);

function SwitchRow({ icon, title, note, id, checked, onChange }: {
  icon: LucideIcon;
  title: string;
  note?: string;
  id: string;
  checked: boolean;
  onChange: (on: boolean) => void;
}) {
  return (
    <div className={`g-set-row${note ? ' g-set-row--two' : ''}`} data-push={id}>
      <Icon icon={icon} />
      <span className="g-set-row__label">
        {title}
        {note && <span className="g-set-row__sub">{note}</span>}
      </span>
      <SettingsSwitch checked={checked} onChange={onChange} label={title} />
    </div>
  );
}

/** The group's footnote; when the newest change was not saved, that instead. */
function useFoot(text: string | null): ReactNode {
  const t = useT();
  const failed = usePushStore((s) => s.saveFailed);
  return failed ? <span className="g-push-failed" role="alert">{t('notify.saveFailed')}</span> : text;
}

/** Nothing arrives although something is chosen: what to do about it, on the iPhone. */
function Silence() {
  const t = useT();
  const silence = usePushStore((s) => (s.phase === 'ready' ? pushSilence(s.devices) : null));
  if (!silence) return null;
  return silence === 'denied'
    ? <StateCard icon={BellOff} title={t('notify.denied.title')} note={t('notify.web.denied')} />
    : <StateCard icon={Smartphone} title={t('notify.web.none')} note={t('notify.web.noneNote')} />;
}

function Unreachable() {
  const t = useT();
  const [busy, setBusy] = useState(false);
  const again = () => {
    setBusy(true);
    void loadPush().finally(() => setBusy(false));
  };
  return (
    <StateCard icon={CircleAlert} title={t('notify.failed.title')} note={t('notify.failed.note')}>
      <button type="button" className="g-set-setup" disabled={busy} onClick={again}>
        <span className="g-set-setup__pill">{t('notify.retry')}</span>
      </button>
    </StateCard>
  );
}

function StateCard({ icon, title, note, children }: { icon: LucideIcon; title: string; note: string; children?: ReactNode }) {
  return (
    <section className="settings-page__section g-set-group">
      <Card className="g-push-state">
        <Icon icon={icon} />
        <div className="g-push-state__text">
          <h2 className="g-push-state__title">{title}</h2>
          <p className="g-push-state__note">{note}</p>
          {children}
        </div>
      </Card>
    </section>
  );
}
