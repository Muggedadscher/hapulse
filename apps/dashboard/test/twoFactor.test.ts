// [fork] Two-factor sign-in (account/): what the browser needs of Home Assistant's answers, and the setup that outlives its
// window. The rules shared with the app are checked against it (apps/ios/tools/export, twofactor.json).
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { readTwoFactorAnswer, totpCode } from '@hapulse/core';
import { appleDevice, codeDevice } from '../src/account/device';

const api = vi.hoisted(() => ({ startTwoFactor: vi.fn(), confirmTwoFactor: vi.fn(), refreshTwoFactor: vi.fn(), setTwoFactorState: vi.fn() }));
vi.mock('../src/account/twoFactorApi', () => api);
const { useTwoFactorStore } = await import('../src/account/twoFactorStore');

const form = (secret: string, wrongCode = false) => ({ kind: 'form', setup: { flowId: secret, secret, qr: '' }, wrongCode });
const store = () => useTwoFactorStore.getState();

it('the QR code can stand in an <img>: Home Assistant sends it without a namespace and a view box', () => {
  const answer = readTwoFactorAnswer({
    type: 'form', flow_id: 'f', description_placeholders: { code: 'ABC234', qr_code: '<svg height="228" width="244" class="pyqrcode"><path/></svg>' },
  });
  expect(answer.kind === 'form' && answer.setup.qr).toBe(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 244 228" height="228" width="244" class="pyqrcode"><path/></svg>',
  );
});

it('knows which password app fits the device', () => {
  const device = (userAgent: string, maxTouchPoints = 0) => codeDevice({ userAgent, maxTouchPoints });
  expect(device('Mozilla/5.0 (iPhone; CPU iPhone OS 27_0 like Mac OS X)', 5)).toBe('apple');
  expect(device('Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)', 5)).toBe('apple');
  expect(device('Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)')).toBe('desktop');
  expect(device('Mozilla/5.0 (Linux; Android 16; Pixel 9)', 5)).toBe('android');
  const name = (userAgent: string, maxTouchPoints = 0) => appleDevice({ userAgent, maxTouchPoints });
  expect(name('Mozilla/5.0 (iPhone; CPU iPhone OS 27_0 like Mac OS X)', 5)).toBe('iPhone');
  expect(name('Mozilla/5.0 (iPad; CPU OS 27_0 like Mac OS X)', 5)).toBe('iPad');
  expect(name('Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)', 5)).toBe('iPad');
  expect(name('Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)')).toBe('iPhone');
});

const NOW = new Date('2026-12-31T10:00:05Z');
/** The code of the demo's secret, so many half minutes before NOW. */
const codeAt = (ago: number) => totpCode('JBSWY3DPEHPK3PXP', Math.floor(NOW.getTime() / 30_000) - ago);

describe('the setup', () => {
  beforeEach(() => {
    vi.resetAllMocks();
    useTwoFactorStore.setState({ window: null, setup: null, busy: false, problem: null });
    api.startTwoFactor.mockResolvedValueOnce(form('ONE')).mockResolvedValueOnce(form('TWO'));
  });

  it('stays when the window closes, for the same user only', async () => {
    store().open('setup');
    await store().begin('a');
    store().close();
    await store().begin('a');
    expect(store().setup?.secret).toBe('ONE');
    await store().begin('b');
    expect(store().setup?.secret).toBe('TWO');
  });

  it('keeps its code after a wrong one, is on after the right one', async () => {
    store().open('setup');
    await store().begin('a');
    api.confirmTwoFactor.mockResolvedValueOnce(form('ONE', true)).mockResolvedValueOnce({ kind: 'done' });
    await store().confirm('000000');
    expect([store().problem, store().setup?.secret]).toEqual(['wrong', 'ONE']);
    await store().confirm('123456');
    expect([store().window, store().setup, store().problem]).toEqual(['done', null, null]);
    expect(api.setTwoFactorState).toHaveBeenCalledWith('on');
  });

  it('sends the current code for one that was right a moment ago', async () => {
    api.startTwoFactor.mockReset().mockResolvedValue(form('JBSWY3DPEHPK3PXP'));
    vi.useFakeTimers({ now: NOW });
    store().open('ask');
    await store().begin('a');
    api.confirmTwoFactor.mockResolvedValueOnce(form('JBSWY3DPEHPK3PXP', true)).mockResolvedValueOnce({ kind: 'done' });
    await store().confirm(codeAt(1));
    vi.useRealTimers();
    expect(api.confirmTwoFactor.mock.calls.map((c) => c[1])).toEqual([codeAt(1), codeAt(0)]);
    expect(store().window).toBe('done');
  });

  it('asks again with the next sign-in, for this user only', () => {
    useTwoFactorStore.setState({ askedOn: { a: '2026-12-31', b: '2026-12-31' } });
    store().askAgain('a');
    expect(store().askedOn).toEqual({ b: '2026-12-31' });
  });

  it.each([
    ['Home Assistant was restarted: a new code to save', () => api.refreshTwoFactor.mockResolvedValueOnce('off'), 'setup', 'expired', 'TWO'],
    ['only the answer was lost: it is on', () => api.refreshTwoFactor.mockResolvedValueOnce('on'), 'done', null, undefined],
    ['no connection: the code stays', () => api.refreshTwoFactor.mockRejectedValueOnce(new Error()), 'setup', 'unreachable', 'ONE'],
  ])('no answer to the code; %s', async (_, then, window, problem, secret) => {
    store().open('setup');
    await store().begin('a');
    api.confirmTwoFactor.mockRejectedValueOnce(new Error('no answer'));
    then();
    await store().confirm('123456');
    expect([store().window, store().problem, store().setup?.secret, store().busy]).toEqual([window, problem, secret, false]);
  });
});
