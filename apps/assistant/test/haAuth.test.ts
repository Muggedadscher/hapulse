import { createHash } from 'node:crypto';
import { createServer, type Server } from 'node:http';
import type { AddressInfo, Socket } from 'node:net';
import { afterEach, describe, expect, it } from 'vitest';
import { LoginRateLimited, cachedValidator, fetchCurrentUser, haWebSocketUrl, type HaUser } from '../src/haAuth.js';

const USER: HaUser = { id: 'u1', name: 'Papa', isAdmin: false };
/** JWT-shaped test tokens (the validator refuses anything else without asking HA). */
const jwt = (s: string) => `eyJhbGciOiJIUzI1NiJ9.${Buffer.from(s.padEnd(12, '_')).toString('base64url')}.c2lnbmF0dXJlLXRlc3Q`;
const GOOD = jwt('good');

describe('haWebSocketUrl', () => {
  it('maps http(s) to ws(s)', () => {
    expect(haWebSocketUrl('http://192.0.2.10:8123')).toBe('ws://192.0.2.10:8123/api/websocket');
    expect(haWebSocketUrl('https://ha.example.org/')).toBe('wss://ha.example.org/api/websocket');
  });
});

// ---- a minimal Home Assistant WebSocket (text frames only) ----

function frame(text: string): Buffer {
  const body = Buffer.from(text);
  const head = body.length < 126 ? Buffer.from([0x81, body.length]) : Buffer.from([0x81, 126, body.length >> 8, body.length & 255]);
  return Buffer.concat([head, body]);
}

function readFrames(socket: Socket, onText: (text: string) => void): void {
  let buf = Buffer.alloc(0);
  socket.on('data', (chunk: Buffer) => {
    buf = Buffer.concat([buf, chunk]);
    for (;;) {
      if (buf.length < 2) return;
      const op = buf[0]! & 15;
      let len = buf[1]! & 127;
      let off = 2;
      if (len === 126) {
        if (buf.length < 4) return;
        len = buf.readUInt16BE(2);
        off = 4;
      }
      if (buf.length < off + 4 + len) return;
      const mask = buf.subarray(off, off + 4);
      const data = Buffer.from(buf.subarray(off + 4, off + 4 + len).map((b, i) => b ^ mask[i % 4]!));
      buf = buf.subarray(off + 4 + len);
      if (op === 8) {
        socket.end();
        return;
      }
      if (op === 1) onText(data.toString());
    }
  });
}

type Script = (msg: Record<string, unknown>, send: (m: unknown) => void, socket: Socket) => void;
let server: Server | null = null;
const received: Record<string, unknown>[] = [];

