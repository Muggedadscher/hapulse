/**
 * [fork] Settings → Klingel → "Hier klingelt es": the speakers that play the gong (Jannick 21.12.2026). A switch per
 * speaker that can announce (core `findDoorbellSpeakers`) and one volume for all of them. Every change is saved for
 * everybody (GLOBAL `customization.doorbells`) and written at once to Home Assistant as an automation (speakers.ts),
 * which plays the gong when the doorbell rings, also when no HAPulse is open. The row below says whether Home Assistant
 * has it; when the automation is missing or differs (another Home Assistant, a failed save), "Einrichten" writes it.
 * Nothing is played from here.
 */

import { useEffect, useMemo, useRef, useState } from 'react';
import { Speaker } from 'lucide-react';
import { findDoorbellSpeakers } from '@hapulse/core';
import type { DoorbellSetting, FoundDoorbell } from '@hapulse/core';
import { useEntityStore } from '../stores/entityStore';
import { useT } from '../i18n/useT';
import { Card } from '../components/ui/Card';
import { SettingsTitle } from '../components/settings/parts';
import { Chip, SettingsRow, SettingsSwitch, VolumeRow } from './DoorbellSettings';
import { applySpeakerAutomation, readSpeakerAutomation, SpeakerSetupError } from './speakers';
import type { SpeakerSetupProblem } from './speakers';

type Status =
  | { kind: 'idle' }
  | { kind: 'checking' }
  | { kind: 'saving' }
  | { kind: 'ok' }
  | { kind: 'missing' }
  | { kind: 'error'; problem: SpeakerSetupProblem; detail: string };

const sameSet = (a: readonly string[], b: readonly string[]) => a.length === b.length && a.every((x) => b.includes(x));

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

export function SpeakerRows({ found, many, setting, save }: {
  found: FoundDoorbell;
  many: boolean;
  setting: DoorbellSetting;
  save: (p: Partial<DoorbellSetting>) => void;
}) {
  const t = useT();
  const speakers = useSpeakers(setting.speakers);
  const [status, setStatus] = useState<Status>({ kind: 'idle' });
  const run = useRef(0);

  const input = (list: string[], volume: number) => ({
    doorbellEntityId: found.entityId,
    alias: t('doorbell.speakers.alias', { name: found.name }),
    description: t('doorbell.speakers.description'),
    speakers: list,
    volume,
  });

  const fail = (err: unknown) => {
    const e = err instanceof SpeakerSetupError ? err : new SpeakerSetupError('offline', String(err));
    setStatus({ kind: 'error', problem: e.problem, detail: e.detail });
  };

  // on open: does Home Assistant have what is stored here?
  useEffect(() => {
    if (setting.speakers.length === 0) return;
    const mine = ++run.current;
    setStatus({ kind: 'checking' });
    readSpeakerAutomation(found.entityId)
      .then((now) => {
        if (mine !== run.current) return;
        const same = now && sameSet(now.speakers, setting.speakers) && now.volume === setting.speakerVolume;
        setStatus({ kind: same ? 'ok' : 'missing' });
      })
      .catch((err) => mine === run.current && fail(err));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [found.entityId]);

  const apply = (list: string[], volume: number) => {
    save({ speakers: list, speakerVolume: volume });
    const mine = ++run.current;
    setStatus({ kind: 'saving' });
    applySpeakerAutomation(input(list, volume))
      .then(() => mine === run.current && setStatus(list.length ? { kind: 'ok' } : { kind: 'idle' }))
      .catch((err) => mine === run.current && fail(err));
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
      <SpeakerStatus status={status} onRetry={() => apply(on, setting.speakerVolume)} />
    </>
  );
}

function SpeakerStatus({ status, onRetry }: { status: Status; onRetry: () => void }) {
  const t = useT();
  const text = (() => {
    switch (status.kind) {
      case 'checking': return t('doorbell.settings.speakersChecking');
      case 'saving': return t('doorbell.settings.speakersSaving');
      case 'ok': return t('doorbell.settings.speakersSaved');
      case 'missing': return t('doorbell.settings.speakersMissing');
      case 'error': return `${t(`doorbell.settings.speakersProblem.${status.problem}`)}${status.detail ? ` (${status.detail})` : ''}`;
      default: return t('doorbell.settings.speakersHint');
    }
  })();
  const retry = status.kind === 'missing' || status.kind === 'error';
  return (
    <p className="doorbell-settings__foot doorbell-speakers__status" role="status" data-speakers-status={status.kind}>
      {text}
      {retry && (
        <>
          {' '}
          <button type="button" className="doorbell-speakers__retry" onClick={onRetry}>
            {t('doorbell.settings.speakersSetup')}
          </button>
        </>
      )}
    </p>
  );
}
