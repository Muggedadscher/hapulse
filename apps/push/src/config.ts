// Settings of the service: environment variables from /etc/hapulse-push/env (env.example).

import { readFileSync } from 'node:fs';
import type { ApnsEnv, ApnsKey } from './apns.js';

export interface Config {
  haUrl: string;
  haToken: string;
  sentinel: { url: string; token: string } | null;
  keys: Partial<Record<ApnsEnv, ApnsKey>>;
  topic: string;
  dataDir: string;
  timeZone: string;
  listenHost: string;
  port: number;
  allowedPeers: string[];
  /** Home Assistant user id of the one person the family can write to from the assistant; null: nobody. */
  messageTo: string | null;
}

type Env = Record<string, string | undefined>;

function need(env: Env, name: string): string {
  const v = env[name]?.trim();
  if (!v) throw new Error(`${name} fehlt`);
  return v;
}

/** One key: file, key id and team id belong together. Null if no file is named. */
function apnsKey(env: Env, prefix: string, read: (file: string) => string): ApnsKey | null {
  const file = env[`${prefix}_FILE`]?.trim();
  if (!file) return null;
  const pem = read(file);
  if (!pem.includes('PRIVATE KEY')) throw new Error(`${prefix}_FILE ist kein Schlüssel von Apple (.p8)`);
  const id = (name: string) => {
    const v = need(env, name);
    if (!/^[A-Z0-9]{10}$/.test(v)) throw new Error(`${name} muss 10 Zeichen haben`);
    return v;
  };
  return { pem, keyId: id(`${prefix}_ID`), teamId: id('APNS_TEAM_ID') };
}

export function loadConfig(env: Env = process.env, read = (file: string) => readFileSync(file, 'utf8')): Config {
  const haUrl = need(env, 'HA_URL').replace(/\/+$/, '');
  if (!/^https?:\/\/[^/]+$/.test(haUrl)) throw new Error('HA_URL muss wie http://192.0.2.10:8123 aussehen');
  // Apple's new keys are for one environment only; an older key without that limit may be named for both
  const production = apnsKey(env, 'APNS_KEY', read);
  const sandbox = apnsKey(env, 'APNS_SANDBOX_KEY', read);
  const port = Number(env.PUSH_PORT ?? 8788);
  if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error('PUSH_PORT ist kein Port');
  const timeZone = env.PUSH_TIME_ZONE?.trim() || 'Europe/Berlin';
  try {
    new Intl.DateTimeFormat('de', { timeZone });
  } catch {
    throw new Error('PUSH_TIME_ZONE ist keine Zeitzone');
  }
  const messageTo = env.PUSH_MESSAGE_TO?.trim() || null;
  if (messageTo && !/^[0-9a-f]{32}$/.test(messageTo)) throw new Error('PUSH_MESSAGE_TO ist keine Benutzer-ID von Home Assistant (32 Zeichen, 0-9 und a-f)');
  const url = env.SENTINEL_URL?.trim() ?? '';
  const token = env.SENTINEL_TOKEN?.trim() ?? '';
  return {
    haUrl,
    haToken: need(env, 'HA_TOKEN'),
    sentinel: url || token ? { url, token } : null,
    keys: { ...(production ? { production } : {}), ...(sandbox ? { sandbox } : {}) },
    topic: env.APNS_TOPIC?.trim() || 'de.schleerag.hapulse',
    dataDir: env.PUSH_DATA_DIR?.trim() || '/var/lib/hapulse-push',
    timeZone,
    listenHost: env.PUSH_LISTEN?.trim() || '127.0.0.1',
    port,
    allowedPeers: (env.PUSH_ALLOWED_PEERS ?? '127.0.0.1').split(',').map((s) => s.trim()).filter(Boolean),
    messageTo,
  };
}
