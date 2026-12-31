/**
 * Back from Home Assistant's sign-in page (2026-12-31): the browser may bring HAPulse back exactly as it was left
 * (back/forward cache). The store then still said "connecting" and only a reload helped. The same with a real browser:
 * `glas-shots.cjs checks --part pages` → pagesKeep, onboarding (`cache`).
 */
import { beforeEach, describe, expect, it, vi } from 'vitest';

const saved = new Map<string, string>();
const page = Object.assign(new EventTarget(), { location: { origin: 'https://dash', pathname: '/onboarding', search: '', hash: '' } });
vi.stubGlobal('window', page);
vi.stubGlobal('localStorage', {
  getItem: (k: string) => saved.get(k) ?? null,
  setItem: (k: string, v: string) => void saved.set(k, v),
  removeItem: (k: string) => void saved.delete(k),
});

const startHASignIn = vi.fn();
vi.mock('@hapulse/core', async (original) => ({ ...await original<object>(), startHASignIn: (o: unknown) => startHASignIn(o) }));

const { useConnectionStore } = await import('../src/stores/connectionStore');
const status = () => useConnectionStore.getState().status;
const show = (persisted: boolean) => page.dispatchEvent(Object.assign(new Event('pageshow'), { persisted }));

describe('back from the sign-in page of Home Assistant', () => {
  beforeEach(() => {
    saved.clear();
    startHASignIn.mockReset();
    useConnectionStore.setState({ status: 'idle', error: undefined });
  });

  it('no longer waits, and can start again', () => {
    startHASignIn.mockReturnValue(new Promise(() => {})); // the page leaves, the call never answers
    for (let i = 0; i < 2; i++) {
      void useConnectionStore.getState().signInWithHomeAssistant('https://ha.example/');
      expect(status()).toBe('connecting');
      show(true);
      expect(status()).toBe('idle');
    }
    expect(startHASignIn).toHaveBeenCalledTimes(2);
  });

  it('keeps what the callback needs: "forward" can still finish the sign-in', () => {
    startHASignIn.mockReturnValue(new Promise(() => {}));
    void useConnectionStore.getState().signInWithHomeAssistant('https://ha.example/');
    show(true);
    expect(JSON.parse(saved.get('hapulse:connection')!)).toEqual({ url: 'https://ha.example', mode: 'oauth' });
  });

  it('leaves a page that was loaded anew alone, and a sign-in that failed or was seen before', async () => {
    startHASignIn.mockReturnValueOnce(new Promise(() => {}));
    void useConnectionStore.getState().signInWithHomeAssistant('https://ha.example');
    show(false);
    expect(status()).toBe('connecting');
    show(true);
    startHASignIn.mockRejectedValueOnce(new Error('bad address'));
    await expect(useConnectionStore.getState().signInWithHomeAssistant('https://ha.example')).rejects.toThrow('bad address');
    useConnectionStore.setState({ status: 'connected' });
    show(true);
    expect(status()).toBe('connected');
  });
});