async function fakeHa(script: Script): Promise<string> {
  received.length = 0;
  server = createServer();
  server.on('upgrade', (req, socket: Socket) => {
    const accept = createHash('sha1')
      .update(`${req.headers['sec-websocket-key']}258EAFA5-E914-47DA-95CA-C5AB0DC85B11`)
      .digest('base64');
    socket.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`);
    const send = (m: unknown) => socket.write(frame(JSON.stringify(m)));
    send({ type: 'auth_required', ha_version: '2026.12.0' });
    readFrames(socket, (text) => {
      const msg = JSON.parse(text) as Record<string, unknown>;
      received.push(msg);
      script(msg, send, socket);
    });
  });
  await new Promise<void>((r) => server!.listen(0, '127.0.0.1', r));
  return `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
}

afterEach(async () => {
  if (server) {
    server.closeAllConnections();
    await new Promise((r) => server!.close(r));
    server = null;
  }
});

const realHa: Script = (msg, send) => {
  if (msg.type === 'auth') send(msg.access_token === 'tok' ? { type: 'auth_ok' } : { type: 'auth_invalid', message: 'Invalid access' });
  else if (msg.type === 'auth/current_user') {
    send({ id: msg.id, type: 'result', success: true, result: { id: 'u1', name: 'Papa', is_owner: false, is_admin: false } });
  }
};

describe('fetchCurrentUser', () => {
  it('runs the handshake and returns the user', async () => {
    const url = await fakeHa(realHa);
    expect(await fetchCurrentUser(url, 'tok')).toEqual(USER);
    expect(received).toEqual([{ type: 'auth', access_token: 'tok' }, { id: 1, type: 'auth/current_user' }]);
  });

  it('returns null for a rejected token', async () => {
    const url = await fakeHa(realHa);
    expect(await fetchCurrentUser(url, 'wrong')).toBeNull();
  });

  it('returns null when current_user fails', async () => {
    const url = await fakeHa((msg, send) => {
      if (msg.type === 'auth') send({ type: 'auth_ok' });
      else send({ id: msg.id, type: 'result', success: false, error: { code: 'unknown' } });
    });
    expect(await fetchCurrentUser(url, 'tok')).toBeNull();
  });

  it('rejects when HA hangs up or does not answer', async () => {
    const hangUp = await fakeHa((_msg, _send, socket) => socket.destroy());
    await expect(fetchCurrentUser(hangUp, 'tok')).rejects.toThrow();
    await new Promise((r) => server!.close(r));
    server = null;
    const silent = await fakeHa(() => {});
    await expect(fetchCurrentUser(silent, 'tok', 200)).rejects.toThrow('antwortet nicht');
  });

  it('rejects when Home Assistant is not reachable', async () => {
    // port 9 on loopback: nothing listens there
    await expect(fetchCurrentUser('http://127.0.0.1:9', 'x', 2000)).rejects.toThrow();
  });
});

describe('cachedValidator', () => {
  it('caches accepted tokens for the TTL', async () => {
    let t = 0;
    const calls: string[] = [];
    const v = cachedValidator(
      async (token) => {
        calls.push(token);
        return token === GOOD ? USER : null;
      },
      { ttlMs: 1000, now: () => t },
    );
    expect(await v(GOOD)).toEqual(USER);
    expect(await v(GOOD)).toEqual(USER);
    expect(calls).toHaveLength(1);
    t = 1001;
    await v(GOOD);
    expect(calls).toHaveLength(2);
  });

  it('never sends malformed tokens to HA and remembers rejected ones', async () => {
    let t = 0;
    const calls: string[] = [];
    const v = cachedValidator(
      async (token) => {
        calls.push(token);
        return null;
      },
      { rejectTtlMs: 5000, now: () => t },
    );
    expect(await v('nope')).toBeNull();
    expect(await v('a.b.c')).toBeNull();
    expect(calls).toHaveLength(0);
    const bad = jwt('bad');
    expect(await v(bad)).toBeNull();
    expect(await v(bad)).toBeNull();
    expect(calls).toHaveLength(1);
    t = 5001;
    await v(bad);
    expect(calls).toHaveLength(2);
  });

  it('pauses checks after too many rejections in a minute', async () => {
    let t = 0;
    const calls: string[] = [];
    const v = cachedValidator(
      async (token) => {
        calls.push(token);
        return token === GOOD ? USER : null;
      },
      { maxRejectsPerMinute: 3, now: () => t },
    );
    // the good token is known before the flood
    expect(await v(GOOD)).toEqual(USER);
    for (let i = 0; i < 3; i++) expect(await v(jwt(`bad${i}`))).toBeNull();
    await expect(v(jwt('bad3'))).rejects.toBeInstanceOf(LoginRateLimited);
    expect(calls).toHaveLength(4);
    // a cached good token still works
    expect(await v(GOOD)).toEqual(USER);
    t = 60_001;
    expect(await v(jwt('bad3'))).toBeNull();
  });

  it('does not cache errors', async () => {
    let fail = true;
    const v = cachedValidator(async () => {
      if (fail) throw new Error('down');
      return USER;
    });
    await expect(v(GOOD)).rejects.toThrow('down');
    fail = false;
    expect(await v(GOOD)).toEqual(USER);
  });
});
