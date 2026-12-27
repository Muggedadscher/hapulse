/**
 * [fork] Asks the connections how they are, each on its own so that a slow one holds up nobody. What is known stays on
 * screen until the new answer is there; an answer to an older round is dropped.
 */

import { useEffect } from 'react';
import { create } from 'zustand';
import { useShallow } from 'zustand/react/shallow';
import { MusicAssistantClient } from '@hapulse/core';
import { AssistantError, fetchAssistantStatus } from '../../assistant/client';
import { useMusicAssistant } from '../../ha/hooks';
import { PushError, pushService } from '../../push/client';
import { nvrUsable, resolveNvrConfig } from '../../nvr/config';
import { getLiveConnection, useConnectionStore } from '../../stores/connectionStore';
import { useEntityStore } from '../../stores/entityStore';
import { useSettingsStore } from '../../stores/settingsStore';
import type { ConnectionPart, ConnectionState, ConnectionStates } from './connections';

type Asked = Exclude<ConnectionPart, 'home'>;

const TIMEOUT_MS = 10_000;
const CHECKING: ConnectionState = { is: 'checking' };

const useAnswers = create<Record<Asked, ConnectionState>>(() => ({ cameras: CHECKING, music: CHECKING, assistant: CHECKING, push: CHECKING }));

/** Signs in to a Music Assistant and out again: its version, or why not. */
export async function askMusicServer(url: string, token: string): Promise<{ version: string | null } | 'refused' | 'noAnswer'> {
  let client: MusicAssistantClient;
  try {
    client = new MusicAssistantClient(url, token);
  } catch {
    return 'noAnswer';
  }
  let timer = 0;
  try {
    const late = new Promise<never>((_, reject) => {
      timer = window.setTimeout(() => reject(new Error('timeout')), TIMEOUT_MS);
    });
    return { version: await Promise.race([client.version(), late]) };
  } catch (err) {
    return /auth failed/.test(String(err)) ? 'refused' : 'noAnswer';
  } finally {
    window.clearTimeout(timer);
    client.close();
  }
}

async function askCameras(url: string, token: string): Promise<ConnectionState> {
  const cfg = resolveNvrConfig(url, token);
  if (!nvrUsable(cfg)) return { is: 'missing' };
  try {
    return { is: 'on', count: (await cfg.client.getJson<unknown[]>('api/cameras')).length };
  } catch {
    return { is: 'failed' };
  }
}

async function askMusic(url: string | null, token: string | null, listed: boolean, players: boolean): Promise<ConnectionState> {
  if (url && token) {
    const answer = await askMusicServer(url, token);
    return typeof answer === 'string' ? { is: 'failed' } : { is: 'on', own: true, ...(answer.version ? { version: answer.version } : {}) };
  }
  if (!listed) return CHECKING;
  return players ? { is: 'on', own: false } : { is: 'absent' };
}

async function askAssistant(): Promise<ConnectionState> {
  try {
    await fetchAssistantStatus(AbortSignal.timeout(TIMEOUT_MS));
    return { is: 'on' };
  } catch (err) {
    // no service behind HAPulse's address: this home has none
    return { is: err instanceof AssistantError && err.problem === 'unavailable' ? 'absent' : 'failed' };
  }
}

/** Without Apple's key the service cannot send anything yet. */
async function askPush(): Promise<ConnectionState> {
  try {
    const { hasKey, devices } = await pushService().overview();
    return hasKey ? { is: 'on', count: devices.length } : { is: 'missing' };
  } catch (err) {
    return { is: err instanceof PushError && err.problem === 'absent' ? 'absent' : 'failed' };
  }
}

let round = 0;

/** Asks while `active`, and again when something they depend on changes or `again` is another value. */
export function useConnectionChecks(active: boolean, again: unknown): void {
  const ready = useConnectionStore((s) => s.status === 'connected');
  const demo = useConnectionStore((s) => s.demo);
  const registries = useEntityStore((s) => s.registries !== null);
  const listed = demo || registries;
  const players = useMusicAssistant() !== null;
  const { url, token, maUrl, maToken } = useSettingsStore(
    useShallow((s) => ({
      url: s.customization.scryptedUrl, token: s.customization.scryptedToken,
      maUrl: s.customization.maServerUrl, maToken: s.customization.maToken,
    })),
  );
  useEffect(() => {
    if (!active || !ready) return;
    round += 1;
    const mine = round;
    const put = (part: Asked) => (state: ConnectionState) => {
      if (mine === round) useAnswers.setState({ [part]: state });
    };
    void askCameras(url, token).then(put('cameras'));
    void askMusic(maUrl, maToken, listed, players).then(put('music'));
    void askAssistant().then(put('assistant'));
    void askPush().then(put('push'));
  }, [active, ready, listed, players, url, token, maUrl, maToken, again]);
}

/** The answers with the home's own state, which is known without asking. */
export function useConnections(): ConnectionStates {
  const answers = useAnswers();
  const status = useConnectionStore((s) => s.status);
  const version = status === 'connected' ? getLiveConnection()?.haVersion : undefined;
  const home: ConnectionState =
    status === 'connected' ? { is: 'on', ...(version ? { version } : {}) }
      : status === 'idle' || status === 'connecting' ? CHECKING : { is: 'failed' };
  return { home, ...answers };
}
