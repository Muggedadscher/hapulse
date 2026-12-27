// Apple's push service over HTTP/2 (developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns).
// One open connection per environment, one signed token per key, renewed every 40 minutes (Apple: not more often than
// every 20, not later than every 60).

import { createPrivateKey, randomUUID, sign, type KeyObject } from 'node:crypto';
import { connect, constants, type ClientHttp2Session } from 'node:http2';

export type ApnsEnv = 'production' | 'sandbox';

export interface ApnsKey {
  /** PEM text of the .p8 file. */
  pem: string;
  keyId: string;
  teamId: string;
}

export interface ApnsRequest {
  env: ApnsEnv;
  token: string;
  /** Same id = the same notification. A Live Activity has none, its token names it. */
  collapseId?: string;
  /** A push for a Live Activity: another kind and another topic. */
  live?: boolean;
  priority: 5 | 10;
  /** Epoch seconds until Apple keeps trying. */
  expiration: number;
  payload: string;
}

/** `gone` = this address is dead, forget it. `retry` = try again. `failed` = our mistake, trying again does not help. */
export type ApnsResult =
  | { state: 'sent' }
  | { state: 'gone'; reason: string; /** Apple knows it since then (epoch ms). */ since?: number }
  | { state: 'retry'; reason: string; afterMs: number }
  | { state: 'failed'; reason: string };

export interface ApnsSender {
  send(req: ApnsRequest): Promise<ApnsResult>;
  /** Whether a key for this environment is there. */
  ready(env: ApnsEnv): boolean;
}

export const APNS_HOSTS: Record<ApnsEnv, string> = {
  production: 'https://api.push.apple.com',
  sandbox: 'https://api.sandbox.push.apple.com',
};

const JWT_TTL_MS = 40 * 60_000;
const REQUEST_TIMEOUT_MS = 8_000;
/** Apple: 5xx may be tried again after 15 minutes. */
const SERVER_RETRY_MS = 15 * 60_000;
const NETWORK_RETRY_MS = 3_000;
/** An idle connection is checked this often (Apple allows a ping after an hour without traffic). */
const PING_MS = 60 * 60_000;

const GONE = new Set(['BadDeviceToken', 'DeviceTokenNotForTopic', 'Unregistered', 'ExpiredToken']);

const b64 = (v: string | Buffer) => Buffer.from(v).toString('base64url');

/** The signed token Apple wants (ES256). */
export function apnsJwt(key: KeyObject, keyId: string, teamId: string, nowMs: number): string {
  const head = `${b64(JSON.stringify({ alg: 'ES256', kid: keyId }))}.${b64(JSON.stringify({ iss: teamId, iat: Math.floor(nowMs / 1000) }))}`;
  return `${head}.${b64(sign('sha256', Buffer.from(head), { key, dsaEncoding: 'ieee-p1363' }))}`;
}

export class Apns implements ApnsSender {
  readonly #keys = new Map<ApnsEnv, { key: KeyObject; keyId: string; teamId: string; jwt: string; jwtAt: number }>();
  readonly #sessions = new Map<ApnsEnv, { session: ClientHttp2Session; usedAt: number }>();
  readonly #ping: NodeJS.Timeout;

  constructor(
    keys: Partial<Record<ApnsEnv, ApnsKey>>,
    private readonly topic: string,
    private readonly hosts: Record<ApnsEnv, string> = APNS_HOSTS,
    private readonly now: () => number = Date.now,
    private readonly timeoutMs = REQUEST_TIMEOUT_MS,
  ) {
    for (const env of ['production', 'sandbox'] as const) {
      const k = keys[env];
      if (k) this.#keys.set(env, { key: createPrivateKey(k.pem), keyId: k.keyId, teamId: k.teamId, jwt: '', jwtAt: 0 });
    }
    this.#ping = setInterval(() => this.#pingIdle(), PING_MS / 4);
    this.#ping.unref();
  }

  ready(env: ApnsEnv): boolean {
    return this.#keys.has(env);
  }

  close(): void {
    clearInterval(this.#ping);
    for (const { session } of this.#sessions.values()) session.close();
    this.#sessions.clear();
  }

  #pingIdle(): void {
    for (const s of this.#sessions.values()) {
      if (this.now() - s.usedAt < PING_MS || s.session.destroyed) continue;
      s.usedAt = this.now();
      const timer = setTimeout(() => s.session.destroy(), this.timeoutMs);
      s.session.ping((err) => {
        clearTimeout(timer);
        if (err) s.session.destroy();
      });
    }
  }

  #jwt(env: ApnsEnv): string | null {
    const k = this.#keys.get(env);
    if (!k) return null;
    if (!k.jwt || this.now() - k.jwtAt >= JWT_TTL_MS) {
      k.jwt = apnsJwt(k.key, k.keyId, k.teamId, this.now());
      k.jwtAt = this.now();
    }
    return k.jwt;
  }

