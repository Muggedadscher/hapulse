import { beforeEach, describe, expect, it, vi } from 'vitest';
import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import type { DoorbellSpeakerAutomationInput } from '@hapulse/core';

// [fork] The speakers of a doorbell against a small fake Home Assistant (doorbell/speakers.ts, speakerSync.ts), by the
// app's rules: silent when the doorbell is off, nothing left behind, one write after the other.

const ha = vi.hoisted(() => ({
  automations: {} as Record<string, Record<string, unknown>>,
  log: [] as string[],
  status: null as number | null,
  /** Holds the next POST until it is called. */
  hold: null as Promise<void> | null,
}));

vi.mock('../src/stores/connectionStore', () => ({
  useConnectionStore: { getState: () => ({ demo: false }) },
  getLiveConnection: () => ({
    restAuth: async () => ({ accessToken: 't', hassUrl: 'http://192.0.2.1:8123' }),
    sendMessage: async (m: { type: string }) =>
      m.type === 'media_source/browse_media'
        ? { children: [{ media_content_id: 'media-source://media_source/local/hapulse-klingel.mp3' }] }
        : { triggers: { valid: true, error: null } },
  }),
}));

vi.mock('../src/i18n/useT', () => ({ useT: () => (key: string) => key }));

import { DOORBELL_GONG_MEDIA_ID, doorbellSpeakerAutomation, doorbellSpeakerAutomationId } from '@hapulse/core';
import { useToastStore } from '../src/stores/toastStore';
import { checkDoorbellSpeakers, useSpeakerStatus, writeDoorbellSpeakers } from '../src/doorbell/speakerSync';
import type { SpeakerStatus } from '../src/doorbell/speakerSync';
import { StatusLine } from '../src/doorbell/DoorbellSpeakers';

const BELL = 'event.klingel';
const ID = doorbellSpeakerAutomationId(BELL);
const plan = (speakers: string[], enabled = true) => ({ doorbellEntityId: BELL, alias: 'A', description: 'D', speakers, volume: 30, enabled });
const has = (input: Partial<DoorbellSpeakerAutomationInput>) => {
  ha.automations[ID] = doorbellSpeakerAutomation({ doorbellEntityId: BELL, alias: 'A', description: 'D', speakers: [], volume: 30, ...input });
};
const status = () => useSpeakerStatus.getState().of[BELL];
const chosen = (speakers: string[]) => checkDoorbellSpeakers({ entityId: BELL, speakers, speakerVolume: 30 });

beforeEach(() => {
  ha.automations = {};
  ha.log = [];
  ha.status = null;
  ha.hold = null;
  useSpeakerStatus.setState({ of: {} });
  useToastStore.setState({ toasts: [] });
  vi.stubGlobal('fetch', async (url: string, init: { method: string; body?: string }) => {
    const id = decodeURIComponent(url.split('/').pop()!);
    ha.log.push(init.method);
    if (ha.status) return new Response('', { status: ha.status });
    if (init.method === 'GET') return ha.automations[id] ? Response.json(ha.automations[id]) : new Response('', { status: 404 });
    if (init.method === 'DELETE') {
      if (!ha.automations[id]) return Response.json({ message: 'Resource not found' }, { status: 400 });
      delete ha.automations[id];
      return Response.json({ result: 'ok' });
    }
    const wait = ha.hold;
    ha.hold = null;
    await wait;
    ha.automations[id] = JSON.parse(init.body!);
    return Response.json({ result: 'ok' });
  });
});

