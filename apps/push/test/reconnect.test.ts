import { HAConnection } from '@hapulse/core';
import { Connection } from 'home-assistant-js-websocket';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

type Msg = { id: number; type: string; [key: string]: unknown };

/** One WebSocket to Home Assistant; `answer` decides what is accepted. */
class Socket {
  readonly OPEN = 1;
  readyState = 1;
  haVersion = '2026.12.1';
  sent: Msg[] = [];
  #on: Record<string, ((e: unknown) => void)[]> = {};
  constructor(private readonly answer: (m: Msg) => 'ok' | 'refuse' | 'silent') {}
  addEventListener(type: string, cb: (e: unknown) => void) {
    (this.#on[type] ??= []).push(cb);
  }
  removeEventListener(type: string, cb: (e: unknown) => void) {
    this.#on[type] = (this.#on[type] ?? []).filter((x) => x !== cb);
  }
  send(text: string) {
    const m = JSON.parse(text) as Msg;
    this.sent.push(m);
    const how = this.answer(m);
    if (how === 'silent') return;
    const reply = how === 'ok' ? { success: true, result: null } : { success: false, error: { code: 'unknown_command', message: 'Unknown command.' } };
    queueMicrotask(() => this.receive({ id: m.id, type: 'result', ...reply }));
  }
  receive(data: unknown) {
    for (const cb of this.#on.message ?? []) cb({ data: JSON.stringify(data) });
  }
  event(id: number, event: unknown) {
    this.receive({ id, type: 'event', event });
  }
  close() {
    this.readyState = 3;
    for (const cb of [...(this.#on.close ?? [])]) cb({});
  }
  of(type: string) {
    return this.sent.filter((m) => m.type === type);
  }
}

const WEATHER = 'weather/subscribe_forecast';
const unhandled: unknown[] = [];
const note = (e: unknown) => void unhandled.push(e);

/** The real library and the real wrapper on `sockets`, the first one connected, the others for the reconnects. */
function connect(...sockets: Socket[]) {
  const rest = sockets.slice(1);
  const conn = new Connection(sockets[0] as never, { setupRetry: 0, createSocket: async () => rest.shift() as never });
  return new HAConnection(conn);
}
const wait = (ms = 0) => vi.advanceTimersByTimeAsync(ms);
/** Unhandled rejections are reported after the microtasks, by the real event loop. */
const settle = async () => {
  vi.useRealTimers();
  await new Promise((r) => setTimeout(r, 5));
};

describe('a restart of Home Assistant', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    unhandled.length = 0;
    process.on('unhandledRejection', note);
  });
  afterEach(() => {
    process.off('unhandledRejection', note);
    vi.useRealTimers();
    vi.restoreAllMocks();
  });

  it('asks again until the starting house accepts, and never leaves a rejection behind', async () => {
    let started = false;
    const a = new Socket(() => 'ok');
    const b = new Socket(() => (started ? 'ok' : 'refuse'));
    const ha = connect(a, b);
    const hours = vi.fn();
    const settings = vi.fn();
    ha.subscribeWeatherForecast('weather.haus', 'hourly', hours);
    ha.subscribeSystemData('hapulse:global', settings);
    await wait();
    a.close();
    await wait(1);
    expect(b.of(WEATHER)).toHaveLength(1);
    await wait(5_000);
    expect(b.of(WEATHER)).toHaveLength(2);
    started = true;
    await wait(10_000);
    expect(b.of(WEATHER)).toHaveLength(3);
    expect(b.of('frontend/subscribe_system_data')).toHaveLength(3);
    await wait(10 * 60_000);
    expect(b.sent).toHaveLength(6);

    b.event(b.of('frontend/subscribe_system_data')[2]!.id, { value: { a: 1 } });
    b.event(b.of(WEATHER)[2]!.id, { type: 'hourly', forecast: [] });
    expect(settings).toHaveBeenCalledExactlyOnceWith({ a: 1 });
    expect(hours).toHaveBeenCalledTimes(1);
    await settle();
    expect(unhandled).toEqual([]);
  });

  it('stops asking a Home Assistant that does not know the command, until the next connection', async () => {
    const a = new Socket(() => 'refuse');
    const b = new Socket(() => 'ok');
    const ha = connect(a, b);
    ha.subscribeSystemData('hapulse:global', () => {});
    await wait(60 * 60_000);
    expect(a.sent).toHaveLength(8);
    expect(console.warn).toHaveBeenCalledTimes(1);
    a.close();
    await wait(1);
    expect(b.sent).toHaveLength(1);
  });

  it('unsubscribing right after the reconnect sends no number of the old connection', async () => {
    const a = new Socket(() => 'ok');
    const b = new Socket((m) => (m.type === WEATHER ? 'silent' : 'refuse'));
    const ha = connect(a, b);
    const stop = ha.subscribeWeatherForecast('weather.haus', 'hourly', () => {});
    await wait();
    a.close();
    await wait(1);
    stop();
    await wait(60_000);
    expect(b.sent.map((m) => m.type)).toEqual([WEATHER]);
    // accepted after all: given back, and Home Assistant's refusal of that harms nobody
    b.receive({ id: b.sent[0]!.id, type: 'result', success: true, result: null });
    await wait();
    expect(b.sent.map((m) => m.type)).toEqual([WEATHER, 'unsubscribe_events']);
    expect(b.sent[1]!.subscription).toBe(b.sent[0]!.id);
    await settle();
    expect(unhandled).toEqual([]);
  });

  it('a connection cut while unsubscribing leaves no rejection behind', async () => {
    const a = new Socket((m) => (m.type === 'unsubscribe_events' ? 'silent' : 'ok'));
    const b = new Socket(() => 'ok');
    const ha = connect(a, b);
    const stop = ha.subscribeWeatherForecast('weather.haus', 'hourly', () => {});
    await wait();
    stop();
    a.close();
    await wait(60_000);
    expect(b.sent).toEqual([]);
    await settle();
    expect(unhandled).toEqual([]);
  });
});
