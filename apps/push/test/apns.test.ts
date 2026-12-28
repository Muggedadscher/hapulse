import { createPublicKey, generateKeyPairSync, verify } from 'node:crypto';
import { createServer, type Http2Server, type IncomingHttpHeaders, type ServerHttp2Session, type ServerHttp2Stream } from 'node:http2';
import type { AddressInfo } from 'node:net';
import { afterEach, describe, expect, it } from 'vitest';
import { Apns, type ApnsRequest } from '../src/apns.js';
import { NOW } from './helpers.js';

const { privateKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
const pem = privateKey.export({ type: 'pkcs8', format: 'pem' }) as string;
const REQ: ApnsRequest = { env: 'production', token: 'ab12', collapseId: 'ring-1', priority: 10, expiration: 1234, payload: '{"aps":{}}' };

let server: Http2Server | null = null;
let apns: Apns | null = null;
let clock = NOW;
const seen: { headers: IncomingHttpHeaders; body: string }[] = [];
const sessions: ServerHttp2Session[] = [];

async function start(answer: () => { status: number; body?: object } | null, timeoutMs = 500) {
  seen.length = sessions.length = 0;
  clock = NOW;
  server = createServer();
  server.on('session', (s) => sessions.push(s));
  server.on('stream', (stream: ServerHttp2Stream, headers) => {
    let body = '';
    stream.on('data', (c) => (body += c));
    stream.on('end', () => {
      seen.push({ headers, body });
      const a = answer();
      if (!a) return;
      stream.respond({ ':status': a.status });
      stream.end(a.body ? JSON.stringify(a.body) : undefined);
    });
    stream.on('error', () => {});
  });
  await new Promise<void>((r) => server!.listen(0, '127.0.0.1', r));
  const host = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  apns = new Apns({ production: { pem, keyId: 'KEY1234567', teamId: 'TEAM123456' } }, 'org.example.app', { production: host, sandbox: host }, () => clock, timeoutMs);
  return apns;
}
afterEach(async () => {
  apns?.close();
  for (const s of sessions) s.destroy();
  await new Promise((r) => (server ? server.close(r) : r(null)));
  server = apns = null;
});

describe('Apple', () => {
  it('sends what Apple wants, signed, over one connection', async () => {
    const a = await start(() => ({ status: 200 }));
    expect(await a.send(REQ)).toEqual({ state: 'sent' });
    expect(await a.send(REQ)).toEqual({ state: 'sent' });
    expect(sessions).toHaveLength(1);
    const { headers, body } = seen[0]!;
    expect(body).toBe(REQ.payload);
    expect(headers).toMatchObject({ ':path': '/3/device/ab12', 'apns-topic': 'org.example.app', 'apns-push-type': 'alert', 'apns-priority': '10', 'apns-expiration': '1234', 'apns-collapse-id': 'ring-1' });
    const [h, c, s] = headers.authorization!.replace('bearer ', '').split('.');
    expect(JSON.parse(Buffer.from(h!, 'base64url').toString())).toEqual({ alg: 'ES256', kid: 'KEY1234567' });
    expect(JSON.parse(Buffer.from(c!, 'base64url').toString())).toEqual({ iss: 'TEAM123456', iat: Math.floor(NOW / 1000) });
    expect(verify('sha256', Buffer.from(`${h}.${c}`), { key: createPublicKey(privateKey), dsaEncoding: 'ieee-p1363' }, Buffer.from(s!, 'base64url'))).toBe(true);
  });

  it('sends a Live Activity under its own topic', async () => {
    const a = await start(() => ({ status: 200 }));
    const { collapseId: _none, ...req } = REQ;
    await a.send({ ...req, live: true });
    expect(seen[0]!.headers).toMatchObject({ 'apns-topic': 'org.example.app.push-type.liveactivity', 'apns-push-type': 'liveactivity' });
    expect(seen[0]!.headers['apns-collapse-id']).toBeUndefined();
  });

  it('renews the signature after 40 minutes, not before', async () => {
    const a = await start(() => ({ status: 200 }));
    await a.send(REQ);
    clock += 39 * 60_000;
    await a.send(REQ);
    clock += 60_000;
    await a.send(REQ);
    const auth = seen.map((s) => s.headers.authorization);
    expect(auth[1]).toBe(auth[0]);
    expect(auth[2]).not.toBe(auth[0]);
  });

  it.each([
    [410, { reason: 'Unregistered', timestamp: 5 }, { state: 'gone', reason: 'Unregistered', since: 5 }],
    [400, { reason: 'BadDeviceToken' }, { state: 'gone', reason: 'BadDeviceToken' }],
    [400, { reason: 'PayloadEmpty' }, { state: 'failed', reason: 'PayloadEmpty' }],
    [403, { reason: 'InvalidProviderToken' }, { state: 'failed', reason: 'InvalidProviderToken' }],
    [403, { reason: 'ExpiredProviderToken' }, { state: 'retry', reason: 'ExpiredProviderToken', afterMs: 3_000 }],
    [429, { reason: 'TooManyRequests' }, { state: 'retry', reason: 'TooManyRequests', afterMs: 60_000 }],
    [503, { reason: 'ServiceUnavailable' }, { state: 'retry', reason: 'ServiceUnavailable', afterMs: 900_000 }],
  ])('%i %o', async (status, body, result) => {
    const a = await start(() => ({ status, body }));
    expect(await a.send(REQ)).toEqual(result);
  });

  it('gives up on a silent or lost connection and opens a new one', async () => {
    let silent = true;
    const a = await start(() => (silent ? null : { status: 200 }), 150);
    expect(await a.send(REQ)).toMatchObject({ state: 'retry' });
    silent = false;
    expect(await a.send(REQ)).toEqual({ state: 'sent' });
    sessions.at(-1)!.goaway();
    await new Promise((r) => setTimeout(r, 50));
    expect(await a.send(REQ)).toEqual({ state: 'sent' });
    for (const s of sessions) s.destroy();
    await new Promise((r) => setTimeout(r, 50));
    expect(await a.send(REQ)).toEqual({ state: 'sent' });
  });

  it('without a key or without a network', async () => {
    const a = await start(() => ({ status: 200 }));
    expect(a.ready('sandbox')).toBe(false);
    expect(await a.send({ ...REQ, env: 'sandbox' })).toEqual({ state: 'failed', reason: 'NoKey' });
    const lost = new Apns({ production: { pem, keyId: 'K', teamId: 'T' } }, 't', { production: 'http://127.0.0.1:1', sandbox: '' });
    expect(await lost.send(REQ)).toMatchObject({ state: 'retry' });
    lost.close();
  });
});