describe('doorbell speakers in Home Assistant', () => {
  it('the gong of the fake is the one HAPulse looks for', () => {
    expect(DOORBELL_GONG_MEDIA_ID).toBe('media-source://media_source/local/hapulse-klingel.mp3');
  });

  it('writes the chosen speakers and takes the automation away with the last one', async () => {
    await writeDoorbellSpeakers(plan(['media_player.a']));
    expect(status()).toEqual({ kind: 'ok' });
    expect(ha.automations[ID]).toBeDefined();
    await writeDoorbellSpeakers(plan([]));
    expect(status()).toEqual({ kind: 'idle' });
    expect(ha.automations[ID]).toBeUndefined();
  });

  it('nothing to take away is no failure (Home Assistant answers 400 "Resource not found")', async () => {
    await writeDoorbellSpeakers(plan([]));
    expect(ha.log).toEqual(['DELETE']);
    expect(status()).toEqual({ kind: 'idle' });
  });

  it('a doorbell that is off does not ring on the speakers, on again it does', async () => {
    await writeDoorbellSpeakers(plan(['media_player.a']));
    await writeDoorbellSpeakers(plan(['media_player.a'], false));
    expect(ha.automations[ID]).toBeUndefined();
    await writeDoorbellSpeakers(plan(['media_player.a'], true));
    expect(ha.automations[ID]).toBeDefined();
  });

  it('says so when a doorbell that is off keeps its automation', async () => {
    has({ speakers: ['media_player.a'] });
    ha.status = 500;
    await writeDoorbellSpeakers(plan(['media_player.a'], false));
    expect(status()).toMatchObject({ kind: 'error', problem: 'offline' });
    expect(useToastStore.getState().toasts).toHaveLength(1);
  });

  it('a doorbell that is off: one left behind is found and taken away on request', async () => {
    has({ speakers: ['media_player.a'] });
    await chosen([]); // what the row of a doorbell that is off asks
    expect(status()).toEqual({ kind: 'missing' });
    await writeDoorbellSpeakers(plan(['media_player.a'], false));
    expect(ha.automations[ID]).toBeUndefined();
    expect(status()).toEqual({ kind: 'idle' });
  });

  it('changes in a row: one after the other, only the newest is carried out', async () => {
    let go = () => {};
    ha.hold = new Promise((r) => (go = r));
    const first = writeDoorbellSpeakers(plan(['media_player.a']));
    await vi.waitFor(() => expect(ha.hold).toBeNull());
    void writeDoorbellSpeakers(plan(['media_player.a', 'media_player.b']));
    void writeDoorbellSpeakers(plan(['media_player.b']));
    go();
    await first;
    expect(ha.log.filter((m) => m === 'POST')).toHaveLength(2);
    expect(JSON.stringify(ha.automations[ID])).toContain('media_player.b');
    expect(JSON.stringify(ha.automations[ID])).not.toContain('media_player.a');
    expect(status()).toEqual({ kind: 'ok' });
  });

  it('check: there, different, missing, one left behind, no answer', async () => {
    await chosen(['media_player.a']);
    expect(status()).toEqual({ kind: 'missing' });
    has({ speakers: ['media_player.a'] });
    await chosen(['media_player.a']);
    expect(status()).toEqual({ kind: 'ok' });
    await chosen(['media_player.b']);
    expect(status()).toEqual({ kind: 'missing' });
    await chosen([]);
    expect(status()).toEqual({ kind: 'missing' });
    delete ha.automations[ID];
    await chosen([]);
    expect(status()).toEqual({ kind: 'idle' });
    ha.status = 502;
    await chosen(['media_player.a']);
    expect(status()).toMatchObject({ kind: 'error', problem: 'offline' });
    await chosen([]);
    expect(status()).toEqual({ kind: 'idle' });
  });

  it('writes nothing while Home Assistant does not answer properly', async () => {
    ha.status = 502;
    await writeDoorbellSpeakers(plan(['media_player.a']));
    expect(ha.log).toEqual(['GET']);
    expect(status()).toMatchObject({ kind: 'error', problem: 'offline' });
  });
});

describe('the line that says how the speakers are', () => {
  const line = (s: SpeakerStatus, off: boolean) => renderToStaticMarkup(createElement(StatusLine, { status: s, off, onRetry: () => {} }));
  const failed: SpeakerStatus = { kind: 'error', problem: 'offline', detail: 'HTTP 500' };

  it('nothing shall ring but removing the automation failed: says that it goes on ringing, then why, and offers to turn it off', () => {
    const html = line(failed, true);
    expect(html).toMatch(/doorbell\.settings\.soundOf.*doorbell\.settings\.speakersProblem\.offline \(HTTP 500\).*glas\.context\.turnOff/);
  });

  it('chosen speakers that could not be set up: only the reason, and setting up again', () => {
    const html = line(failed, false);
    expect(html).not.toContain('doorbell.settings.soundOf');
    expect(html).toContain('doorbell.settings.speakersSetup');
  });
});
