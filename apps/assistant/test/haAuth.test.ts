import { describe, expect, it } from 'vitest';
import { cachedValidator, fetchCurrentUser, haWebSocketUrl, type HaUser } from '../src/haAuth.js';

const USER: HaUser = { id: 'u1', name: 'Papa', isAdmin: false };

describe('haWebSocketUrl', () => {
  it('maps http(s) to ws(s)', () => {
    expect(haWebSocketUrl('http://192.0.2.10:8123')).toBe('ws://192.0.2.10:8123/api/websocket');
    expect(haWebSocketUrl('https://ha.example.org/')).toBe('wss://ha.example.org/api/websocket');
  });
});

describe('fetchCurrentUser', () => {
  it('rejects when Home Assistant is not reachable', async () => {
    // port 9 on loopback: nothing listens there
    await expect(fetchCurrentUser('http://127.0.0.1:9', 'x', 2000)).rejects.toThrow();
  });
});

describe('cachedValidator', () => {
  it('caches accepted tokens for the TTL, never rejected ones', async () => {
    let t = 0;
    const calls: string[] = [];
    const v = cachedValidator(
      async (token) => {
        calls.push(token);
        return token === 'good' ? USER : null;
      },
      1000,
      () => t,
    );
    expect(await v('good')).toEqual(USER);
    expect(await v('good')).toEqual(USER);
    expect(calls).toEqual(['good']);
    t = 1001;
    await v('good');
    expect(calls).toEqual(['good', 'good']);
    expect(await v('bad')).toBeNull();
    expect(await v('bad')).toBeNull();
    expect(calls.filter((c) => c === 'bad')).toHaveLength(2);
  });

  it('does not cache errors', async () => {
    let fail = true;
    const v = cachedValidator(async () => {
      if (fail) throw new Error('down');
      return USER;
    });
    await expect(v('good')).rejects.toThrow('down');
    fail = false;
    expect(await v('good')).toEqual(USER);
  });
});
