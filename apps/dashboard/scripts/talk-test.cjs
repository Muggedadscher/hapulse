// [fork] talk-test.cjs — "Sprechen" (Gegensprechen) in the ring window and on the page "Haustür", clicked in a real
// Chromium with its pretend microphone, against a Sentinel with a pretend doorbell (sentinel-nvr scripts/talk-lab-device.cjs,
// a camera called "Sprech-Test" whose speaker is a WAV file). Any other camera is refused: nothing may sound at a real door.
//
//   node apps/dashboard/scripts/talk-test.cjs <hapulse-url> sentinel=<…/public/> token=<file with the token> cam=<id> wav=<folder>
//        [shots=<folder>] [only=phone|tablet|desktop]
//
// The demo house gives the bell and the lock; the page must be https or localhost (the microphone).
const fs = require('fs');
const { chromium } = require('playwright');

const BASE = process.argv[2];
const arg = (k) => process.argv.find((x) => x.startsWith(`${k}=`))?.slice(k.length + 1);
const CAM = arg('cam');
const SENTINEL = arg('sentinel');
const TOKEN = fs.readFileSync(arg('token'), 'utf8').trim();
const WAV = arg('wav');
const SHOTS = arg('shots');
const DEVICES = {
  phone: { viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true },
  tablet: { viewport: { width: 834, height: 1194 }, deviceScaleFactor: 2, hasTouch: true },
  desktop: { viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2 },
};
const DOORBELL = { entityId: 'binary_sensor.test_bell', enabled: true, lockEntity: 'lock.garden_gate', wallSound: true, wallVolume: 100, otherSound: true, chimeTone: null, speakers: [], speakerVolume: 30 };
const CLOSE_MS = 5000; // the window's 120 s, shortened
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const lastLine = () => fs.readFileSync(`${WAV}/log.txt`, 'utf8').trim().split('\n').pop();
const speaker = async (re, ms) => {
  const t0 = Date.now();
  while (Date.now() - t0 < ms) {
    if (re.test(lastLine())) return Date.now() - t0;
    await sleep(50);
  }
  return -1;
};

let red = 0;
const step = (name, ok, info = '') => {
  if (!ok) red++;
  console.log(`${ok ? 'ok ' : 'RED'} ${name} ${info === '' ? '' : JSON.stringify(info)}`);
};