  #session(env: ApnsEnv): ClientHttp2Session {
    const open = this.#sessions.get(env);
    if (open && !open.session.closed && !open.session.destroyed) {
      open.usedAt = this.now();
      return open.session;
    }
    const session = connect(this.hosts[env]);
    const drop = () => {
      if (this.#sessions.get(env)?.session === session) this.#sessions.delete(env);
    };
    session.on('error', drop);
    session.on('close', drop);
    // Apple closes a connection with GOAWAY: what runs may finish, the next request opens a new one
    session.on('goaway', () => {
      drop();
      session.close();
    });
    session.unref();
    this.#sessions.set(env, { session, usedAt: this.now() });
    return session;
  }

  async send(req: ApnsRequest): Promise<ApnsResult> {
    const jwt = this.#jwt(req.env);
    if (!jwt) return { state: 'failed', reason: 'NoKey' };
    let res: { status: number; reason: string; timestamp?: number };
    try {
      res = await this.#post(req, jwt);
    } catch (e) {
      return { state: 'retry', reason: (e as Error).message, afterMs: NETWORK_RETRY_MS };
    }
    const { status, reason } = res;
    if (status === 200) return { state: 'sent' };
    if (status === 410 || GONE.has(reason)) return { state: 'gone', reason, ...(res.timestamp ? { since: res.timestamp } : {}) };
    if (reason === 'ExpiredProviderToken') {
      // only a wrong clock gets here; the next token is signed anew
      const k = this.#keys.get(req.env)!;
      k.jwt = '';
      return { state: 'retry', reason, afterMs: NETWORK_RETRY_MS };
    }
    if (status === 429) return { state: 'retry', reason, afterMs: 60_000 };
    if (status >= 500) return { state: 'retry', reason, afterMs: SERVER_RETRY_MS };
    return { state: 'failed', reason };
  }

  #post(req: ApnsRequest, jwt: string): Promise<{ status: number; reason: string; timestamp?: number }> {
    return new Promise((resolve, reject) => {
      let session: ClientHttp2Session;
      try {
        session = this.#session(req.env);
      } catch (e) {
        reject(e as Error);
        return;
      }
      const onSession = (e?: Error) => finish(() => reject(e ?? new Error('connection closed')));
      const timer = setTimeout(() => {
        // a connection that swallows requests would swallow the next one too
        finish(() => reject(new Error('timeout')));
        session.destroy();
      }, this.timeoutMs);
      let done = false;
      const finish = (fn: () => void) => {
        if (done) return;
        done = true;
        clearTimeout(timer);
        session.off('error', onSession);
        fn();
      };
      session.once('error', onSession);
      const stream = session.request({
        [constants.HTTP2_HEADER_METHOD]: 'POST',
        [constants.HTTP2_HEADER_PATH]: `/3/device/${req.token}`,
        authorization: `bearer ${jwt}`,
        'apns-id': randomUUID(),
        'apns-topic': req.live ? `${this.topic}.push-type.liveactivity` : this.topic,
        'apns-push-type': req.live ? 'liveactivity' : 'alert',
        'apns-priority': String(req.priority),
        'apns-expiration': String(req.expiration),
        ...(req.collapseId ? { 'apns-collapse-id': req.collapseId } : {}),
      });
      let status = 0;
      let body = '';
      stream.setEncoding('utf8');
      stream.on('response', (h) => (status = Number(h[':status'])));
      stream.on('data', (c: string) => {
        if (body.length < 4096) body += c;
      });
      stream.on('error', (e) => finish(() => reject(e)));
      stream.on('close', () =>
        finish(() => {
          if (!status) return reject(new Error('no answer'));
          let info: { reason?: unknown; timestamp?: unknown } = {};
          try {
            info = body ? (JSON.parse(body) as typeof info) : {};
          } catch {}
          resolve({
            status,
            reason: typeof info.reason === 'string' ? info.reason : `status ${status}`,
            ...(typeof info.timestamp === 'number' ? { timestamp: info.timestamp } : {}),
          });
        }),
      );
      stream.end(req.payload);
    });
  }
}
