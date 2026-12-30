/**
 * [fork] Settings → Klingel → "Hier klingelt es": the speakers that play the gong (Jannick 21.12.2026). A switch per
 * speaker that can announce (core `findDoorbellSpeakers`) and one volume for all of them. Every change is saved for
 * everybody (GLOBAL `customization.doorbells`) and written at once to Home Assistant as an automation (speakerSync.ts),
 * which plays the gong when the doorbell rings, also when no HAPulse is open. The row below says whether Home Assistant
 * has it; when the automation is missing or differs (another Home Assistant, a failed save), "Einrichten" writes it.
 * Nothing is played from here.
 */

import { useEffect, useMemo } from 'react';
import { CircleAlert, CircleCheck, Speaker } from 'lucide-react';
import { findDoorbellSpeakers } from '@hapulse/core';
import type { DoorbellSetting, FoundDoorbell } from '@hapulse/core';
import { useEntityStore } from '../stores/entityStore';
import { useT } from '../i18n/useT';
import { Card } from '../components/ui/Card';
import { SettingsTitle } from '../components/settings/parts';
import { Chip, SettingsRow, SettingsSwitch, VolumeRow } from './DoorbellSettings';
import { checkDoorbellSpeakers, SPEAKERS_IDLE, useSpeakerStatus, writeDoorbellSpeakers } from './speakerSync';
import type { SpeakerPlan, SpeakerStatus } from './speakerSync';

/** The speakers HAPulse offers: the ones that can announce, plus chosen ones that are gone now (so they can be removed). */
function useSpeakers(chosen: readonly string[]) {
  const count = useEntityStore((s) => Object.keys(s.entities).length);
  const registries = useEntityStore((s) => s.registries);
  const key = chosen.join('|');
  return useMemo(() => {
    const found = findDoorbellSpeakers(Object.values(useEntityStore.getState().entities), registries);
    const gone = chosen
      .filter((id) => !found.some((s) => s.entityId === id))
      .map((id) => ({ entityId: id, name: id, area: null, exactVolume: false, available: false }));
    return [...found, ...gone];
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [count, registries, key]);
}

/** The automation in the words of this language. */
export function speakerPlan(t: ReturnType<typeof useT>, found: FoundDoorbell, speakers: string[], volume: number, enabled: boolean): SpeakerPlan {
  return {
    doorbellEntityId: found.entityId,
    alias: t('doorbell.speakers.alias', { name: found.name }),
    description: t('doorbell.speakers.description'),
    speakers,
    volume,
    enabled,
  };
}

export function SpeakerRows({ found, many, setting, save }: {
  found: FoundDoorbell;
  many: boolean;
  setting: DoorbellSetting;
  save: (p: Partial<DoorbellSetting>) => void;
}) {
  const t = useT();
  const speakers = useSpeakers(setting.speakers);
  const status = useSpeakerStatus((s) => s.of[found.entityId]) ?? SPEAKERS_IDLE;

  // on open, and again when another admin changes them: does Home Assistant have what is stored here?
  const chosen = setting.speakers.join('|');
  useEffect(() => {
    void checkDoorbellSpeakers({ entityId: found.entityId, speakers: chosen ? chosen.split('|') : [], speakerVolume: setting.speakerVolume });
  }, [found.entityId, chosen, setting.speakerVolume]);

  const apply = (list: string[], volume: number) => {
    void writeDoorbellSpeakers(speakerPlan(t, found, list, volume, true));
    save({ speakers: list, speakerVolume: volume });
  };

  if (speakers.length === 0) return null;
  const on = setting.speakers;
  const label = t('doorbell.settings.speakers');
  return (
    <>
      <SettingsTitle icon={<Speaker size={18} strokeWidth={2} />}>{many ? t('doorbell.settings.speakersOf', { name: found.name }) : label}</SettingsTitle>
      <Card className="settings-card" data-doorbell-speakers>
        {speakers.map((s) => {
          const checked = on.includes(s.entityId);
          const hint = !s.available
            ? t('doorbell.settings.chimeUnavailable')
            : [s.area, s.exactVolume ? null : t('doorbell.settings.speakerOwnVolume')].filter(Boolean).join(' · ') || undefined;
          return (
            <SettingsRow key={s.entityId} lead={<Chip tone="info"><Speaker size={14} strokeWidth={1.75} /></Chip>} label={s.name} hint={hint}>
              <SettingsSwitch
                checked={checked}
                label={s.name}
                onChange={(v) => apply(v ? [...on, s.entityId] : on.filter((id) => id !== s.entityId), setting.speakerVolume)}
              />
            </SettingsRow>
          );
        })}
        {on.length > 0 && (
          <VolumeRow
            value={setting.speakerVolume}
            min={5}
            max={100}
            step={5}
            label={t('doorbell.settings.volumeOf', { name: label })}
            onCommit={(v) => apply(on, v)}
          />
        )}
      </Card>
      {/* no speaker is chosen, yet the automation is still there: the button removes it */}
      <StatusLine status={status} off={on.length === 0} onRetry={() => apply(on, setting.speakerVolume)} />
    </>
  );
}

/** Below the speakers. `off`: the doorbell is off or has no speaker, while its automation goes on ringing in Home Assistant. */
export function StatusLine({ status, off, picture, onRetry }: {
  status: SpeakerStatus;
  off?: boolean;
  /** below a row that begins with the camera's picture instead of a symbol: the words start where its name does */
  picture?: boolean;
  onRetry: () => void;
}) {
  const t = useT();
  const rings = t('doorbell.settings.soundOf', { name: t('doorbell.settings.speakers') });
  const text = (() => {
    switch (status.kind) {
      case 'checking': return t('doorbell.settings.speakersChecking');
      case 'saving': return t('doorbell.settings.speakersSaving');
      case 'ok': return t('doorbell.settings.speakersSaved');
      case 'missing':
        return off ? rings : t('doorbell.settings.speakersMissing');
      case 'error': return `${t(`doorbell.settings.speakersProblem.${status.problem}`)}${status.detail ? ` (${status.detail})` : ''}`;
      default: return t('doorbell.settings.speakersHint');
    }
  })();
  const retry = status.kind === 'missing' || status.kind === 'error';
  const Sign = status.kind === 'ok' ? CircleCheck : retry ? CircleAlert : null;
  return (
    <div className="doorbell-settings__foot doorbell-speakers__status" role="status" data-speakers-status={status.kind} data-picture={picture || undefined}>
      {Sign && <Sign size={18} strokeWidth={2} aria-hidden="true" />}
      <div>
        {/* the reason alone would not say that the speakers go on ringing */}
        {off && status.kind === 'error' && <div>{rings}</div>}
        {text}
        {retry && (
          <button type="button" className="doorbell-speakers__retry" onClick={onRetry}>
            {t(off ? 'glas.context.turnOff' : 'doorbell.settings.speakersSetup')}
          </button>
        )}
      </div>
    </div>
  );
}