async function device(browser, dev) {
  const ctx = await browser.newContext({ ...DEVICES[dev], locale: 'de-DE', timezoneId: 'Europe/Berlin', ignoreHTTPSErrors: true, permissions: ['microphone'], serviceWorkers: 'block' });
  const customization = { doorbells: [DOORBELL], uiStyle: 'glas', glassStrength: 'tinted', scryptedUrl: SENTINEL, scryptedToken: TOKEN };
  const state = { state: { mode: 'light', lastSeenVersion: '99.0.0', lastSeenFork: 9999, customization }, version: 0 };
  await ctx.addInitScript(([s, close]) => {
    const later = window.setTimeout.bind(window);
    window.setTimeout = (f, ms, ...a) => later(f, ms > 100_000 && ms <= 120_000 ? ms - 120_000 + close : ms, ...a);
    window.__mics = [];
    const get = navigator.mediaDevices?.getUserMedia.bind(navigator.mediaDevices);
    if (get) navigator.mediaDevices.getUserMedia = (c) => (window.__deny ? Promise.reject(new DOMException('no', 'NotAllowedError')) : get(c).then((m) => { window.__mics.push(m.getTracks()[0]); return m; }));
    if (sessionStorage.getItem('s')) return;
    localStorage.setItem('hapulse:connection', JSON.stringify({ demo: true, mode: 'demo' }));
    localStorage.setItem('hapulse:settings', s);
    sessionStorage.setItem('s', '1');
  }, [JSON.stringify(state), CLOSE_MS]);
  const page = await ctx.newPage();
  const errs = [];
  page.on('pageerror', (e) => errs.push(e.message));
  const shot = (n) => (SHOTS ? page.screenshot({ path: `${SHOTS}/${dev}-${n}.png` }) : undefined);
  const mics = () => page.evaluate(() => window.__mics.map((m) => m.readyState));
  const patch = (id, v) => page.evaluate(([i, x]) => window.__hapulseDemo.patch(i, x), [id, v]);
  const ring = async () => {
    await patch('binary_sensor.test_bell', { state: 'off' });
    await sleep(100);
    await patch('binary_sensor.test_bell', { state: 'on', last_changed: new Date().toISOString() });
  };
  const setup = async (path) => {
    await page.goto(BASE + path);
    await page.waitForFunction(() => !!window.__hapulseDemo);
    await patch('binary_sensor.test_bell', { state: 'off', attributes: { friendly_name: 'Klingel' } });
    await patch('select.test_reply', { state: 'off', attributes: { friendly_name: 'Antwort', options: ['off', 'Komme gleich'] } });
    // the bell's device carries the camera's name: that is how HAPulse finds its camera
    await page.evaluate(() => window.__hapulseDemo.placeOnDevice({ id: 'test-bell', name: 'Sprech-Test' }, { 'binary_sensor.test_bell': 'visitor', 'select.test_reply': 'play_quick_reply_message' }));
    await sleep(1500);
  };
  const on = (loc) => loc.and(page.locator('[aria-pressed="true"]')).waitFor({ timeout: 15000 }).then(() => true, () => false);

  // --- the ring window ---
  await setup('/');
  await ring();
  const dlg = page.locator('.doorbell-call__body');
  await dlg.waitFor();
  const btn = page.locator('[data-doorbell-action="talk"]');
  const order = await page.locator('[data-doorbell-action]').evaluateAll((l) => l.map((b) => b.dataset.doorbellAction));
  step(`${dev}: four buttons at once, in order`, order.join() === 'reply,talk,lock,close', order);
  await sleep(700);
  const box = await page.locator('.doorbell-call__btns').evaluate((r) => ({ over: r.scrollWidth - r.clientWidth, y: [...r.children].map((b) => Math.round(b.firstElementChild.getBoundingClientRect().top)) }));
  step(`${dev}: one row, nothing sticks out`, box.over <= 0 && new Set(box.y).size === 1, box);
  await shot('ring-off');
  let t0 = Date.now();
  await btn.click();
  const started = await on(btn);
  step(`${dev}: one tap: live, sound, microphone`, started && (await page.locator('.doorbell-live__sound[aria-pressed="true"]').count()) === 1, { ms: Date.now() - t0, mics: await mics() });
  const pill = () => page.locator('.doorbell-live__pill').textContent();
  step(`${dev}: the picture says so`, (await pill().catch(() => '')) === 'Live · Mikrofon an');
  await sleep(1200);
  await shot('ring-on');
  await sleep(6000);
  step(`${dev}: stays open while talking (closes after 5 s else)`, await dlg.isVisible());
  await ring();
  await btn.click();
  step(`${dev}: second tap: speaker closed, microphone released, live goes on`, (await speaker(/ stop$/, 8000)) >= 0 && (await mics()).every((x) => x === 'ended') && (await pill()) === 'Live');
  t0 = Date.now();
  await dlg.waitFor({ state: 'detached', timeout: 9000 }).catch(() => undefined);
  const closed = Date.now() - t0;
  step(`${dev}: then closes by itself, counted from the end of the talk`, (await dlg.count()) === 0 && closed > 3500, { ms: closed });

  // closing while talking
  await ring();
  await btn.click();
  await on(btn);
  await page.locator('[data-doorbell-action="close"]').click();
  step(`${dev}: closing ends the talk`, (await speaker(/ stop$/, 8000)) >= 0 && (await mics()).every((x) => x === 'ended'));
  await dlg.waitFor({ state: 'detached' });

  // refused
  await page.evaluate(() => { window.__deny = true; });
  await ring();
  await btn.click();
  const note = page.locator('.doorbell-call__note', { hasText: 'Mikrofon ist aus' });
  step(`${dev}: a refused microphone is said in words`, await note.waitFor({ timeout: 8000 }).then(() => true, () => false));
  await sleep(500);
  await shot('ring-refused');
  await page.locator('[data-doorbell-action="close"]').click();

  // --- the page "Haustür" ---
  await setup('/security/door');
  await page.locator('.doorbell-live__tap').click();
  const mic = page.locator('.g-door-hero__pic .nvr-mic');
  await mic.waitFor({ timeout: 8000 }).catch(() => undefined);
  await mic.click();
  step(`${dev}: Haustür: on`, await on(mic), { pill: await pill().catch(() => '') });
  const level = await page.locator('.g-door-hero__pic').evaluate((p) => {
    const r = (s) => p.querySelector(s).getBoundingClientRect();
    const [a, b, q] = [r('.nvr-mic'), r('.doorbell-live__sound'), p.getBoundingClientRect()];
    return { y: a.top - b.top, left: a.left - q.left, right: q.right - b.right, w: a.width };
  });
  step(`${dev}: Haustür: microphone left, sound right, level`, level.y === 0 && Math.abs(level.left - level.right) < 1 && level.w === 44, level);
  await sleep(1000);
  await shot('door-on');
  await page.evaluate(() => { history.pushState({}, '', '/'); dispatchEvent(new PopStateEvent('popstate')); });
  step(`${dev}: leaving the page ends it`, (await speaker(/ stop$/, 8000)) >= 0 && (await mics()).every((x) => x === 'ended'));

  // --- the camera page ---
  await page.goto(`${BASE}/nvr/${CAM}`);
  const cam = page.locator('.nvr-cam .nvr-mic');
  await cam.waitFor({ timeout: 10000 }).catch(() => undefined);
  await sleep(1500);
  await cam.click();
  step(`${dev}: camera page: on`, await on(cam));
  await sleep(1000);
  await shot('camera-on');
  await cam.click();
  step(`${dev}: camera page: off`, (await speaker(/ stop$/, 8000)) >= 0);
  step(`${dev}: no script errors`, errs.length === 0, errs);
  await ctx.close();
}

(async () => {
  process.env.NODE_TLS_REJECT_UNAUTHORIZED = '0'; // the lab's own certificate
  const cams = await (await fetch(new URL('api/cameras', SENTINEL), { headers: { 'x-sentinel-token': TOKEN } })).json();
  const cam = cams.find((c) => c.id === CAM);
  if (cam?.name !== 'Sprech-Test' || !WAV) throw new Error(`only for the camera Sprech-Test with wav= (is ${cam?.name})`);
  const browser = await chromium.launch({ channel: 'chromium', args: ['--use-fake-device-for-media-stream', '--no-proxy-server'] });
  try {
    const only = arg('only');
    for (const dev of Object.keys(DEVICES)) if (!only || only === dev) await device(browser, dev);
  } finally {
    await browser.close();
  }
  console.log(red ? `${red} RED` : 'all ok');
  process.exit(red ? 1 : 0);
})().catch((e) => { console.error(e.message); process.exit(1); });
