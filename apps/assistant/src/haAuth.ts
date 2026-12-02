// Who is asking: checks the Home Assistant access token the browser sends (HAPulse's own login) against Home
// Assistant itself, over its WebSocket API (`auth` + `auth/current_user`). Every active HA user may use the chat.

import { createHash } from 'node:crypto';

export interface HaUser {
  id: string;
  name: string;
  isAdmin: boolean;
}

export type ValidateToken = (token: string) => Promise<HaUser | null>;

/** WebSocket address of Home Assistant for an http(s) base URL. */
export function haWebSocketUrl(haUrl: string): string {
  return haUrl.replace(/\/+$/, '').replace(/^http/, 'ws') + '/api/websocket';
}

/** One check against Home Assistant. Null for a rejected token; throws when HA cannot be reached in time. */
export function fetchCurrentUser(haUrl: string, token: string, timeoutMs = 5000): Promise<HaUser | null> {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(haWebSocketUrl(haUrl));
    let settled = false;
    const done = (fn: () => void) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      try {
        ws.close();
      } catch {}
      fn();
    };
    const timer = setTimeout(() => done(() => reject(new Error('Home Assistant antwortet nicht'))), timeoutMs);
    ws.addEventListener('error', () => done(() => reject(new Error('Home Assistant nicht erreichbar'))));
    ws.addEventListener('close', () => done(() => reject(new Error('Verbindung zu Home Assistant beendet'))));
    ws.addEventListener('message', (ev) => {
      let msg: { type?: string; id?: number; success?: boolean; result?: { id?: string; name?: string; is_admin?: boolean } };
      try {
        msg = JSON.parse(String(ev.data));
      } catch {
        return;
      }
      if (msg.type === 'auth_required') ws.send(JSON.stringify({ type: 'auth', access_token: token }));
      else if (msg.type === 'auth_invalid') done(() => resolve(null));
      else if (msg.type === 'auth_ok') ws.send(JSON.stringify({ id: 1, type: 'auth/current_user' }));
      else if (msg.type === 'result' && msg.id === 1) {
        const r = msg.result;
        if (msg.success && r?.id) done(() => resolve({ id: r.id!, name: r.name || 'Unbekannt', isAdmin: !!r.is_admin }));
        else done(() => resolve(null));
      }
    });
  });
}

/**
 * Wraps a check with a short cache keyed by a hash of the token (the token itself is never kept), so a conversation
 * does not open a WebSocket to HA for every question. Only accepted tokens are cached.
 */
export function cachedValidator(check: ValidateToken, ttlMs = 60_000, now: () => number = Date.now): ValidateToken {
  const cache = new Map<string, { user: HaUser; until: number }>();
  return async (token) => {
    const key = createHash('sha256').update(token).digest('hex');
    const hit = cache.get(key);
    const t = now();
    if (hit && hit.until > t) return hit.user;
    if (cache.size > 500) {
      for (const [k, v] of cache) if (v.until <= t) cache.delete(k);
    }
    const user = await check(token);
    if (user) cache.set(key, { user, until: t + ttlMs });
    else cache.delete(key);
    return user;
  };
}
