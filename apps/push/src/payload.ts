// A note as Apple gets it for one device: words in the device's language, sound and level, and under `hp` what the app
// needs. The picture is only an address of this house: Apple carries text, never pictures.

import { DANGER_KINDS, type Note, type NoteData, type NoteLevel } from './note.js';
import { MAX_REPLIES, type Prefs } from './prefs.js';
import { renderText } from './text.js';

/** Apple refuses more (alert notifications). */
export const MAX_PAYLOAD = 4096;

export interface PayloadDevice {
  locale: string;
  /** iOS allows this app critical alerts (Apple's permission and the person's). */
  critical: boolean;
}

export interface HpPayload extends NoteData {
  v: 1;
  kind: Note['kind'];
  id: string;
  /** Address of the picture; with `/live` appended the current one, while the doorbell's window is open. */
  picture?: string;
  live?: boolean;
  /** The text without a picture, if loading it fails. */
  noPicture?: string;
  /** The language of the words, for the app's large view. */
  locale?: string;
}

export interface Payload {
  aps: Record<string, unknown>;
  hp: HpPayload;
}

const THREADS: Partial<Record<Note['kind'], string>> = { gas: 'danger', smoke: 'danger', leak: 'danger', alarm: 'danger', camera: 'faults', fault: 'faults' };
/** Which of a stack or summary comes first. */
const RELEVANCE: Record<NoteLevel, number> = { critical: 1, 'time-sensitive': 0.9, active: 0.5, passive: 0.1 };

function soundOf(note: Note, level: NoteLevel, prefs: Prefs): unknown {
  if (level === 'passive') return undefined;
  if (level === 'critical') return { critical: 1, name: 'alarm.caf', volume: 1 };
  if (DANGER_KINDS.has(note.kind)) return 'alarm.caf';
  if (note.kind !== 'ring') return 'default';
  return prefs.ringSound === 'off' ? undefined : prefs.ringSound === 'gong' ? 'gong.caf' : 'default';
}

export function buildPayload(note: Note, device: PayloadDevice, prefs: Prefs, pictureUrl: string | null, timeZone: string): Payload {
  const level: NoteLevel = note.level === 'critical' && !device.critical ? 'time-sensitive' : note.level;
  const words = (t: Note['title']) => renderText(t, device.locale, timeZone);
  const sound = soundOf(note, level, prefs);
  const picture = note.kind === 'ring' && !prefs.ringPicture ? null : pictureUrl;
  const replies = note.data.replies?.filter((r) => !prefs.ringRepliesOff.includes(r)).slice(0, MAX_REPLIES);
  const { replies: _all, replyEntity, ...data } = note.data;
  const hp: HpPayload = {
    v: 1,
    kind: note.kind,
    id: note.id,
    locale: device.locale,
    ...data,
    ...(replies?.length ? { replies, replyEntity } : {}),
    ...(picture ? { picture } : {}),
    ...(picture && note.picture?.type === 'snapshot' && note.picture.live ? { live: true } : {}),
    ...(picture && note.kind === 'ring' && !note.data.done ? { noPicture: words({ key: 'push.ring.noPicture' }) } : {}),
  };
  const payload: Payload = {
    aps: {
      alert: { title: words(note.title), body: words(note.body) },
      category: note.data.done ? `${note.kind}-done` : note.kind,
      'thread-id': THREADS[note.kind] ?? note.kind,
      'interruption-level': level,
      'relevance-score': RELEVANCE[level],
      ...(sound === undefined ? {} : { sound }),
      ...(picture ? { 'mutable-content': 1 } : {}),
    },
    hp,
  };
  return fit(payload);
}

/** Long names in a big house: the extras go first, the text last. A note must never fail for its size. */
function fit(p: Payload): Payload {
  const size = () => Buffer.byteLength(JSON.stringify(p));
  for (const k of ['dry', 'windows', 'rain'] as const) {
    if (size() <= MAX_PAYLOAD) return p;
    delete p.hp[k];
  }
  const alert = p.aps.alert as { title: string; body: string };
  const cut = (s: string, n: number) => ([...s].length > n ? `${[...s].slice(0, n - 1).join('')}…` : s);
  if (size() > MAX_PAYLOAD) p.aps.alert = { title: cut(alert.title, 120), body: cut(alert.body, 400) };
  if (size() > MAX_PAYLOAD) {
    delete p.hp.replies;
    delete p.hp.replyEntity;
  }
  return p;
}
