// [fork] glas-checks-nvr.cjs — the NVR views of Glas stage 6 for glas-shots.cjs (docs/glas/PLAN-ETAPPE-6.md §3): a
// stand-in for Sentinel on a documentation address (RFC 5737, never reached), the scenes nvr-… (`shoot --scenes …`)
// and `checks --part nvr`. glas-shots.cjs loads this file with its helpers; it is not run on its own.
//
// The stand-in answers like the plugin (sentinel-nvr docs/API.md; CORS on every answer, OPTIONS): four cameras (a day
// picture, an infrared picture, offline, recording hangs), stats with the clip export, the latest events, the hourly
// chart, a day of clips with events and motion, snapshots, event pictures and segment thumbnails (ffmpeg makes the
// pictures once per run). Playback without a media server: the signalling WebSocket closes at once, so live falls back
// to the picture stream (one JPEG, the player's MJPEG path) and recordings to the native <video> (api/segment = a short
// VP9 file of the same still, so every frame looks alike). Without ffmpeg (with libvpx-vp9) the scenes and the part
// fail; `--no-media` skips them instead and says so.

/* global __g, __n -- helpers in the page (glas-shots.cjs pageHelpers, nvrHelpers below) */

const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const { blocks } = require('./glas-checks-blocks.cjs');

module.exports = function nvr(h) {
  const { DE, DEVICES, ABORTED, run, settleAnimations, seedScript, FIXED, pageHelpers, textsOf } = h;
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

  const ORIGIN = 'https://192.0.2.10';
  const BASE = `${ORIGIN}/endpoint/@local/sentinel-nvr/public/`;
  const NVR = { scryptedUrl: BASE, scryptedToken: 'demo' };
  const CODECS = 'avc1.640033,mp4a.40.2';
  const MIN = 60_000;
  const HOUR = 60 * MIN;

  // ---- media: made once per run with ffmpeg ----

  const W = 1280;
  const H = 960;
  // a street with a house in daylight, the same scene in infrared, and two flat pictures for the contrast checks
  // (GLAS-DESIGN §2 rule 5: light grey #C8C8C8 is the realistic worst case, white the extreme one)
  const STILLS = {
    day: ['-f', 'lavfi', '-i', `gradients=s=${W}x${H}:c0=0x9fc3e6:c1=0xe3ebf1:x0=0:y0=0:x1=0:y1=430:speed=0.00001:seed=1`,
      '-f', 'lavfi', '-i', `gradients=s=${W}x530:c0=0xd8d2c4:c1=0xb7b0a0:x0=0:y0=0:x1=0:y1=530:speed=0.00001:seed=1`,
      '-filter_complex', ['[0][1]overlay=0:430:shortest=1', 'drawbox=x=0:y=372:w=1280:h=70:color=0x5d7a52:t=fill',
        'drawbox=x=0:y=360:w=1280:h=14:color=0x6f8d63:t=fill', 'drawbox=x=820:y=150:w=360:h=260:color=0xd9c7ab:t=fill',
        'drawbox=x=800:y=118:w=400:h=40:color=0x8a5a48:t=fill', 'drawbox=x=860:y=220:w=80:h=70:color=0x46525e:t=fill',
        'drawbox=x=1060:y=220:w=80:h=70:color=0x46525e:t=fill', 'drawbox=x=960:y=300:w=70:h=110:color=0x6b4a3a:t=fill',
        'drawbox=x=120:y=560:w=420:h=36:color=0xf2f2ee:t=fill', 'drawbox=x=0:y=700:w=1280:h=260:color=0xa59f90@0.5:t=fill'].join(',')],
    night: ['-f', 'lavfi', '-i', `gradients=s=${W}x${H}:c0=0x1a1c1e:c1=0x3a3d40:x0=0:y0=0:x1=0:y1=960:speed=0.00001:seed=1`,
      '-vf', ['drawbox=x=0:y=600:w=1280:h=360:color=0x4a4c4e:t=fill', 'drawbox=x=0:y=380:w=1280:h=60:color=0x26292b:t=fill',
        'drawbox=x=820:y=160:w=360:h=250:color=0x55585a:t=fill', 'drawbox=x=860:y=230:w=80:h=60:color=0x0e0f10:t=fill',
        'drawbox=x=1060:y=230:w=80:h=60:color=0x0e0f10:t=fill', 'drawbox=x=300:y=640:w=260:h=110:color=0x6a6d70:t=fill',
        'format=gray'].join(',')],
    grey: ['-f', 'lavfi', '-i', `color=c=0xc8c8c8:s=${W}x${H}`],
    white: ['-f', 'lavfi', '-i', `color=c=0xffffff:s=${W}x${H}`],
  };
  let MEDIA;
  /** The pictures as buffers ({} without ffmpeg). */
  function media() {
    if (MEDIA) return MEDIA;
    MEDIA = {};
    // checks that run at the same time share the pictures their run has made (`shareMedia`)
    const shared = process.env.GLAS_NVR_MEDIA;
    if (shared) {
      for (const name of Object.keys(STILLS)) {
        MEDIA[name] = Object.fromEntries(['jpg', 'thumb', 'webm'].map((k) => [k, fs.readFileSync(path.join(shared, `${name}.${k}`))]));
      }
      return MEDIA;
    }
    let dir = '';
    try {
      dir = fs.mkdtempSync(path.join(os.tmpdir(), 'glas-nvr-'));
      const ff = (args) => execFileSync('ffmpeg', ['-hide_banner', '-loglevel', 'error', '-y', ...args], { stdio: 'pipe' });
      for (const [name, input] of Object.entries(STILLS)) {
        const still = path.join(dir, name + '.jpg');
        ff([...input, '-frames:v', '1', '-q:v', '3', still]);
        // the event crop / segment thumbnail: the house (day, night) or the same flat colour
        ff(['-i', still, '-vf', 'crop=480:360:760:90,scale=320:240', '-q:v', '4', path.join(dir, name + '-thumb.jpg')]);
        // a recording: a segment's minute of the still (every frame alike, so a screenshot does not depend on the moment)
        ff(['-loop', '1', '-i', still, '-t', '60', '-r', '5', '-vf', 'scale=640:480', '-c:v', 'libvpx-vp9', '-b:v', '0',
          '-crf', '50', '-g', '50', '-deadline', 'realtime', '-cpu-used', '8', '-an', path.join(dir, name + '.webm')]);
        MEDIA[name] = {
          jpg: fs.readFileSync(still),
          thumb: fs.readFileSync(path.join(dir, name + '-thumb.jpg')),
          webm: fs.readFileSync(path.join(dir, name + '.webm')),
        };
      }
    } catch (e) {
      MEDIA = { error: String(e && e.message).split('\n')[0] };
    } finally {
      if (dir) fs.rmSync(dir, { recursive: true, force: true });
    }
    return MEDIA;
  }
  const haveMedia = () => !media().error;
  /** Makes the pictures and leaves them in `dir`; returns the environment for the processes that use them. */
  function shareMedia(dir) {
    if (!haveMedia()) return {};
    for (const [name, files] of Object.entries(media())) {
      for (const [k, data] of Object.entries(files)) fs.writeFileSync(path.join(dir, `${name}.${k}`), data);
    }
    return { GLAS_NVR_MEDIA: dir };
  }

  // ---- data, relative to `now` ----

  /** Local midnight in Europe/Berlin (the browsers of the checks run there). */
  function berlinMidnight(ms) {
    const f = new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/Berlin', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23' });
    const [hh, mm, ss] = f.format(ms).split(':').map(Number);
    return ms - ((hh * 60 + mm) * 60 + ss) * 1000 - (ms % 1000);
  }

  // [camera, minutes ago, classes, score, still running]
  const EVENTS = [
    ['1', 4, ['person'], 0.86, true],
    ['1', 26, ['car'], 0.91],
    ['4', 41, ['person'], 0.78],
    ['1', 58, ['car', 'person'], 0.88],
    ['2', 97, ['animal'], 0.74],
    ['1', 133, ['car'], 0.93],
    ['4', 171, ['person'], 0.81],
    ['1', 214, ['car'], 0.89],
    ['1', 290, ['person'], 0.83],
    ['2', 395, ['person'], 0.77],
    ['1', 520, ['car'], 0.9],
    ['1', 14 * 60 + 20, ['person'], 0.8], // yesterday evening ("gestern" in the strip)
  ];
  const CAMS = [
    { id: '1', name: 'Einfahrt', picture: 'day' },
    { id: '2', name: 'Garage', picture: 'night' },
    { id: '3', name: 'Carport', picture: 'day', online: false },
    { id: '4', name: 'Hof', picture: 'day', stalled: true },
  ];

  function sentinelData(now, opts = {}) {
    const midnight = berlinMidnight(now);
    const cams = (opts.cameras || CAMS).map((c) => ({ ...c, picture: opts.picture || c.picture }));
    const events = EVENTS.filter(([cam]) => cams.some((c) => c.id === cam)).map(([camera, ago, classes, score, open]) => {
      const ts = now - ago * MIN;
      return { camera, ts, startTs: ts - 6000, endTs: open ? now - 2000 : ts + 18000, open: !!open, classes, score };
    });
    const today = (cam) => events.filter((e) => e.camera === cam && e.ts >= midnight);
    const cameras = cams.map((c) => {
      const mine = events.filter((e) => e.camera === c.id);
      const recording = c.recording !== false;
      const online = c.online !== false && !c.stalled;
      return {
        id: c.id, name: c.name, recording, online,
        ...(c.stalled ? { stalled: true, stalledSince: now - 6 * MIN } : {}),
        lastSegmentAt: online ? now - 20_000 : now - 75 * MIN,
        eventsToday: today(c.id).length,
        ...(mine.length ? { lastEventTs: mine[0].ts } : {}),
        latestThumbId: `th-${c.id}-latest`, latestTs: now - 60_000, codecs: CODECS,
        detection: online ? { state: 'ok', mode: 'engine', fps: 5, lastFrameAgoMs: 180 } : { state: 'stalled', mode: 'engine' },
      };
    });
    const recent = events.map((e) => ({ ...e, cameraName: cams.find((c) => c.id === e.camera).name }));
    const buckets = Array(24).fill(0);
    for (const e of events) if (e.ts >= midnight) buckets[Math.floor((e.ts - midnight) / HOUR)]++;
    const stats = {
      cameras: cams.length, recording: cameras.filter((c) => c.recording && c.online).length,
      eventsToday: events.filter((e) => e.ts >= midnight).length, segments: 48_210, bytes: 912e9, earliest: midnight - 13 * 24 * HOUR,
      retentionDays: 14, diskFree: 2.41e12, diskTotal: 3.84e12, minFreeBytes: 100e9, storageOk: true,
      features: ['export'], ...opts.stats,
    };
    /** One camera's day: a minute per segment since yesterday 22:00 (the gap 07:40–07:55 is a recording gap). */
    const clips = (cam, start, end) => {
      const c = cams.find((x) => x.id === cam);
      if (!c) return { clips: [], events: [], motion: [], codecs: CODECS, features: stats.features };
      const first = midnight - 2 * HOUR;
      const last = c.online === false || c.stalled ? now - 75 * MIN : now - 30_000;
      const gap = [midnight + 7 * HOUR + 40 * MIN, midnight + 7 * HOUR + 55 * MIN];
      const out = [];
      for (let t = first; t + MIN <= last; t += MIN) {
        if (t >= gap[0] && t < gap[1]) continue;
        if (t + MIN <= start || t >= end) continue;
        out.push({ id: `seg-${cam}-${t}`, videoId: `seg-${cam}-${t}`, thumbnailId: `th-${cam}-${t}`, startTime: t, duration: MIN });
      }
      const evs = events.filter((e) => e.camera === cam && e.ts >= start && e.ts < end).map((e) => ({
        id: `evt-${e.ts}`, timestamp: e.ts, startTs: e.startTs, endTs: e.endTs, open: e.open, classes: e.classes, score: e.score,
        source: 'object', boxes: e.classes.map((k, i) => ({ class: k, score: e.score, box: [300 + i * 200, 420, 160, 220] })),
      }));
      const motion = evs.map((e) => [e.startTs - 2000, e.endTs + 2000]);
      return { clips: out, events: evs, motion, codecs: CODECS, features: stats.features };
    };
    return { cams, cameras, recent, stats, buckets, clips };
  }

  // ---- the stand-in ----

  const CORS = {
    'access-control-allow-origin': '*',
    'access-control-expose-headers': 'Content-Length, Content-Range, Content-Disposition',
    'referrer-policy': 'no-referrer',
  };

  /** Pictures and recordings: they keep answering while `fail` is set (mockSentinel). */
  const MEDIA_ROUTES = new Set(['api/snapshot', 'api/live', 'api/evthumb', 'api/evframe', 'api/thumb', 'api/segment']);

  /**
   * Answer Sentinel's routes in this context (registered after newContext's "only local" route, so it wins). `now`:
   * the data's clock (the paused clock of `shoot`, or real time for the checks). `fail`: every JSON answer with this
   * status (or 'unreachable': aborted); pictures and recordings keep answering, so a failure switched on while a page
   * still loads its pictures cannot break them (the scene nvr-trouble). `picture`: the same picture for every camera
   * ('grey', 'white', 'night', 'day'). `segment: 'hang'`: recordings never arrive (the still stays, "Lädt …").
   * `exchange`: the token exchange answers with this status (default: a token). `delay`: ms before the stats answer
   * (the loading state). Returns a log of the requests; its `set(key, value)` changes an option for every later answer
   * (`fail(v)` = `set('fail', v)`: a refresh that fails after the first load).
   */
  async function mockSentinel(ctx, opts = {}) {
    const now = opts.now != null ? opts.now : Date.now();
    const m = media();
    const d = sentinelData(now, opts);
    const log = [];
    log.set = (key, v) => { opts[key] = v; };
    log.fail = (v) => log.set('fail', v);
    // the recordings here are VP9 files: a browser that knows H.264 would take the player's MSE path and wait for ever
    await ctx.addInitScript(() => {
      for (const M of [window.MediaSource, window.ManagedMediaSource]) {
        if (!M) continue;
        const known = M.isTypeSupported.bind(M);
        M.isTypeSupported = (type) => !/avc1/.test(type) && known(type);
      }
    });
    await ctx.routeWebSocket(/^wss?:\/\/192\.0\.2\.10\//, (ws) => {
      log.push('ws ' + ws.url().replace(/^.*\/public\//, ''));
      ws.close();
    });
    await ctx.route(/^https?:\/\/192\.0\.2\.10\//, async (route) => {
      const req = route.request();
      const u = new URL(req.url());
      const name = u.pathname.replace(/^.*\/public\//, '');
      const q = u.searchParams;
      log.push(`${req.method()} ${name}${q.get('camera') ? ' ' + q.get('camera') : ''}`);
      if (req.method() === 'OPTIONS') {
        return route.fulfill({ status: 204, headers: { ...CORS, 'access-control-allow-headers': 'Content-Type, x-sentinel-token, Range',
          'access-control-allow-methods': 'GET, POST, OPTIONS' } });
      }
      const json = (body, status = 200) => route.fulfill({ status, headers: { ...CORS, 'content-type': 'application/json',
        'cache-control': 'no-store' }, body: JSON.stringify(body) });
      if (opts.fail && !MEDIA_ROUTES.has(name)) {
        return opts.fail === 'unreachable' ? route.abort('connectionrefused') : json({ error: 'refused' }, opts.fail);
      }
      const cam = d.cams.find((c) => c.id === q.get('camera'));
      const pic = (c) => m[(c && c.picture) || 'day'];
      const image = (buf, cache = 'no-store') => (buf
        ? route.fulfill({ status: 200, headers: { ...CORS, 'content-type': 'image/jpeg', 'cache-control': cache }, body: buf })
        : json({ error: 'no media' }, 404));
      switch (name) {
        case 'api/cameras': return json(d.cameras);
        case 'api/stats':
          if (opts.delay) await sleep(opts.delay);
          return json(d.stats);
        case 'api/token-exchange':
          return opts.exchange && opts.exchange !== 'ok' ? json({ error: 'refused' }, opts.exchange) : json({ token: 'demo' });
        case 'api/recent-events': return json(d.recent.slice(0, Number(q.get('limit')) || 40));
        case 'api/events-histogram': return json({ buckets: d.buckets });
        case 'api/clips': return json(d.clips(q.get('camera'), Number(q.get('start')) || 0, Number(q.get('end')) || Infinity));
        case 'api/snapshot':
          // an offline camera has no fresh picture: the tile falls back to the newest segment thumbnail
          return cam && cam.online !== false ? image(pic(cam) && pic(cam).jpg) : json({ error: 'offline' }, 503);
        case 'api/live': return cam ? image(pic(cam) && pic(cam).jpg) : json({ error: 'no camera' }, 404);
        case 'api/evthumb': return image(pic(cam) && pic(cam).thumb, 'public, max-age=31536000, immutable');
        case 'api/evframe': return image(pic(cam) && pic(cam).jpg, 'public, max-age=31536000, immutable');
        case 'api/thumb': {
          const c = d.cams.find((x) => (q.get('id') || '').startsWith(`th-${x.id}-`));
          return image(pic(c) && pic(c).thumb, 'public, max-age=31536000, immutable');
        }
        case 'api/segment': {
          if (opts.segment === 'hang') return undefined; // never answered: the request stays open until the page goes
          const c = d.cams.find((x) => (q.get('id') || '').startsWith(`seg-${x.id}-`));
          const buf = pic(c) && pic(c).webm;
          if (!buf) return json({ error: 'no media' }, 404);
          // byte ranges like the plugin (206): the browser seeks inside a segment only with them
          const head = { ...CORS, 'content-type': 'video/webm', 'accept-ranges': 'bytes' };
          const rg = /^bytes=(\d*)-(\d*)$/.exec((await req.allHeaders()).range || '');
          if (!rg || (!rg[1] && !rg[2])) return route.fulfill({ status: 200, headers: head, body: buf });
          const from = rg[1] ? Number(rg[1]) : Math.max(0, buf.length - Number(rg[2]));
          const to = rg[1] && rg[2] ? Math.min(Number(rg[2]), buf.length - 1) : buf.length - 1;
          if (from >= buf.length || from > to) {
            return route.fulfill({ status: 416, headers: { ...head, 'content-range': `bytes */${buf.length}` }, body: '' });
          }
          return route.fulfill({ status: 206, headers: { ...head, 'content-range': `bytes ${from}-${to}/${buf.length}` },
            body: buf.subarray(from, to + 1) });
        }
        case 'api/clientlog': return route.fulfill({ status: 204, headers: CORS });
        case 'api/export': {
          const from = Number(q.get('from'));
          const to = Number(q.get('to'));
          return json({ id: 'x1', camera: q.get('camera'), from, to, clipped: false, durationMs: to - from,
            segments: Math.ceil((to - from) / MIN), gaps: [], estBytes: Math.round((to - from) / 1000 * 300_000),
            filename: `Einfahrt-${from}.mp4` }, 202);
        }
        case 'api/export-status':
          return json({ id: q.get('id'), state: 'done', progress: 1, bytes: 9_000_000, filename: 'Einfahrt.mp4', expiresAt: now + 15 * MIN });
        case 'api/export-cancel': return route.fulfill({ status: 204, headers: CORS });
        default:
          // relay-* (no session: the relay never started), livemse (no live stream), anything new
          return json({ error: 'not found' }, 404);
      }
    });
    return log;
  }

  // ---- scenes (taken on the paused clock of `shoot`) ----

  /** The live picture is there: the MJPEG image loaded and the still faded away (or why not). */
  async function liveShown(page) {
    const ok = await page.waitForFunction(() => {
      const img = document.querySelector('.nvr-stage__img');
      return img && !img.classList.contains('hidden') && img.complete && img.naturalWidth > 0;
    }, null, { timeout: 8000 }).then(() => true, () => false);
    await run(page, 200);
    await settleAnimations(page);
    return ok ? '' : 'live picture missing';
  }
  /** A recording shows: the native <video> has a frame and the still is gone (or why not). */
  async function recordingShown(page) {
    const ok = await page.waitForFunction(() => {
      const v = document.querySelector('.nvr-stage video');
      return v && v.readyState >= 2 && v.videoWidth > 0;
    }, null, { timeout: 8000 }).then(() => true, () => false);
    await run(page, 300);
    await settleAnimations(page);
    return ok ? '' : 'recording missing';
  }
  /** Click a tab of the camera page (0 = timeline, 1 = events); an upright tablet shows both without tabs. */
  const tab = (page, i) => page.evaluate((n) => {
    if (document.querySelector('.nvr-cam__right--both')) return true;
    const b = document.querySelectorAll('.nvr-tabs button')[n];
    if (b) b.click();
    return !!b;
  }, i);

  // the car 26 minutes before the fixed clock (EVENTS), from its start
  const REC_AT = FIXED - 26 * MIN - 6000;
  const prepare = (opts = {}) => (ctx) => mockSentinel(ctx, { now: FIXED, ...opts });
  const withNvr = (extra = {}) => ({ ...NVR, ...extra });
  const NO_NVR = { scryptedUrl: '', scryptedToken: '' };
  let trouble = null; // the stand-in of the running nvr-trouble scene (scenes run one after another)
  /** Taps the selectors one after another (each the first visible), settling after each; a missing one is the note. */
  const taps = (...sels) => async (page) => {
    for (const sel of sels) {
      const el = page.locator(sel).filter({ visible: true }).first();
      if (!(await el.count())) return 'not visible: ' + sel;
      await el.click();
      await run(page, 300);
      await settleAnimations(page);
    }
    await run(page, 300);
    return '';
  };
  /** A window of the overview's head, from its "⋯" menu (plan E7 N2). */
  const headWindow = (glasKey) => taps('.g-hmenu__btn', `.g-hmenu__item:has-text("${DE[glasKey]}")`);
  const scenes = {
    // the overview: hero, events strip, camera tiles (offline, recording hangs), hourly chart, storage
    'nvr-overview': { path: '/nvr', customization: withNvr(), prepare: prepare(), media: true },
    // the camera page live (day picture, infrared picture)
    'nvr-cam': { path: '/nvr/1', customization: withNvr(), prepare: prepare(), viewport: true, media: true, act: liveShown },
    'nvr-cam-night': { path: '/nvr/2', customization: withNvr(), prepare: prepare(), viewport: true, media: true, act: liveShown },
    // the events tab
    'nvr-cam-events': { path: '/nvr/1', customization: withNvr(), prepare: prepare(), viewport: true, media: true, act: async (page) => {
      const note = await liveShown(page);
      if (note) return note;
      if (!(await tab(page, 1))) return 'no events tab';
      await run(page, 300);
      await settleAnimations(page);
      return '';
    } },
    // a recording from an event of the strip (deep link, native fallback): not deterministic to the second (the
    // badge shows the playing time), so not in the default list
    'nvr-cam-rec': { path: `/nvr/1?at=${REC_AT}&ev=${REC_AT + 6000}`, customization: withNvr(), prepare: prepare(), viewport: true,
      media: true, act: recordingShown },
    // clip mode on that recording, its end pulled with the timeline (not in the default list either)
    'nvr-cam-clip': { path: `/nvr/1?at=${REC_AT}&ev=${REC_AT + 6000}`, customization: withNvr(), prepare: prepare(), viewport: true,
      media: true, act: async (page) => {
        const note = await recordingShown(page);
        if (note) return note;
        // the clock budget of a document is nearly spent: short steps
        const el = page.locator(L('nvr.clip.download')).filter({ visible: true }).first();
        if (!(await el.count())) return 'no clip button';
        await el.click();
        await run(page, 150);
        // its end pulled up
        await page.locator('.nvr-vtl').hover();
        await page.mouse.wheel(0, -100);
        await run(page, 150);
        await settleAnimations(page);
        return '';
      } },
    // the overview with the NVR card (cameras and latest events)
    'nvr-home': { path: '/', customization: withNvr(), prepare: prepare(), media: true },
    // the security page and a room with Sentinel's cameras
    'nvr-security': { path: '/security', customization: withNvr(), prepare: prepare(), media: true },
    'nvr-room': { path: '/room/living_room', customization: withNvr({ nvrCameraRooms: { 1: 'living_room', 4: 'living_room' } }),
      prepare: prepare(), media: true },
    // Sentinel answers 401: the error state with "Erneut versuchen"
    'nvr-error': { path: '/nvr', customization: withNvr(), prepare: prepare({ fail: 401 }) },
    // the storage is gone (hero) and a refresh failed after the first load (banner over stale data)
    'nvr-trouble': { path: '/nvr', customization: withNvr(), media: true,
      prepare: async (ctx) => { trouble = await mockSentinel(ctx, { now: FIXED, stats: { storageOk: false, storageProblem: 'missing' } }); },
      act: async (page) => {
        trouble.fail(503);
        // the poller refreshes when the page becomes visible again (the paused clock never reaches its 10 s)
        await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
        const ok = await page.waitForSelector('.nvr-banner', { timeout: 5000 }).then(() => true, () => false);
        await run(page, 300);
        await settleAnimations(page);
        return ok ? '' : 'no stale banner';
      } },
    // not set up: the setup card with the token, and with the account chosen
    'nvr-setup': { path: '/nvr', customization: NO_NVR },
    'nvr-setup-login': { path: '/nvr', customization: NO_NVR, act: async (page) => {
      const b = page.locator('.g-seg--nvr-auth [role="radio"], .nvr-setup__mode > button').nth(1);
      if (!(await b.count())) return 'no account choice';
      await b.click();
      await run(page, 300);
      await settleAnimations(page);
      return '';
    } },
    // the windows of the overview's head: the connection, the cameras' rooms
    'nvr-setup-window': { path: '/nvr', customization: withNvr(), prepare: prepare(), media: true,
      act: headWindow('glas.nvr.menu.setup') },
    'nvr-rooms': { path: '/nvr', customization: withNvr(), prepare: prepare(), media: true,
      act: headWindow('glas.nvr.menu.rooms') },
    // the head's "⋯" menu open (plan E7 N2)
    'nvr-menu': { path: '/nvr', customization: withNvr(), prepare: prepare(), viewport: true, media: true,
      act: taps('.g-hmenu__btn') },
    // the camera page's date and time window
    'nvr-cam-date': { path: '/nvr/1', customization: withNvr(), prepare: prepare(), viewport: true, media: true, act: async (page) => {
      const note = await liveShown(page);
      if (note) return note;
      const chip = page.locator('.nvr-datechip').filter({ visible: true }).first();
      if (!(await chip.count())) return 'no date chip';
      await chip.click();
      await run(page, 400);
      await settleAnimations(page);
      return '';
    } },
  };

  // ---- checks (`checks --part nvr`; real time, plan §3) ----

  /** Console lines the stand-in causes on purpose, only from its address: refused answers (the error states and the
   *  setup's error texts, relay and live MSE without a media server, an offline camera's snapshot) and the refused
   *  connection of "nicht erreichbar". */
  const EXPECTED = /^Failed to load resource: (net::ERR_(FAILED|CONNECTION_REFUSED)|the server responded with a status of (40[1349]|429|503) )/;
  const L = (key) => `[aria-label="${DE[key]}"]`;
  const near = (v, want, tol = 1) => typeof v === 'number' && Math.abs(v - want) <= tol;
  const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

  /** Helpers in every document of the NVR checks (`window.__n`). Runs in the page. */
  function nvrHelpers() {
    const lin = (c) => {
      const s = c / 255;
      return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
    };
    const lum = (r, g, b) => 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
    let cx = null;
    /** Any CSS colour as [r, g, b, a] (through a 1-px canvas, so also color(), oklab() and color-mix() results). */
    const rgba = (css) => {
      if (!cx) {
        const cv = document.createElement('canvas');
        cv.width = 1;
        cv.height = 1;
        cx = cv.getContext('2d', { willReadFrequently: true });
      }
      cx.clearRect(0, 0, 1, 1);
      cx.fillStyle = 'rgba(0, 0, 0, 0)';
      cx.fillStyle = css;
      cx.fillRect(0, 0, 1, 1);
      const d = cx.getImageData(0, 0, 1, 1).data;
      return [d[0], d[1], d[2], Math.round((d[3] / 255) * 100) / 100];
    };
    /** Relative luminance of a CSS colour (not opaque: over black, the dark page). */
    const L = (css) => {
      const [r, g, b, a] = rgba(css);
      return Math.round(lum(r * a, g * a, b * a) * 1000) / 1000;
    };
    const pixels = async (b64) => {
      const img = new Image();
      img.src = 'data:image/png;base64,' + b64;
      await img.decode();
      const cv = document.createElement('canvas');
      cv.width = img.naturalWidth;
      cv.height = img.naturalHeight;
      const c = cv.getContext('2d', { willReadFrequently: true });
      c.drawImage(img, 0, 0);
      return c.getImageData(0, 0, cv.width, cv.height).data;
    };
    window.__n = {
      rgba,
      L,
      /** Contrast of glyphs against what lies under them: `a` = a region with the glyphs, `b` = the same region with the
       *  glyphs and their shadow hidden. Glyph pixels are those that differ (letters, edges, shadow); the worst of them
       *  counts — the background without the shadow, as GLAS-DESIGN §2 computes it. */
      async contrast(a64, b64, fgCss) {
        const [A, B] = await Promise.all([pixels(a64), pixels(b64)]);
        const [fr, fg, fb, fa] = rgba(fgCss);
        let n = 0;
        let worst = Infinity;
        let bgMax = 0;
        for (let i = 0; i < A.length && i < B.length; i += 4) {
          const lb = lum(B[i], B[i + 1], B[i + 2]);
          if (Math.abs(lum(A[i], A[i + 1], A[i + 2]) - lb) < 0.03) continue;
          n++;
          const lf = lum(fr * fa + B[i] * (1 - fa), fg * fa + B[i + 1] * (1 - fa), fb * fa + B[i + 2] * (1 - fa));
          worst = Math.min(worst, (Math.max(lf, lb) + 0.05) / (Math.min(lf, lb) + 0.05));
          bgMax = Math.max(bgMax, lb);
        }
        return { n, ratio: n ? Math.round(worst * 100) / 100 : null, bgMax: Math.round(bgMax * 1000) / 1000 };
      },
    };
    const style = document.createElement('style');
    style.textContent = "[data-n-hide='text'], [data-n-hide='text'] * { color: transparent !important; "
      + '-webkit-text-fill-color: transparent !important; text-shadow: none !important; } '
      + "[data-n-hide='glyph'] { visibility: hidden !important; }";
    const add = () => document.head.appendChild(style);
    if (document.head) add();
    else document.addEventListener('DOMContentLoaded', add, { once: true });
  }

  async function nvrChecks(browser, url, out, opts = {}) {
    if (!opts.list && !haveMedia()) {
      // the stand-in has no pictures and no recordings, so no block could run: red, unless skipping was asked for
      out.nvrMedia = (opts.noMedia ? 'skipped (--no-media): ' : 'needs ffmpeg with libvpx-vp9 (--no-media skips): ')
        + media().error;
      return opts.noMedia === true;
    }
    const { block, pageErrors, done } = blocks('nvr', out, opts);
    const ev = (page, fn, a) => page.evaluate(fn, a);
    const until = (page, fn, a, timeout = 8000) => page.waitForFunction(fn, a, { timeout, polling: 50 }).then(() => true, () => false);

    /** A real-time document of the demo with the stand-in. `extra`: mode, strength, reduce, forced, contrast,
     *  customization (default: Sentinel set up), sentinel (options of the stand-in), safeArea (insets, CDP), lang
     *  ('en': the app and the browser in English; default German), storage (further localStorage entries). */
    const open = async (device, style, p, extra = {}) => {
      const ctx = await browser.newContext({
        ...DEVICES[device], locale: extra.lang === 'en' ? 'en-US' : 'de-DE', timezoneId: 'Europe/Berlin', colorScheme: extra.mode || 'light',
        reducedMotion: extra.reduce ? 'reduce' : 'no-preference', forcedColors: extra.forced ? 'active' : 'none',
        contrast: extra.contrast ? 'more' : 'no-preference',
      });
      await ctx.route((u) => !/^https?:\/\/(127\.0\.0\.1|localhost)(:\d+)?\//.test(u.href), (r) => r.abort());
      const log = await mockSentinel(ctx, extra.sentinel || {});
      await ctx.addInitScript(seedScript({ demo: true, mode: extra.mode || 'light', style, strength: extra.strength || 'clear',
        customization: extra.customization || NVR, storage: extra.storage, ...(extra.lang ? { state: { language: extra.lang } } : {}) }));
      await ctx.addInitScript(pageHelpers);
      await ctx.addInitScript(nvrHelpers);
      const page = await ctx.newPage();
      if (extra.safeArea) {
        const cdp = await ctx.newCDPSession(page);
        await cdp.send('Emulation.setSafeAreaInsetsOverride', { insets: { left: 0, right: 0, ...extra.safeArea } });
      }
      const errors = [];
      page.on('pageerror', (e) => errors.push('exc: ' + String(e.message).slice(0, 200)));
      page.on('console', (m) => {
        if (m.type() !== 'error' || ABORTED.test(m.text())) return;
        const from = (m.location() && m.location().url) || '';
        if (from.startsWith(ORIGIN + '/') && EXPECTED.test(m.text())) return;
        errors.push('console: ' + m.text().slice(0, 200));
      });
      await page.goto(url + p, { waitUntil: 'load' });
      await page.waitForFunction(() => document.querySelector('#root > *') && window.__hapulseDemo, null, { timeout: 15000 });
      await sleep(300);
      const close = async () => {
        if (errors.length) pageErrors.push({ device, style, path: p, errors: errors.slice(0, 3) });
        await ctx.close();
      };
      return { ctx, page, log, close };
    };

    /** In-app navigation (the router listens to popstate). */
    const go = (page, to) => ev(page, (p) => {
      history.pushState({}, '', p);
      dispatchEvent(new PopStateEvent('popstate'));
    }, to);
    /** The camera page plays live (the picture stream's image) or a recording (the native <video> has a frame). */
    const camReady = async (page, want) => {
      const ok = await until(page, (w) => {
        const s = window.__snvr && window.__snvr.state();
        if (!s) return false;
        if (w === 'live') {
          const img = document.querySelector('.nvr-stage__img');
          return s.live && !!img && !img.classList.contains('hidden') && img.complete && img.naturalWidth > 0;
        }
        const v = document.querySelector('.nvr-stage video');
        return !s.live && s.playhead != null && !!v && v.readyState >= 2 && v.videoWidth > 0;
      }, want, 15000);
      if (!ok) throw new Error(`camera page not ${want}: ` + JSON.stringify(await ev(page, () => window.__snvr && window.__snvr.state())));
      await sleep(600); // the still fades out
      await settleAnimations(page);
    };
    /** A recording to open: the car 26 minutes ago (EVENTS), from its start, and the clock of the stand-in. */
    const recording = () => {
      const now = Date.now();
      const at = now - 26 * MIN - 6000;
      return { now, at, path: `/nvr/1?at=${at}&ev=${at + 6000}` };
    };
    /** The frame around the page: the root flag, the dark column, bars, the tab bar's lens, the browser colour. */
    const frame = (page) => ev(page, () => {
      const q = (s) => document.querySelector(s);
      const vis = (s) => !!q(s) && __g.visible(q(s));
      const tabs = q('.app-tabs, .g-toptabs__row'); // below 900 px: the phone's bar, an upright tablet's words on top
      const meta = q('meta[name="theme-color"]');
      return {
        flag: document.documentElement.hasAttribute('data-g-immersive'),
        scheme: q('.app-content') ? q('.app-content').getAttribute('data-glas-scheme') : null,
        tabs: vis('.app-tabs, .g-toptabs'),
        chips: vis('.home-chips'),
        sidebar: vis('.app-sidebar'),
        cluster: vis('.app-header-cluster-wrapper'),
        // how far the page runs past the window's bottom (from 900 px it ends at the edge, F49)
        overflow: document.scrollingElement.scrollHeight - innerHeight,
        lens: tabs ? tabs.getAttribute('data-g-lens') : null,
        // the lens may fade in where it is (opacity); gliding or stretching is a move
        lensMoves: __g.anims('.g-tabs__lens').filter((a) => a.ms > 1 && a.props.some((x) => x !== 'opacity')).map((a) => a.name),
        themeColor: meta ? meta.getAttribute('content') : null,
        themeLum: meta && meta.getAttribute('content') ? __n.L(meta.getAttribute('content')) : null,
        // WebKit's document colour (base, html, then body; an opaque body wins): the home-screen app's status bar band
        body: getComputedStyle(document.body).backgroundColor,
      };
    });
    /** The top edge as WebKit (iOS 26) sees it (package 0.19.1, GLAS-DESIGN §7.33). It hit-tests only fixed and sticky
     *  boxes and what is inside them, at the middle of the top edge 4 px down (the viewport less 4 px on each side),
     *  pointer-events ignored, takes the topmost one and walks up from it: past boxes that are neither fixed nor sticky,
     *  and past fixed or sticky ones narrower than 90 % of that width while they are short (a tall one is a sidebar, no
     *  bar); one taller than 105 % of the height ends the walk, the first other one is the page's top bar. A home-screen
     *  app on an iPhone then shows its status bar on the first background on the way (a box at least 10 px high and 90 %
     *  wide) instead of laying its soft blur over the top of the page; a backdrop filter on the way leaves it without
     *  one colour. Also whether the picture's card has room to move in its column ([top gap, height left]). */
    const topEdge = (page) => ev(page, () => {
      const R = (el) => __g.r(el);
      const cs = (el) => getComputedStyle(el);
      const card = document.querySelector('.nvr-stage-card');
      const left = document.querySelector('.nvr-cam__left');
      const W = innerWidth - 8;
      const H = innerHeight - 8;
      const fixed = (el) => ['fixed', 'sticky'].includes(cs(el).position);
      const inFixed = (el) => {
        for (let a = el; a; a = a.parentElement) if (fixed(a)) return true;
        return false;
      };
      const name = (el) => el.tagName.toLowerCase() + (el.getAttribute('class') || '').trim().split(/\s+/).filter(Boolean).map((c) => '.' + c).join('');
      const s = document.createElement('style');
      s.textContent = '*, *::before, *::after { pointer-events: auto !important; }';
      document.head.append(s);
      let bar = null;
      try {
        const hit = document.elementsFromPoint(innerWidth / 2, 4).find(inFixed);
        if (hit) {
          bar = { kind: 'none', hit: name(hit) };
          let backdrop = false;
          let bg = null;
          for (let a = hit; a && a !== document.documentElement; a = a.parentElement) {
            const st = cs(a);
            const r = R(a);
            if ([st.backdropFilter, st.webkitBackdropFilter].some((f) => f && f !== 'none')) backdrop = true;
            if (!bg && r.h >= 10 && r.w >= 0.9 * W && __n.rgba(st.backgroundColor)[3] > 0) {
              bg = { el: name(a), a: __n.rgba(st.backgroundColor)[3], lum: __n.L(st.backgroundColor) };
            }
            if (!fixed(a)) continue;
            const kind = r.w < 0.9 * W ? (r.h >= 0.9 * H ? 'sidebar' : null) : r.h > 1.05 * H ? 'tooLarge' : 'bar';
            if (!kind) continue;
            bar = { ...bar, kind, el: name(a), card: a === card, w: Math.round(r.w), h: Math.round(r.h), backdrop, bg,
              hidden: st.visibility === 'hidden' || Number(st.opacity) < 0.1 };
            break;
          }
        }
      } finally {
        s.remove();
      }
      return { cardPos: cs(card).position, room: [Math.round(R(card).y - R(left).y), Math.round(R(left).h - R(card).h)], bar };
    });
    /** Whether WebKit takes the picture's card for the top bar, on the stage's opaque black. */
    const barOk = (t) => !!t && t.kind === 'bar' && t.card && !t.backdrop && !t.hidden && !!t.bg && t.bg.el.split('.').includes('nvr-stage')
      && t.bg.a === 1 && t.bg.lum < 0.02;
    /** The camera page's measures (K101). */
    const layout = (page) => ev(page, () => {
      const q = (s) => document.querySelector(s);
      const R = (el) => __g.r(el);
      const cs = (el, p) => getComputedStyle(el, p || null);
      const size = (el) => (el ? [Math.round(R(el).w), Math.round(R(el).h)] : null);
      const head = q('.nvr-cam__head');
      const stage = q('.nvr-stage');
      const back = q('.nvr-cam__head .nvr-iconbtn');
      const h1 = q('.nvr-cam__h1');
      const tabs = q('.nvr-tabs');
      const card = q('.nvr-stage-card');
      const right = q('.nvr-cam__right');
      const pill = q('.nvr-pill-ctl');
      return {
        appearance: q('.nvr-cam') ? q('.nvr-cam').getAttribute('data-nvr-appearance') : null,
        vw: innerWidth,
        vh: innerHeight,
        head: { pos: cs(head).position, y: Math.round(R(head).y), bottom: Math.round(R(head).bottom) },
        stage: { x: Math.round(R(stage).x), y: Math.round(R(stage).y), w: Math.round(R(stage).w), h: Math.round(R(stage).h),
          radius: cs(stage).borderTopLeftRadius },
        back: { size: size(back), radius: cs(back).borderTopLeftRadius, fill: __n.rgba(cs(back).backgroundColor)[3] },
        h1: [cs(h1).fontSize, cs(h1).lineHeight, cs(h1).fontWeight],
        badge: q('.nvr-cam__badge') ? q('.nvr-cam__badge').textContent.trim() : null,
        shade: [cs(stage, '::before').height, cs(stage, '::after').height],
        pill: { h: Math.round(R(pill).h), radius: cs(pill).borderTopLeftRadius },
        pbs: [...document.querySelectorAll('.nvr-pill-ctl .nvr-pb')].map(size),
        bar: Math.round(R(q('.nvr-stage-bar')).h),
        status: cs(q('.nvr-stage-title small')).fontSize,
        // no tabs on an upright tablet: timeline and events side by side (package 0.25.0)
        seg: tabs && { h: Math.round(R(tabs).h), btn: Math.round(R(tabs.querySelector('button')).h), active: tabs.getAttribute('data-active'),
          lens: cs(tabs, '::before').transitionProperty },
        panes: [...document.querySelectorAll('.nvr-pane')].map((p) => [Math.round(R(p).x), Math.round(R(p).w), Math.round(R(p).bottom),
          cs(p).borderTopLeftRadius]),
        fchip: q('.nvr-fchip') ? Math.round(R(q('.nvr-fchip')).h) : null,
        datechip: q('.nvr-datechip') ? Math.round(R(q('.nvr-datechip')).h) : null,
        tool: size(q('.nvr-vtl .tool')),
        fine: matchMedia('(hover: hover)').matches,
        toolsHidden: cs(q('.nvr-vtl .vtl-zoom')).clipPath !== 'none',
        body: Math.round(R(q('.nvr-cam__body')).h),
        rightBottom: Math.round(R(right).bottom),
        card: [cs(card).borderTopWidth, cs(card).borderTopLeftRadius, cs(card).boxShadow],
        right: [cs(right).borderTopWidth, cs(right).borderTopLeftRadius],
        stageBg: { a: __n.rgba(cs(stage).backgroundColor)[3], lum: __n.L(cs(stage).backgroundColor) },
      };
    }).then(async (l) => ({ ...l, top: await topEdge(page) }));
    /** What a layout misses of K101 (phone: picture edge to edge under the header; wide: header row above). */
    const layoutBad = (l, wide, insetTop = 0, softPocket = true, upright = false) => {
      const b = [];
      const want = (cond, what) => {
        if (!cond) b.push(what);
      };
      const j = JSON.stringify;
      want(l.appearance === 'immersive', 'appearance ' + l.appearance);
      want(l.pill.h === 52 && l.pill.radius === '26px', 'capsule ' + j(l.pill));
      want(l.pbs.length === 4 && l.pbs.every(([w, h]) => h === 44 && w >= 44), 'capsule buttons ' + j(l.pbs));
      want(l.bar >= 48 && l.status === '13px', `info bar ${l.bar} ${l.status}`);
      if (upright) want(!l.seg && l.panes.length === 2 && near(l.panes[0][1], l.panes[1][1]) && l.panes[1][0] - l.panes[0][0] - l.panes[0][1] === 12
        && l.panes.every((p) => p[2] <= l.vh - 16 && p[3] === '26px'), 'two cards ' + j([l.seg, l.panes, l.vh]));
      else want(l.panes.length === 1 && l.seg.h === 40 && l.seg.btn === 34 && l.seg.active === 'tl' && /translate/.test(l.seg.lens), 'segment ' + j(l.seg));
      want(l.fchip === 32, 'filter ' + l.fchip);
      want(l.datechip === 44, 'date chip ' + l.datechip);
      // two fingers zoom; the buttons show for a mouse and for the keyboard
      want(l.toolsHidden === !l.fine && (l.toolsHidden || same(l.tool, [36, 36])), 'zoom ' + j([l.tool, l.toolsHidden, l.fine]));
      want(same(l.back.size, [44, 44]), 'back ' + j(l.back));
      want(l.card[0] === '0px' && l.card[2] === 'none', 'picture card ' + j(l.card));
      if (wide) {
        want(l.top.cardPos !== 'sticky', 'picture card position ' + l.top.cardPos);
        want(l.head.pos !== 'absolute' && l.head.bottom <= l.stage.y, 'header ' + j(l.head));
        want(['50%', '22px'].includes(l.back.radius) && l.back.fill > 0, 'back fill ' + j(l.back));
        want(same(l.h1, ['34px', '41px', '700']), 'title ' + j(l.h1));
        want(l.stage.radius === '20px', 'picture radius ' + l.stage.radius);
        want(l.right[0] === '0px' && l.right[1] === (upright ? '0px' : '26px'), 'column ' + j(l.right));
      } else {
        want(l.head.pos === 'absolute' && l.head.y === 8 + insetTop, 'header ' + j(l.head));
        want(l.stage.y === 0 && l.stage.x === 0 && l.stage.w === l.vw, 'picture ' + j(l.stage));
        want(l.back.radius === '22px', 'back radius ' + l.back.radius);
        want(same(l.h1, ['17px', '22px', '600']), 'title ' + j(l.h1));
        // the top gradient grows with the safe area (the header moves down by it)
        want(same(l.shade, [`${104 + insetTop}px`, '120px']), 'gradients ' + j(l.shade));
        want(near(l.body, l.vh) && near(l.rightBottom, l.vh), `height ${l.body}/${l.rightBottom}/${l.vh}`);
        want(l.card[1] === '0px' && l.right[0] === '0px', 'cards ' + j([l.card, l.right]));
        // the picture's card is sticky without room to move, on the stage's opaque black; on the phone WebKit takes it
        // for the top bar (nothing fixed of HAPulse's above it there, GLAS-DESIGN §7.33).
        want(l.top.cardPos === 'sticky' && same(l.top.room, [0, 0]), 'picture card ' + j([l.top.cardPos, l.top.room]));
        if (softPocket) want(barOk(l.top.bar), 'top bar ' + j(l.top.bar));
        want(l.stageBg.a === 1 && l.stageBg.lum < 0.02, 'stage background ' + j(l.stageBg));
      }
      return b;
    };
    /** Colours in the page (the dark subtree must reach derived values, plan §5). */
    const colours = (page) => ev(page, () => {
      const q = (s) => document.querySelector(s);
      const c = (el, prop = 'color') => (el ? __n.L(getComputedStyle(el)[prop]) : null);
      return {
        root: c(document.documentElement, 'backgroundColor'),
        body: c(document.body, 'backgroundColor'),
        column: c(q('.app-content'), 'backgroundColor'),
        text: c(q('.nvr-cam')),
        status: c(q('.nvr-stage-title small')),
        tab: c(q('.nvr-tabs .nvr-tabs__tab--active') || q('.nvr-pane__title')),
        tabIdle: c(q('.nvr-tabs button:not(.nvr-tabs__tab--active)') || q('.nvr-evrow__t')),
        playhead: c(q('.nvr-vtl .vcenter'), 'backgroundColor'),
      };
    });
    /** Contrast of the first visible match: text (its colour against the pixels under its letters) or glyph (its svg, a jump arrow with its number). */
    const contrastOf = async (page, sel, kind, nth = 0) => {
      const loc = page.locator(sel).filter({ visible: true }).nth(nth);
      if (!(await loc.count())) return { missing: true };
      const box = await loc.evaluate((el, k) => {
        const t = k === 'glyph' ? el.querySelector('.nvr-skip') || el.querySelector('svg') : el;
        if (!t) return null;
        const b = t.getBoundingClientRect();
        return { x: b.left, y: b.top, w: b.width, h: b.height, fg: getComputedStyle(t).color };
      }, kind);
      if (!box) return { missing: true };
      const clip = { x: Math.max(0, Math.floor(box.x) - 3), y: Math.max(0, Math.floor(box.y) - 3), width: Math.ceil(box.w) + 6,
        height: Math.ceil(box.h) + 6 };
      const hide = (on) => loc.evaluate((el, [k, h]) => {
        const t = k === 'glyph' ? el.querySelector('.nvr-skip') || el.querySelector('svg') : el;
        if (h) t.setAttribute('data-n-hide', k);
        else t.removeAttribute('data-n-hide');
      }, [kind, on]);
      const a = await page.screenshot({ clip });
      await hide(true);
      const b = await page.screenshot({ clip });
      await hide(false);
      return ev(page, ([x, y, fg]) => __n.contrast(x, y, fg), [a.toString('base64'), b.toString('base64'), box.fg]);
    };

    // 1. The camera page immersive (K101–K104, E13): on the phone and an upright iPad the page owns the screen (no tab or
    //    chip bar, the picture from the top edge, the header over it; on the phone the picture's card is the top bar
    //    iOS 26 takes for the status bar, package 0.19.1) and both come back afterwards, the tab bar's lens in
    //    place; from 900 px the sidebar goes (F49), the header row with the chips stays and the page ends at the
    //    window's bottom; both come back afterwards. The page (html and body: the home-screen app's status bar band takes the
    //    body's colour, plan E7 N1) and the content column are dark in both modes (also derived colours), the browser
    //    colour too. Measures of K101; safe areas (CDP) and clip mode on a recording; contrast over
    //    light grey, white (reported) and the infrared picture.
    await block('nvrImmersive', async () => {
      const res = {};
      const bad = [];
      for (const [device, mode] of [['phone', 'light'], ['phone', 'dark'], ['ipadUpright', 'light'], ['ipad', 'dark'], ['desktop', 'light'],
        ['desktop', 'dark']]) {
        const key = `${device}-${mode}`;
        const wide = DEVICES[device].viewport.width >= 900;
        // from the cameras' overview: the page after "back", so its bars and colours are the ones to come back
        const o = await open(device, 'glas', '/nvr', { mode });
        try {
          const before = await frame(o.page);
          // the frame jumps with the sidebar instead of gliding (F49, data-g-frame-snap): no margin or left transition
          await ev(o.page, () => {
            window.__slides = [];
            document.addEventListener('transitionrun', (e) => {
              if (/^(margin-left|left)$/.test(e.propertyName) && e.target.matches('.app-content, .app-header-cluster-wrapper, .app-banner, .g-edge')) {
                window.__slides.push(`${e.target.className} ${e.propertyName}`);
              }
            }, true);
          });
          await go(o.page, '/nvr/1');
          await camReady(o.page, 'live');
          const on = await frame(o.page);
          const lay = await layout(o.page);
          const col = await colours(o.page);
          await o.page.locator(`.nvr-cam__head ${L('nvr.back')}`).click();
          await until(o.page, () => !document.documentElement.hasAttribute('data-g-immersive') && !!document.querySelector('.nvr-layout'));
          const after = await frame(o.page);
          await new Promise((r) => setTimeout(r, 700));
          const slides = await ev(o.page, () => window.__slides);
          const upright = device === 'ipadUpright'; // below 900 px too: the header row above, no bars of HAPulse's
          const b = layoutBad(lay, wide || upright, 0, device === 'phone', upright);
          if (slides.length) b.push('frame slides ' + JSON.stringify(slides));
          if (!on.flag || on.scheme !== 'dark') b.push('not immersive ' + JSON.stringify(on));
          if (after.flag || after.scheme) b.push('frame stays immersive');
          if (wide) {
            if (on.sidebar || !after.sidebar) b.push('sidebar ' + JSON.stringify([on.sidebar, after.sidebar]));
            if (!on.cluster || !after.cluster) b.push('header row ' + JSON.stringify([on.cluster, after.cluster]));
            if (on.overflow > 1) b.push('page runs past the window ' + on.overflow);
          } else {
            if (!before.tabs || on.tabs || on.chips) b.push('bars on the page ' + JSON.stringify([before.tabs, on.tabs, on.chips]));
            if (!after.tabs) b.push('tab bar not back');
            if (after.lens !== '0' || after.lensMoves.length) b.push(`lens glides (${after.lens}, ${after.lensMoves})`);
          }
          if (!(on.themeLum < 0.02) || after.themeColor !== before.themeColor) b.push(`browser colour ${before.themeColor} → ${on.themeColor} → ${after.themeColor}`);
          if (!(col.root < 0.02 && col.body < 0.02 && col.column < 0.02)) b.push('page not dark ' + JSON.stringify([col.root, col.body, col.column]));
          if (after.body !== before.body) b.push(`body colour stays ${before.body} → ${after.body}`);
          if (!(col.text > 0.8 && col.tab > 0.8 && col.playhead > 0.8)) b.push('texts not light ' + JSON.stringify(col));
          if (!(col.status > 0.15 && col.status < 0.75 && col.tabIdle > 0.15 && col.tabIdle < 0.75)) b.push('secondary texts ' + JSON.stringify(col));
          res[key] = { bad: b, lay: { head: lay.head, stage: lay.stage, body: lay.body }, col, lens: [before.lens, after.lens], theme: on.themeColor };
          bad.push(...b.map((x) => `${key}: ${x}`));
        } finally {
          await o.close();
        }
      }

      // safe areas of an iPhone with a notch (47 / 34) on a recording; the events list; clip mode
      {
        const r = recording();
        const o = await open('phone', 'glas', r.path, { sentinel: { now: r.now }, safeArea: { top: 47, bottom: 34 } });
        try {
          await camReady(o.page, 'rec');
          const lay = await layout(o.page);
          const sa = await ev(o.page, () => {
            const q = (s) => document.querySelector(s);
            const off = (s, ref) => (q(s) && __g.visible(q(s)) ? Math.round(__g.r(q(ref)).bottom - __g.r(q(s)).bottom) : null);
            return { chip: off('.nvr-datechip', '.nvr-cam__right'), zoom: off('.nvr-vtl .vtl-zoom', '.nvr-vtl'), live: off('.livejump', '.nvr-cam__right'),
              vtlBottom: Math.round(__g.r(q('.nvr-vtl')).bottom) };
          });
          await o.page.locator('.nvr-tabs button').nth(1).click();
          await until(o.page, () => !!document.querySelector('.nvr-evlist'));
          sa.list = await ev(o.page, () => getComputedStyle(document.querySelector('.nvr-evlist')).paddingBottom);
          await o.page.locator('.nvr-tabs button').nth(0).click();
          await until(o.page, () => !!document.querySelector('.nvr-vtl'));
          await o.page.locator(L('nvr.clip.download')).click();
          await until(o.page, () => !!document.querySelector('.nvr-cam__body--clip .nvr-clipbar'));
          await settleAnimations(o.page);
          const clip = await ev(o.page, () => {
            const q = (s) => document.querySelector(s);
            const vis = (s) => !!q(s) && __g.visible(q(s));
            const st = __g.r(q('.nvr-stage'));
            const head = __g.r(q('.nvr-cam__head'));
            const cb = __g.r(q('.nvr-clipbar'));
            return { stage: { x: Math.round(st.x), w: Math.round(st.w), h: Math.round(st.h), y: Math.round(st.y), bottom: Math.round(st.bottom) },
              vw: innerWidth, vh: innerHeight, head: { y: Math.round(head.y), bottom: Math.round(head.bottom), shown: vis('.nvr-cam__head') },
              bar: vis('.nvr-stage-bar'), tabs: vis('.nvr-tabs'), filters: vis('.nvr-filters'), clipbar: vis('.nvr-clipbar'),
              // the sound button beside the control capsule, as without clip mode
              soundGap: Math.round(__g.r(q('.nvr-mute')).x - (__g.r(q('.nvr-pill-ctl')).x + __g.r(q('.nvr-pill-ctl')).w)),
              barEdges: [Math.round(cb.x), Math.round(innerWidth - cb.x - cb.w), Math.round(cb.y - __g.r(q('.nvr-stage-bar')).bottom)],
              timeline: Math.round(innerHeight - __g.r(q('.nvr-vtl')).y) };
          });
          clip.top = await topEdge(o.page);
          await o.page.locator('.nvr-clipbar .nvr-clipbar__close').click();
          const closed = await until(o.page, () => !document.querySelector('.nvr-cam__body--clip'));
          const b = layoutBad(lay, false, 47).filter((x) => !x.startsWith('badge'));
          if (lay.badge === DE['nvr.live'] || !/\d\d:\d\d:\d\d/.test(lay.badge || '')) b.push('time badge ' + lay.badge);
          // the events list ends above the date chip: 62 px + the inset
          // (the zoom buttons are out of sight with fingers)
          if (!(sa.chip === 44 && sa.live === 44 && sa.list === '96px')) b.push('safe area ' + JSON.stringify(sa));
          // clip mode as in the app: the picture stays edge to edge (4:3) with its bar, the sound button keeps its gap, the
          // clip bar takes the place of tabs and filters, below it the timeline down to the edge
          const st = clip.stage;
          if (!(st.x === 0 && st.w === clip.vw && near(st.h, Math.round((clip.vw * 3) / 4), 1) && st.y === 0)) b.push('clip picture ' + JSON.stringify(st));
          if (!(clip.head.shown && clip.head.y === 55 && clip.head.bottom <= st.bottom)) b.push('clip header ' + JSON.stringify(clip.head));
          if (!(clip.soundGap >= 8)) b.push('clip sound button ' + clip.soundGap);
          if (!clip.bar || clip.tabs || clip.filters || !clip.clipbar || !same(clip.barEdges, [12, 12, 8]) || clip.timeline < 200 || !closed) b.push('clip mode ' + JSON.stringify(clip));
          // the picture's card stays the top bar WebKit takes (the clip bar is not in its column)
          if (!(clip.top.cardPos === 'sticky' && same(clip.top.room, [0, 0]) && barOk(clip.top.bar))) b.push('clip top bar ' + JSON.stringify(clip.top));
          res.safeArea = { bad: b, sa, clip };
          bad.push(...b.map((x) => `safe area: ${x}`));
        } finally {
          await o.close();
        }
      }

      // a long name on the phone: between the back button and the action (no overlap), ending in an ellipsis, the time
      // badge kept
      {
        const r = recording();
        const cameras = [{ id: '1', name: 'Garten hinten links am Zaun beim Schuppen', picture: 'day' }];
        const o = await open('phone', 'glas', r.path, { sentinel: { now: r.now, cameras } });
        try {
          await camReady(o.page, 'rec');
          const n = await ev(o.page, () => {
            const q = (s) => document.querySelector(s);
            const rect = (el) => el.getBoundingClientRect();
            const h1 = q('.nvr-cam__h1');
            const name = rect(q('.nvr-cam__name') || h1);
            const back = rect(q('.nvr-cam__head .nvr-iconbtn'));
            const act = rect(q('.nvr-cam__actions'));
            const badge = q('.nvr-cam__badge--time');
            return { left: Math.round(name.left - back.right), right: Math.round(act.left - name.right),
              cut: h1.scrollWidth > h1.clientWidth, badge: !!badge && badge.scrollWidth <= Math.ceil(rect(badge).width) };
          });
          res.longName = n;
          if (!(n.left >= 4 && n.right >= 4 && n.cut && n.badge)) bad.push('long name ' + JSON.stringify(n));
        } finally {
          await o.close();
        }
      }

      // contrast over the picture (GLAS-DESIGN §2 rule 5): light grey and the infrared picture must pass, pure white is
      // reported. Text ≥ 4.5:1 (title, time, "1×"), glyphs ≥ 3:1 (capsule, sound, the header's circles).
      const contrast = {};
      const TEXT = ['title', 'time', 'speed'];
      for (const picture of ['grey', 'night', 'white']) {
        for (const device of ['phone', 'desktop']) {
          const r = recording();
          const o = await open(device, 'glas', r.path, { sentinel: { now: r.now, picture } });
          try {
            await camReady(o.page, 'rec');
            if (device !== 'phone') {
              // a pointer shows the capsule (the package fades it in on hover)
              await o.page.locator('.nvr-stage').hover();
              await until(o.page, () => getComputedStyle(document.querySelector('.nvr-pill-ctl')).opacity === '1');
            }
            const items = {};
            if (device === 'phone') {
              items.title = await contrastOf(o.page, '.nvr-cam__h1', 'text');
              items.time = await contrastOf(o.page, '.nvr-cam__badge--time', 'text');
              for (let i = 0; i < 2; i++) items['head' + i] = await contrastOf(o.page, '.nvr-cam__head .nvr-iconbtn', 'glyph', i);
            }
            items.speed = await contrastOf(o.page, '.nvr-pill-ctl .nvr-pb--speed', 'text');
            for (let i = 0; i < 3; i++) items['ctl' + i] = await contrastOf(o.page, '.nvr-pill-ctl .nvr-pb:not(.nvr-pb--speed)', 'glyph', i);
            items.sound = await contrastOf(o.page, '.nvr-mute', 'glyph');
            const key = `${picture}-${device}`;
            contrast[key] = Object.fromEntries(Object.entries(items).map(([k, v]) => [k, v.missing ? 'missing' : v.ratio]));
            for (const [k, v] of Object.entries(items)) {
              if (v.missing || !(v.n >= 10)) bad.push(`contrast ${key} ${k}: no glyphs`);
              else if (picture !== 'white' && v.ratio < (TEXT.includes(k) ? 4.5 : 3)) bad.push(`contrast ${key} ${k}: ${v.ratio}`);
            }
          } finally {
            await o.close();
          }
        }
      }
      out.nvrImmersive = { bad, cases: res, contrast };
      out.nvrImmersiveOk = bad.length === 0;
    });

    // 2. The camera page's functions (J5–J7): deep link to a recording, ±15 s,
    //    pause/play, tempo, sound (the switch; the stand-in's recording has no audio track: audible sound is lab),
    //    snapshot (download), fullscreen, tabs (the running event says "läuft"), class filter, zoom, keyboard, LIVE,
    //    date window (a day and a time), Picture-in-Picture refused in a Home-Screen app (the note offers Safari), clip
    //    mode, "l" for live. Scrub and the relay: lab.
    const keepRun = async (device) => {
      const r = recording();
      const res = {};
      const step = async (name, fn) => {
        try {
          res[name] = await fn();
        } catch (e) {
          res[name] = { ok: false, why: String(e && e.message).split('\n')[0].slice(0, 160) };
        }
      };
      const o = await open(device, 'glas', r.path, { sentinel: { now: r.now } });
      const { page } = o;
      const st = () => ev(page, () => window.__snvr.state());
      const ts = () => ev(page, () => window.__snvr.ctl.currentTs());
      const click = (sel) => page.locator(sel).filter({ visible: true }).first().click();
      const blur = () => ev(page, () => document.activeElement && document.activeElement.blur && document.activeElement.blur());
      /** A jump by `want` ms: the playhead lands there (playing on meanwhile). */
      const jump = async (act, want) => {
        const t0 = await ts();
        const w0 = Date.now();
        await act();
        const moved = await until(page, ([a, d, w]) => {
          const t = window.__snvr.ctl.currentTs();
          return t != null && Math.abs(t - (a + d + (Date.now() - w))) < 3500;
        }, [t0, want, w0]);
        const d = (await ts()) - t0 - (Date.now() - w0);
        return { ok: moved && d > want - 3500 && d < want + 1500, d: Math.round(d) };
      };
      try {
        await step('deepLink', async () => {
          await camReady(page, 'rec');
          const s = await st();
          const t = await ts();
          return { ok: !s.live && s.transport === 'native' && t > r.at - 2000 && t < r.at + 20000, transport: s.transport, from: Math.round(t - r.at) };
        });
        await step('back15', () => jump(() => click(L('nvr.player.back15')), -15000));
        await step('fwd15', () => jump(() => click(L('nvr.player.fwd15')), 15000));
        await step('pause', async () => {
          await click(L('nvr.player.pause'));
          const paused = await until(page, () => window.__snvr.state().paused);
          const a = await ts();
          await sleep(700);
          const still = (await ts()) - a;
          await click(L('nvr.player.play'));
          const playing = await until(page, () => !window.__snvr.state().paused);
          const c = await ts();
          await sleep(700);
          const ran = (await ts()) - c;
          return { ok: paused && playing && Math.abs(still) < 150 && ran > 300, still, ran };
        });
        await step('speed', async () => {
          const seq = [];
          for (let i = 0; i < 4; i++) {
            await click('.nvr-pill-ctl .nvr-pb--speed');
            await sleep(120);
            seq.push(`${(await st()).rate}:${(await page.locator('.nvr-pill-ctl .nvr-pb--speed').textContent()).trim()}`);
          }
          return { ok: same(seq, ['2:2×', '4:4×', '8:8×', '1:1×']), seq };
        });
        await step('sound', async () => {
          if (!(await page.locator('.nvr-mute').count())) return { ok: false, why: 'no sound button' };
          await click('.nvr-mute');
          const on = await until(page, () => window.__snvr.state().sound && document.querySelector('.nvr-mute').getAttribute('aria-pressed') === 'true');
          await click('.nvr-mute');
          const off = await until(page, () => !window.__snvr.state().sound);
          return { ok: on && off };
        });
        await step('snapshot', async () => {
          const dl = page.waitForEvent('download', { timeout: 6000 });
          await click(L('nvr.player.snapshot'));
          const d = await dl;
          const name = d.suggestedFilename();
          await d.cancel().catch(() => {});
          return { ok: /^Einfahrt_\d{6}\.jpg$/.test(name), name };
        });
        await step('fullscreen', async () => {
          await click(L('nvr.player.fullscreen'));
          const on = await until(page, () => !!document.fullscreenElement && document.fullscreenElement.classList.contains('nvr-stage'));
          const look = await ev(page, () => {
            const s = document.querySelector('.nvr-stage');
            return { radius: getComputedStyle(s).borderTopLeftRadius, shade: getComputedStyle(s, '::before').display };
          });
          await ev(page, () => document.exitFullscreen());
          const off = await until(page, () => !document.fullscreenElement);
          const glas = (look.radius === '0px' && (device !== 'phone' || look.shade === 'none'));
          return { ok: on && off && glas, look };
        });
        await step('tabs', async () => {
          await page.locator('.nvr-tabs button').nth(1).click();
          const list = await until(page, () => !!document.querySelector('.nvr-evlist') && __g.visible(document.querySelector('.nvr-evlist')));
          const running = await ev(page, () => [...document.querySelectorAll('.nvr-evrow__open')].map((x) => x.textContent.trim()));
          await page.locator('.nvr-tabs button').nth(0).click();
          const back = await until(page, () => !!document.querySelector('.nvr-vtl') && __g.visible(document.querySelector('.nvr-vtl')));
          return { ok: list && back && running.length === 1 && running[0].includes(DE['nvr.events.running']), running };
        });
        await step('filter', async () => {
          // on the events list (the timeline draws only what is in view): the first class off hides its events
          await page.locator('.nvr-tabs button').nth(1).click();
          await until(page, () => !!document.querySelector('.nvr-evlist'));
          const count = () => ev(page, () => document.querySelectorAll('.nvr-evlist .nvr-evrow').length);
          const n0 = await count();
          await click('.nvr-fchip');
          const off = await until(page, () => document.querySelector('.nvr-fchip').getAttribute('aria-pressed') === 'false');
          const n1 = await count();
          await click('.nvr-fchip');
          const on = await until(page, () => document.querySelector('.nvr-fchip').getAttribute('aria-pressed') === 'true');
          const n2 = await count();
          await page.locator('.nvr-tabs button').nth(0).click();
          await until(page, () => !!document.querySelector('.nvr-vtl'));
          return { ok: off && on && n1 > 0 && n1 < n0 && n2 === n0, counts: [n0, n1, n2] };
        });
        await step('zoom', async () => {
          await until(page, () => { const e = document.querySelector('.nvr-vtl .vtl-scroll'); return e.scrollHeight > 2 * e.clientHeight; });
          const h = () => ev(page, () => document.querySelector('.nvr-vtl .vtl-scroll').scrollHeight);
          // the tabs before put a new timeline there: as high as its box until the day is laid out
          await until(page, () => { const el = document.querySelector('.nvr-vtl .vtl-scroll'); return el.scrollHeight > el.clientHeight * 1.5; });
          const h0 = await h();
          let zoom = (into) => click(L(into ? 'nvr.timeline.zoomIn' : 'nvr.timeline.zoomOut'));
          if (device === 'phone') {
            // two fingers, 1.7 times as far apart (or back)
            const box = await page.locator('.nvr-vtl').boundingBox();
            const [x, y] = [box.x + box.width / 2, box.y + box.height / 2];
            const cdp = await page.context().newCDPSession(page);
            const touch = (type, d) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: d ? [{ x, y: y - d, id: 1 }, { x, y: y + d, id: 2 }] : [] });
            zoom = async (into) => {
              const [a, b] = into ? [40, 68] : [68, 40];
              await touch('touchStart', a);
              for (let i = 1; i <= 7; i++) await touch('touchMove', a + ((b - a) * i) / 7);
              await touch('touchEnd');
            };
          }
          await zoom(true);
          await sleep(400);
          const h1 = await h();
          await zoom(false);
          await sleep(400);
          const h2 = await h();
          return { ok: h1 > h0 * 1.3 && Math.abs(h2 - h0) / h0 < 0.05, heights: [h0, h1, h2] };
        });
        await step('keyboard', async () => {
          await blur();
          await page.keyboard.press('Space');
          const paused = await until(page, () => window.__snvr.state().paused);
          await page.keyboard.press('Space');
          const resumed = await until(page, () => !window.__snvr.state().paused);
          const j = await jump(() => page.keyboard.press('ArrowLeft'), -15000);
          return { ok: paused && resumed && j.ok, d: j.d, paused, resumed };
        });
        await step('liveJump', async () => {
          await click('.livejump');
          const live = await until(page, () => window.__snvr.state().live, null, 10000);
          const badge = await ev(page, () => (document.querySelector('.nvr-cam__badge--live') || {}).textContent || null);
          return { ok: live && badge === DE['nvr.live'], badge };
        });
        await step('date', async () => {
          await click('.nvr-datechip__lbl');
          const shown = await until(page, () => !!document.querySelector('.nvr-dt__grid'));
          // yesterday 23:00 (recordings run from 22:00 yesterday)
          const y = await ev(page, () => {
            const d = new Date();
            d.setDate(d.getDate() - 1);
            return { day: d.getDate(), prevMonth: d.getMonth() !== new Date().getMonth() };
          });
          if (y.prevMonth) await page.locator(L('nvr.date.prevMonth')).click();
          await page.locator('.nvr-dt__d:not(.nvr-dt__d--off):not(:disabled)').filter({ hasText: new RegExp(`^${y.day}$`) }).first().click();
          await page.locator('.nvr-dt__time').fill('23:00');
          await page.locator(`.nvr-date-panel ${L('nvr.date.go')}`).click();
          const closed = await until(page, () => !document.querySelector('.nvr-dt__grid'));
          const playing = await until(page, () => {
            const s = window.__snvr.state();
            const v = document.querySelector('.nvr-stage video');
            return !s.live && s.playhead != null && !!v && v.readyState >= 2;
          }, null, 12000);
          const at = await ev(page, () => {
            const d = new Date(window.__snvr.ctl.currentTs());
            const y2 = new Date();
            y2.setDate(y2.getDate() - 1);
            return { yesterday: d.getDate() === y2.getDate() && d.getMonth() === y2.getMonth(), hour: d.getHours() };
          });
          return { ok: shown && closed && playing && at.yesterday && at.hour === 23, at };
        });
        await step('pip', async () => {
          await ev(page, () => {
            Object.defineProperty(navigator, 'standalone', { configurable: true, get: () => true });
            HTMLVideoElement.prototype.requestPictureInPicture = function () {
              return Promise.reject(new DOMException('blocked', 'NotSupportedError'));
            };
          });
          await click(L('nvr.player.pip'));
          const shown = await until(page, () => !!document.querySelector('.nvr-pipnote'));
          const note = await ev(page, () => {
            const n = document.querySelector('.nvr-pipnote');
            const a = n && n.querySelector('.nvr-pipnote__open');
            return n ? { text: n.querySelector('span').textContent, link: a && a.textContent, href: a && a.getAttribute('href') } : null;
          });
          return { ok: shown && note.text === DE['nvr.player.pipHomeScreen'] && note.link === DE['nvr.player.openInSafari']
            && /^x-safari-https:\/\/192\.0\.2\.10\//.test(note.href), note: note && { link: note.link, href: (note.href || '').slice(0, 40) } };
        });
        await step('clip', async () => {
          await click(L('nvr.clip.download'));
          const on = await until(page, () => !!document.querySelector('.nvr-clipbar') && !!document.querySelector('.nvr-cam__right--clip'));
          // it begins at the picture: no length yet, nothing to create
          const begun = await ev(page, () => ({ chips: [...document.querySelectorAll('.nvr-clipbar .nvr-clipchip__v')].map((x) => x.textContent),
            create: document.querySelector('.nvr-clipbar .nvr-btn--primary').disabled }));
          await click('.nvr-clipbar .nvr-clipbar__close');
          const off = await until(page, () => !document.querySelector('.nvr-clipbar'));
          return { ok: on && off && begun.chips.length === 2 && begun.chips[0] === begun.chips[1] && begun.create, begun };
        });
        await step('keyLive', async () => {
          await blur();
          await page.keyboard.press('l');
          return { ok: await until(page, () => window.__snvr.state().live, null, 10000) };
        });
      } finally {
        await o.close();
      }
      return res;
    };
    await block('nvrKeep', async () => {
      const res = {};
      for (const device of ['phone', 'desktop']) {
        res[device] = await keepRun(device);
      }
      const bad = [];
      const names = Object.keys(res.phone);
      for (const [k, steps] of Object.entries(res)) {
        if (!same(Object.keys(steps), names)) bad.push(`${k}: steps ${Object.keys(steps).join(',')}`);
        for (const [s, v] of Object.entries(steps)) if (!v.ok) bad.push(`${k} ${s}: ${JSON.stringify(v).slice(0, 200)}`);
      }
      out.nvrKeep = { bad, steps: names, lab: ['scrub (relay)', 'relay seek and speed', 'audible sound'], detail: res };
      out.nvrKeepOk = bad.length === 0 && names.length === 17;
    });

    // 3. The other NVR views (J1, J2, J4, J8–J12) and the Glas looks of K105 that a check can read (circles 44, radii,
    //    the strip's time).
    const overview = (page) => ev(page, () => {
      const q = (s) => document.querySelector(s);
      const all = (s) => [...document.querySelectorAll(s)];
      const txt = (el) => (el ? el.textContent.trim().replace(/\s+/g, ' ') : null);
      const cs = (el) => getComputedStyle(el);
      return {
        actions: all('.nvr-actions > .icon-btn').map((b) => ({ label: b.getAttribute('aria-label'), title: b.getAttribute('title'),
          size: [Math.round(__g.r(b).w), Math.round(__g.r(b).h)], radius: cs(b).borderTopLeftRadius, fill: __n.rgba(cs(b).backgroundColor)[3] })),
        // the head's actions behind one "⋯" (plan E7 N2)
        menu: q('.nvr-actions .g-hmenu__btn') ? (() => {
          const b = q('.nvr-actions .g-hmenu__btn');
          return { label: b.getAttribute('aria-label'), size: [Math.round(__g.r(b).w), Math.round(__g.r(b).h)],
            radius: cs(b).borderTopLeftRadius, fill: __n.rgba(cs(b).backgroundColor)[3] };
        })() : null,
        // the NVR card's tiles and events (`.nvr-gl-page`)
        tiles: all('.nvr-layout .nvr-gl__cam').map((t) => {
          // the picture in front (@sentinel-nvr/web ≥ 0.22.1 loads the next snapshot in a second <img> behind it, z-index 0)
          const img = [...t.querySelectorAll('img.nvr-camtile__img')].find((i) => i.style.zIndex !== '0');
          const state = t.getAttribute('data-state');
          return { name: txt(t.querySelector('.nvr-gl__name')),
            badge: state === 'offline' || state === 'stalled' ? txt(t.querySelector('.nvr-gl__badge')) : null,
            dot: t.querySelector('.nvr-gl__dot') ? (state === 'ok' ? 'rec' : 'off') : null,
            img: img ? ((/api\/(snapshot|thumb)/.exec(img.src) || [])[1] || 'other') + (img.complete && img.naturalWidth > 0 ? '' : ' (not loaded)') : 'placeholder',
            meta: txt(t.querySelector('.nvr-gl__today')), radius: cs(t).borderTopLeftRadius };
        }),
        // the hero's facts: the state and the values (events today, recording, storage, retention); a tafel like the
        // other pages' heads (GLAS-DESIGN §7.34)
        hero: q('.nvr-overview .nvr-tafel')
          ? { state: txt(q('.nvr-overview .nvr-tafel .nvr-tafel__title')),
            values: all('.nvr-overview .nvr-tafel .nvr-tafel__value').map(txt).map((v) => v.replace(/\s+/g, '')),
            problem: !!q('.nvr-tafel--problem'),
            // its look as the other pages' tafeln (glas-checks-pages.cjs): no wash, the symbol in a circle 56, the state
            // 22 700 in the problem's red ink
            look: (() => {
              const card = q('.nvr-overview .nvr-tafel');
              const badge = card.querySelector('.nvr-tafel__badge');
              const title = cs(card.querySelector('.nvr-tafel__title'));
              const probe = document.createElement('span');
              probe.style.color = 'var(--g-red-ink)';
              card.append(probe);
              const red = cs(probe).color;
              probe.remove();
              return { grad: cs(card).backgroundImage, badge: Math.round(badge.getBoundingClientRect().width),
                round: parseFloat(cs(badge).borderTopLeftRadius) >= badge.getBoundingClientRect().width / 2 - 0.5,
                title: `${title.fontSize} ${title.fontWeight}`, red: title.color === red && cs(badge).color === red };
            })() }
          : null,
        // the classes as words under the time, as on the NVR card
        strip: { n: all('.nvr-layout .nvr-gl__ev').length,
          labels: all('.nvr-layout .nvr-gl__ev-sub').map((el) => txt(el).split(' · ')[0]),
          days: all('.nvr-layout .nvr-gl__ev-day').length,
          img: q('.nvr-layout .nvr-gl__ev-img') ? cs(q('.nvr-layout .nvr-gl__ev-img')).borderTopLeftRadius : null,
          time: q('.nvr-layout .nvr-gl__ev-time') ? [cs(q('.nvr-layout .nvr-gl__ev-time')).fontSize, cs(q('.nvr-layout .nvr-gl__ev-time')).fontWeight] : null },
        bars: all('.nvr-chart__bar').length,
        meter: !!q('.nvr-meter') && __g.visible(q('.nvr-meter')),
      };
    });
    /** Opens a window of the overview's head from its "⋯" menu (plan E7 N2). */
    const headOpen = async (page, which) => {
      await page.locator('.g-hmenu__btn').click();
      await page.locator(`.g-hmenu__item:has-text("${DE[which === 'setup' ? 'glas.nvr.menu.setup' : 'glas.nvr.menu.rooms']}")`).click();
    };
    const pagesRun = async () => {
      const style = 'glas';
      const r = {};
      // J1: the routes
      {
        const o = await open('phone', style, '/nvr');
        try {
          r.routes = { overview: await until(o.page, () => !!document.querySelector('.nvr-layout')) };
          await go(o.page, '/nvr/1');
          r.routes.camera = await until(o.page, () => !!document.querySelector('.nvr-cam'));
          await go(o.page, '/nvr/1/unknown');
          r.routes.unknown = await until(o.page, () => location.pathname === '/nvr' && !!document.querySelector('.nvr-layout'));
        } finally {
          await o.close();
        }
      }
      // J2: the overview — head actions, hero, events strip, tiles (offline with the thumbnail, recording hangs), chart,
      //     storage; the connection window prefilled; the rooms window with "Nach Namen vorschlagen" (J9)
      {
        const now = Date.now();
        const o = await open('desktop', style, '/nvr', { sentinel: { now } });
        try {
          await until(o.page, () => {
            const tiles = [...document.querySelectorAll('.nvr-layout :is(.nvr-camtile, .nvr-gl__cam)')];
            return tiles.length === 4 && tiles.every((t) => { const i = [...t.querySelectorAll('img.nvr-camtile__img')].find((x) => x.style.zIndex !== '0'); return i && i.complete && i.naturalWidth > 0; });
          }, null, 12000);
          await settleAnimations(o.page); // Glas: the page rises in (g-rise, opacity)
          r.overview = await overview(o.page);
          r.overview.yesterday = EVENTS.filter(([, ago]) => now - ago * MIN < berlinMidnight(now)).length;
          // F46: from 900 px the events strip scrolls with the mouse through its glass buttons (NvrStrip), shown on hover
          {
            const paddles = () => ev(o.page, () => [...document.querySelectorAll('.nvr-layout .nvr-gl__strip--events .nvr-gl__paddle')]
              .map((b) => [b.dataset.dir, getComputedStyle(b).opacity]));
            const p = { idle: await paddles() };
            await o.page.locator('.nvr-layout .nvr-gl__events').hover();
            await until(o.page, () => [...document.querySelectorAll('.nvr-layout .nvr-gl__paddle')].some((b) => getComputedStyle(b).opacity === '1'));
            p.hover = await paddles();
            await o.page.locator('.nvr-layout .nvr-gl__strip--events .nvr-gl__paddle[data-dir="next"]').click();
            p.scrolled = await until(o.page, () => document.querySelector('.nvr-layout .nvr-gl__events').scrollLeft > 100);
            p.after = await paddles();
            await o.page.mouse.move(0, 0);
            r.overview.paddles = p;
          }
          await headOpen(o.page, 'setup');
          await until(o.page, () => !!document.querySelector('[role="dialog"] .nvr-setup__fields'));
          r.connection = await ev(o.page, () => document.querySelector('[role="dialog"] .nvr-setup__fields input[type="url"]').value);
          await o.page.keyboard.press('Escape');
          await until(o.page, () => !document.querySelector('[role="dialog"] .nvr-setup__fields'));
          await headOpen(o.page, 'rooms');
          const rows = await until(o.page, () => document.querySelectorAll('.nvr-camrooms__row').length === 4);
          await o.page.getByRole('button', { name: DE['cameraSource.rooms.suggest'] }).click();
          const values = await ev(o.page, () => [...document.querySelectorAll('.nvr-camrooms .nvr-select__native')].map((s) => s.value));
          await o.page.getByRole('button', { name: DE['cameraSource.rooms.save'] }).click();
          const closed = await until(o.page, () => !document.querySelector('.nvr-camrooms'));
          const stored = await ev(o.page, () => JSON.parse(localStorage.getItem('hapulse:settings')).state.customization.nvrCameraRooms);
          r.rooms = { rows, values, closed, stored };
        } finally {
          await o.close();
        }
      }
      // J2: a refresh fails after the first load (banner over the last data), the storage is gone (hero)
      {
        const o = await open('desktop', style, '/nvr', { sentinel: { stats: { storageOk: false, storageProblem: 'missing' } } });
        try {
          await until(o.page, () => !!document.querySelector('.nvr-layout'));
          o.log.set('fail', 503);
          await ev(o.page, () => document.dispatchEvent(new Event('visibilitychange')));
          const banner = await until(o.page, () => !!document.querySelector('.nvr-banner'));
          r.trouble = await ev(o.page, () => ({ banner: (document.querySelector('.nvr-banner') || {}).textContent || null,
            danger: !!document.querySelector('.nvr-tafel--problem'),
            state: ((document.querySelector('.nvr-overview .nvr-tafel .nvr-tafel__title') || {}).textContent || '').trim() }));
          r.trouble.shown = banner;
        } finally {
          await o.close();
        }
      }
      // J4 / J10: the security page's section and a room with Sentinel's cameras
      r.security = {};
      for (const device of ['phone', 'desktop']) {
        const o = await open(device, style, '/security');
        try {
          await until(o.page, () => document.querySelectorAll('.nvr-sec .nvr-camtile').length === 4);
          r.security[device] = await ev(o.page, () => ({ tiles: document.querySelectorAll('.nvr-sec .nvr-camtile').length,
            strip: document.querySelectorAll('.nvr-sec .nvr-strip__item').length,
            meta: ((document.querySelector('.nvr-sec__meta') || {}).textContent || '').trim() }));
          await o.page.locator('.nvr-sec .nvr-home__link').click();
          r.security[device].link = await until(o.page, () => location.pathname === '/nvr');
        } finally {
          await o.close();
        }
      }
      {
        const o = await open('phone', style, '/room/living_room', { customization: { ...NVR, nvrCameraRooms: { 1: 'living_room', 4: 'living_room' } } });
        try {
          await until(o.page, () => document.querySelectorAll('.nvr-room-cams .nvr-camtile').length === 2);
          r.room = await ev(o.page, () => [...document.querySelectorAll('.nvr-room-cams .nvr-camtile')].map((t) => t.getAttribute('aria-label')));
        } finally {
          await o.close();
        }
      }
      // J8: the setup — fields, token or account (Glas: the segment, arrows move the focus only), the test's answers
      {
        const o = await open('phone', style, '/nvr', { customization: NO_NVR });
        const { page, log } = o;
        try {
          await until(page, () => !!document.querySelector('.nvr-setup__fields'));
          const s = {};
          const probe = async () => {
            await page.locator('.nvr-setup .nvr-setup__actions .btn--ghost').click();
            await until(page, () => {
              const p = document.querySelector('.nvr-setup__probe');
              return !!p && !document.querySelector('.nvr-setup .nvr-spin');
            }, null, 12000);
            return ev(page, () => {
              const p = document.querySelector('.nvr-setup__probe');
              return p ? `${p.className.replace(/^.*--/, '')}: ${p.textContent.trim()}` : null;
            });
          };
          s.fields = await ev(page, () => ({ url: !!document.querySelector('.nvr-setup input[type="url"]'),
            modes: document.querySelectorAll('.g-seg--nvr-auth [role="radio"]').length,
            token: !!document.querySelector('.nvr-setup input[type="password"]') }));
          await page.locator('.nvr-setup input[type="url"]').fill(BASE);
          await page.locator('.nvr-setup input[type="password"]').fill('demo');
          s.ok = await probe();
          log.set('fail', 401);
          s.unauthorized = await probe();
          log.set('fail', 'unreachable');
          s.unreachable = await probe();
          log.set('fail', null);
          await page.locator('.g-seg--nvr-auth [role="radio"]').first().focus();
          await page.keyboard.press('ArrowRight');
          s.manual = await ev(page, () => ({ focus: document.activeElement.textContent.trim(),
            account: !!document.querySelector('.nvr-setup input[autocomplete="username"]') }));
          await page.keyboard.press('Space');
          await until(page, () => !!document.querySelector('.nvr-setup input[autocomplete="username"]'));
          await page.locator('.nvr-setup input[autocomplete="username"]').fill('admin');
          await page.locator('.nvr-setup input[autocomplete="current-password"]').fill('secret');
          for (const status of [401, 403, 404, 429]) {
            log.set('exchange', status);
            s['login' + status] = await probe();
          }
          log.set('exchange', 'ok');
          await page.locator('.nvr-setup .nvr-setup__actions .btn--primary').click();
          s.saved = await until(page, () => !!document.querySelector('.nvr-layout'), null, 10000);
          s.stored = await ev(page, () => {
            const c = JSON.parse(localStorage.getItem('hapulse:settings')).state.customization;
            return [c.scryptedUrl, c.scryptedToken];
          });
          r.setup = s;
        } finally {
          await o.close();
        }
      }
      // J12: refused (401) with "Erneut versuchen", unreachable, loading
      {
        const o = await open('phone', style, '/nvr', { sentinel: { fail: 401 } });
        try {
          await until(o.page, () => !!document.querySelector('.page > [role="alert"]'));
          const text = await ev(o.page, () => document.querySelector('.page > [role="alert"]').textContent.trim().replace(/\s+/g, ' '));
          o.log.set('fail', null);
          await o.page.getByRole('button', { name: DE['nvr.error.retry'] }).click();
          r.error = { text, retried: await until(o.page, () => !!document.querySelector('.nvr-layout')) };
        } finally {
          await o.close();
        }
        const u = await open('phone', style, '/nvr', { sentinel: { fail: 'unreachable' } });
        try {
          await until(u.page, () => !!document.querySelector('.page > [role="alert"]'));
          r.error.unreachable = await ev(u.page, () => document.querySelector('.page > [role="alert"]').textContent.includes('erreichbar'));
        } finally {
          await u.close();
        }
        const l = await open('phone', style, '/nvr', { sentinel: { delay: 2500 } });
        try {
          r.error.loading = await ev(l.page, () => ((document.querySelector('.nvr-waits > [role="status"]') || {}).textContent || '').trim());
          r.error.loaded = await until(l.page, () => !!document.querySelector('.nvr-layout'));
        } finally {
          await l.close();
        }
      }
      // J11: the hint in a camera's detail (Sentinel is the source) leads to the NVR
      {
        const o = await open('desktop', style, '/');
        try {
          await ev(o.page, () => window.__hapulseDemo.openDetail('camera.hallway'));
          const shown = await until(o.page, () => !!document.querySelector('.nvr-camhint'));
          const text = await ev(o.page, () => (document.querySelector('.nvr-camhint__text') || {}).textContent || null);
          await o.page.locator('.nvr-camhint .btn').click();
          r.hint = { shown, text, nav: await until(o.page, () => location.pathname === '/nvr') };
        } finally {
          await o.close();
        }
      }
      return r;
    };
    await block('nvrPages', async () => {
      const glas = await pagesRun();
      const bad = [];
      const want = (cond, what) => {
        if (!cond) bad.push(what);
      };
      const j = JSON.stringify;
      for (const [style, r] of [['glas', glas]]) {
        const ov = r.overview;
        want(Object.values(r.routes).every(Boolean), `${style} routes ${j(r.routes)}`);
        want(same(ov.tiles.map((t) => [t.name, t.badge, t.dot]), [['Einfahrt', null, 'rec'], ['Garage', null, 'rec'],
          ['Carport', DE['nvr.cameras.offline'], 'off'], ['Hof', DE['nvr.cameras.stalled'], 'off']]), `${style} tiles ${j(ov.tiles)}`);
        want(ov.tiles[2].img === 'thumb' && ov.tiles[0].img === 'snapshot', `${style} tile pictures ${j(ov.tiles.map((t) => t.img))}`);
        want(ov.strip.n === EVENTS.length && ov.strip.days === ov.yesterday
          // (the package orders an event's classes by priority: compare them as sets)
          && same(ov.strip.labels.map((l) => l.split(', ').sort().join()), EVENTS.map((e) => e[2].map((c) => DE[`nvr.class.${c}`]).sort().join())),
        `${style} strip ${j(ov.strip)} (${ov.yesterday} yesterday)`);
        want(ov.bars === 24 && ov.meter, `${style} chart/storage ${j([ov.bars, ov.meter])}`);
        // Carport offline, Hof hanging (counts as online, named)
        want(ov.hero.state === `${DE['nvr.hero.offline.one'].replace('{count}', '1')} · ${DE['nvr.hero.stalled.one'].replace('{count}', '1')}`
          && ov.hero.problem && ov.hero.values.length === 4
          && ov.hero.values.every(Boolean)
          && ov.hero.look.grad === 'none' && ov.hero.look.badge === 56 && ov.hero.look.round
          && ov.hero.look.title === '22px 700' && ov.hero.look.red, `${style} hero ${j(ov.hero)}`);
        // the head: one "⋯" (its menu: nvrMenu)
        want(ov.actions.length === 0 && ov.menu && ov.menu.label === DE['glas.headerMenu.label'], `glas head ${j([ov.actions, ov.menu])}`);
        want(r.connection === BASE, `${style} connection window ${r.connection}`);
        want(r.rooms.rows && r.rooms.closed && same(r.rooms.values, ['', 'garage', '', '']) && same(r.rooms.stored, { 2: 'garage' }),
          `${style} rooms ${j(r.rooms)}`);
        want(r.trouble.shown && r.trouble.banner === DE['nvr.error.stale'] && r.trouble.danger && r.trouble.state === DE['nvr.hero.storageProblem'],
          `${style} stale/storage ${j(r.trouble)}`);
        want(Object.values(r.security).every((x) => x.tiles === 4 && x.strip === EVENTS.length && x.link), `${style} security ${j(r.security)}`);
        want(same(r.room, ['Einfahrt', 'Hof']), `${style} room ${j(r.room)}`);
        const s = r.setup;
        want(s.fields.url && s.fields.modes === 2 && s.fields.token, `${style} setup fields ${j(s.fields)}`);
        want(s.ok.startsWith('ok:') && s.unauthorized === `fail: ${DE['nvr.setup.testUnauthorized']}` && s.unreachable === `fail: ${DE['nvr.setup.testUnreachable']}`,
          `${style} setup test ${j([s.ok, s.unauthorized, s.unreachable])}`);
        want(s.login401 === `fail: ${DE['nvr.setup.loginFailed']}` && s.login403 === `fail: ${DE['nvr.setup.loginDisabled']}`
          && s.login404 === `fail: ${DE['nvr.setup.loginOld']}` && s.login429 === `fail: ${DE['nvr.setup.loginBusy']}`,
        `${style} setup login ${j([s.login401, s.login403, s.login404, s.login429])}`);
        want(s.saved && s.stored[1] === 'demo' && s.stored[0], `${style} setup save ${j([s.saved, s.stored])}`);
        want(s.manual && s.manual.focus === DE['nvr.setup.authLogin'] && !s.manual.account, `glas segment manual ${j(s.manual)}`);
        want(r.error.text.includes(DE['nvr.error.title']) && r.error.text.includes(DE['nvr.error.unauthorized']) && r.error.retried
          && r.error.unreachable && r.error.loading === DE['nvr.loading'] && r.error.loaded, `${style} error/loading ${j(r.error)}`);
        want(r.hint.shown && r.hint.text === DE['cameraSource.detail.hint'] && r.hint.nav, `${style} hint ${j(r.hint)}`);
      }
      // K105 in Glas: the head's "⋯" a filled circle 44 (E7 N2)
      const g = glas.overview;
      want(g.menu && same(g.menu.size, [44, 44]) && ['50%', '22px'].includes(g.menu.radius) && g.menu.fill > 0, 'glas head ' + j(g.menu));
      // the NVR card's tiles 26 and its events strip (pictures 16, the time 15/600), on the desktop as on the phone (F46)
      want(g.tiles.every((t) => t.radius === '26px') && g.strip.img === '16px' && same(g.strip.time, ['15px', '600']),
        'glas looks ' + j([g.tiles.map((t) => t.radius), g.strip.img, g.strip.time]));
      // F46: no "back" button at the start, "next" only on hover, a click scrolls and brings "back"
      const pd = g.paddles || {};
      want(same(pd.idle, [['next', '0']]) && same(pd.hover, [['next', '1']]) && pd.scrolled
        && (pd.after || []).some(([d]) => d === 'prev'), 'glas strip buttons ' + j(pd));
      out.nvrPages = { bad, glas: { overview: g, setup: glas.setup, security: glas.security } };
      out.nvrPagesOk = bad.length === 0;
    });

    // 3b. Glas: the head's actions behind one "⋯" (plan E7 N2). Phone: a glass circle 40 left of the avatar (12 apart, at
    //     its height), fixed; from 900 px a filled circle 44 at the end of the head row. The menu under it, its right
    //     edge on the circle's: "Sentinel öffnen" (a link to the plugin's entry, a new tab), "Räume", "Einrichtung"; keys, focus and
    //     closing as the avatar menu; it follows its circle when the page scrolls or the window changes, closes when
    //     the breakpoint changes; a window opened from it gives the focus back to the ⋯. A non-admin under managed
    //     settings has only the link: no menu, the circle is the link. Opaque glass: no blur with the menu open.
    const menuState = (page) => ev(page, () => {
      const q = (s) => document.querySelector(s);
      const cs = (el) => getComputedStyle(el);
      const box = (el) => {
        if (!el) return null;
        const b = __g.r(el);
        return { x: Math.round(b.x), y: Math.round(b.y), w: Math.round(b.w), h: Math.round(b.h), r: Math.round(b.right), b: Math.round(b.bottom) };
      };
      const btn = q('.nvr-actions .g-hmenu__btn');
      const glass = q('.nvr-actions .g-hmenu__glass');
      const menu = q('.g-hmenu__menu');
      const items = menu ? [...menu.querySelectorAll('.g-hmenu__item')] : [];
      const a = document.activeElement;
      return {
        btn: btn && { ...box(btn), tag: btn.tagName, pos: cs(btn).position, label: btn.getAttribute('aria-label'), title: btn.getAttribute('title'),
          popup: btn.getAttribute('aria-haspopup'), expanded: btn.getAttribute('aria-expanded'), href: btn.getAttribute('href'),
          target: btn.getAttribute('target'), radius: cs(btn).borderTopLeftRadius, fill: __n.rgba(cs(btn).backgroundColor)[3] },
        glass: box(glass),
        glassRoots: glass ? __g.badAncestors(glass) : null,
        avatar: box(q('.g-avatar__glass')),
        content: box(q('.nvr-layout')),
        dim: !!q('.g-hmenu__dim'),
        menu: menu && { ...box(menu), role: menu.getAttribute('role'), label: menu.getAttribute('aria-label'), pad: cs(menu).paddingTop,
          blur: cs(menu).backdropFilter, closing: menu.classList.contains('g-hmenu__menu--closing') },
        items: items.map((it) => ({ tag: it.tagName, role: it.getAttribute('role'), text: it.textContent.trim(), h: Math.round(__g.r(it).h),
          radius: cs(it).borderTopLeftRadius, href: it.getAttribute('href'), target: it.getAttribute('target'), rel: it.getAttribute('rel') })),
        focus: a === btn ? 'button' : items.indexOf(a),
        blurs: __g.anyBlur().length,
      };
    });
    const MENU_BTN = '.nvr-actions .g-hmenu__btn';
    const menuItem = (key) => `.g-hmenu__item:has-text("${DE[key]}")`;
    const overviewReady = (page) => until(page, () => document.querySelectorAll('.nvr-layout :is(.nvr-camtile, .nvr-gl__cam)').length === 4, null, 12000);
    const menuShown = async (page) => {
      const ok = await until(page, () => !!document.querySelector('.g-hmenu__menu:not(.g-hmenu__menu--closing)'));
      await settleAnimations(page);
      return ok;
    };
    const menuGone = (page) => until(page, () => !document.querySelector('.g-hmenu__menu'));
    const focusIndex = (page) => ev(page, () => [...document.querySelectorAll('.g-hmenu__item')].indexOf(document.activeElement));
    const focusOnMenuButton = (page) => ev(page, (s) => document.activeElement === document.querySelector(s), MENU_BTN);
    const MANAGED = { 'hapulse:global-meta': { state: { meta: { managed: true, rev: 1, activatedAt: '2026-10-02T18:00:00Z',
      activatedBy: { id: 'user_bob', name: 'Bob' }, updatedAt: '2026-10-09T07:30:00Z', updatedBy: { id: 'user_bob', name: 'Bob' },
      shareSecrets: false } }, version: 0 } };
    const menuRun = async () => {
      const r = {};
      // phone: a tap opens it, a tap beside it closes it, "Räume" opens the rooms window, the circle stays when scrolling
      {
        const o = await open('phone', 'glas', '/nvr');
        try {
          await overviewReady(o.page);
          await settleAnimations(o.page);
          const s = {};
          s.closed = await menuState(o.page);
          await o.page.locator(MENU_BTN).tap();
          s.shown = await menuShown(o.page);
          s.open = await menuState(o.page);
          await o.page.touchscreen.tap(30, 500);
          s.dimTap = await menuGone(o.page);
          await o.page.locator(MENU_BTN).tap();
          await menuShown(o.page);
          await o.page.locator(menuItem('glas.nvr.menu.rooms')).tap();
          s.rooms = await until(o.page, () => document.querySelectorAll('.nvr-camrooms__row').length === 4);
          s.roomsMenuGone = await menuGone(o.page);
          await settleAnimations(o.page);
          await o.page.keyboard.press('Escape');
          s.roomsBack = await until(o.page, (sel) => !document.querySelector('.nvr-camrooms') && document.activeElement === document.querySelector(sel),
            MENU_BTN);
          await ev(o.page, () => window.scrollTo({ top: 400, behavior: 'instant' }));
          await sleep(200);
          s.scrollY = await ev(o.page, () => Math.round(scrollY));
          s.scrolled = await menuState(o.page);
          r.phone = s;
        } finally {
          await o.close();
        }
      }
      // desktop: keys, Escape and Tab, the link, following the circle, the breakpoint, "Einrichtung"
      {
        const o = await open('desktop', 'glas', '/nvr');
        try {
          await overviewReady(o.page);
          await settleAnimations(o.page);
          const s = {};
          s.closed = await menuState(o.page);
          await o.page.locator(MENU_BTN).click();
          s.shown = await menuShown(o.page);
          s.open = await menuState(o.page);
          s.keys = [];
          for (const k of ['ArrowDown', 'End', 'Home', 'ArrowUp']) {
            await o.page.keyboard.press(k);
            s.keys.push(await focusIndex(o.page));
          }
          await o.page.keyboard.press('Escape');
          s.escape = { gone: await menuGone(o.page), focus: await focusOnMenuButton(o.page) };
          await o.page.keyboard.press('ArrowUp');
          await menuShown(o.page);
          s.arrowUp = await focusIndex(o.page);
          await o.page.keyboard.press('Tab');
          s.tab = { gone: await menuGone(o.page), focus: await focusOnMenuButton(o.page) };
          // the link opens Sentinel in a new tab
          await o.page.locator(MENU_BTN).click();
          await menuShown(o.page);
          const [tab] = await Promise.all([o.ctx.waitForEvent('page', { timeout: 5000 }), o.page.locator(menuItem('nvr.open')).click()]);
          await tab.waitForLoadState('domcontentloaded').catch(() => {});
          s.link = { url: tab.url(), gone: await menuGone(o.page), focus: await focusOnMenuButton(o.page) };
          await tab.close();
          // a smaller window, then scrolled: the menu stays under its circle
          await o.page.locator(MENU_BTN).click();
          await menuShown(o.page);
          await o.page.setViewportSize({ width: 1200, height: 600 });
          await sleep(200);
          s.resized = await menuState(o.page);
          await ev(o.page, () => window.scrollBy({ top: 120, behavior: 'instant' }));
          await sleep(200);
          s.scrollY = await ev(o.page, () => Math.round(scrollY));
          s.scrolled = await menuState(o.page);
          // the phone's breakpoint: another button, the menu closes
          await o.page.setViewportSize({ width: 800, height: 600 });
          s.breakpoint = await menuGone(o.page);
          await o.page.setViewportSize(DEVICES.desktop.viewport);
          await ev(o.page, () => window.scrollTo({ top: 0, behavior: 'instant' }));
          await sleep(300);
          await o.page.locator(MENU_BTN).click();
          await menuShown(o.page);
          await o.page.locator(menuItem('glas.nvr.menu.setup')).click();
          s.setup = await until(o.page, () => !!document.querySelector('[role="dialog"] .nvr-setup__fields'));
          await settleAnimations(o.page);
          await o.page.keyboard.press('Escape');
          s.setupBack = await until(o.page, (sel) => !document.querySelector('[role="dialog"] .nvr-setup__fields')
            && document.activeElement === document.querySelector(sel), MENU_BTN);
          r.desktop = s;
        } finally {
          await o.close();
        }
      }
      // a non-admin under managed settings: only the link
      for (const device of ['phone', 'desktop']) {
        const o = await open(device, 'glas', '/nvr', { storage: MANAGED });
        try {
          await ev(o.page, () => window.__hapulseDemo.admin(false));
          await overviewReady(o.page);
          await settleAnimations(o.page);
          r[`locked-${device}`] = await menuState(o.page);
        } finally {
          await o.close();
        }
      }
      // opaque glass: the open menu without blur
      for (const device of ['phone', 'desktop']) {
        const o = await open(device, 'glas', '/nvr', { strength: 'opaque' });
        try {
          await overviewReady(o.page);
          await o.page.locator(MENU_BTN).click();
          await menuShown(o.page);
          r[`opaque-${device}`] = await menuState(o.page);
        } finally {
          await o.close();
        }
      }
      return r;
    };
    await block('nvrMenu', async () => {
      const r = await menuRun();
      const bad = [];
      const want = (cond, what) => {
        if (!cond) bad.push(what);
      };
      const j = JSON.stringify;
      const label = DE['glas.headerMenu.label'];
      const texts = [DE['nvr.open'], DE['glas.nvr.menu.rooms'], DE['glas.nvr.menu.setup']];
      // the plugin's entry (the package's `entryUrl`: its public base)
      const href = BASE;
      /** The open menu: its items, under the circle `c` with its right edge on the circle's. */
      const menuOk = (s, c, what) => {
        const m = s.menu;
        want(m && m.role === 'menu' && m.label === label && !m.closing, `${what} menu ${j(m)}`);
        want(same(s.items.map((i) => i.text), texts) && s.items.every((i) => i.role === 'menuitem'), `${what} items ${j(s.items)}`);
        const link = s.items[0] || {};
        want(link.tag === 'A' && link.href === href && link.target === '_blank' && link.rel === 'noreferrer noopener', `${what} link ${j(link)}`);
        want(m && c && near(m.y, c.b + 8) && near(m.r, c.r), `${what} place ${j([m, c])}`);
        want(s.btn.expanded === 'true' && s.focus === 0, `${what} open ${j([s.btn.expanded, s.focus])}`);
      };
      // phone
      const p = r.phone;
      const pc = p.closed;
      want(pc.btn && pc.btn.tag === 'BUTTON' && pc.btn.pos === 'fixed' && pc.btn.label === label && pc.btn.popup === 'menu'
        && pc.btn.expanded === 'false' && !pc.btn.title && same([pc.btn.w, pc.btn.h], [44, 44]), 'phone button ' + j(pc.btn));
      want(pc.glass && same([pc.glass.w, pc.glass.h], [40, 40]) && pc.avatar && pc.glass.y === pc.avatar.y && pc.avatar.x - pc.glass.r === 12
        && same(pc.glassRoots, []), 'phone circle ' + j([pc.glass, pc.avatar, pc.glassRoots]));
      want(p.shown && p.open.dim, 'phone open ' + j([p.shown, p.open.dim]));
      if (p.open.menu) menuOk(p.open, p.open.glass, 'phone');
      want(p.open.items.every((i) => i.h === 48), 'phone rows ' + j(p.open.items.map((i) => i.h)));
      want(p.dimTap, 'phone: a tap beside the menu did not close it');
      want(p.rooms && p.roomsMenuGone && p.roomsBack, 'phone rooms ' + j([p.rooms, p.roomsMenuGone, p.roomsBack]));
      want(p.scrollY > 0 && p.scrolled.glass && p.scrolled.glass.y === pc.glass.y, `phone scrolled ${p.scrollY} ${j(p.scrolled.glass)}`);
      // desktop
      const d = r.desktop;
      const dc = d.closed;
      want(dc.btn && dc.btn.tag === 'BUTTON' && dc.btn.pos !== 'fixed' && !dc.glass && dc.btn.label === label && dc.btn.title === label
        && same([dc.btn.w, dc.btn.h], [44, 44]) && ['50%', '22px'].includes(dc.btn.radius) && dc.btn.fill > 0, 'desktop button ' + j(dc.btn));
      want(dc.content && near(dc.btn.r, dc.content.r), 'desktop: the circle ends with the content ' + j([dc.btn, dc.content]));
      want(d.shown && !d.open.dim && d.open.menu && d.open.menu.pad === '6px' && /blur/.test(d.open.menu.blur), 'desktop open ' + j(d.open.menu));
      if (d.open.menu) menuOk(d.open, d.open.btn, 'desktop');
      want(d.open.items.every((i) => i.h === 44 && i.radius === '14px'), 'desktop rows ' + j(d.open.items.map((i) => [i.h, i.radius])));
      want(same(d.keys, [1, 2, 0, 2]), 'desktop keys ' + j(d.keys));
      want(d.escape.gone && d.escape.focus && d.arrowUp === 2 && d.tab.gone && d.tab.focus, 'desktop keys close ' + j([d.escape, d.arrowUp, d.tab]));
      want(href && d.link.url === new URL(href).href && d.link.gone && d.link.focus, 'desktop link ' + j([d.link, href]));
      for (const k of ['resized', 'scrolled']) {
        const s = d[k];
        want(s.menu && !s.menu.closing && near(s.menu.y, s.btn.b + 8) && near(s.menu.r, s.btn.r), `desktop ${k} ${j([s.menu, s.btn])}`);
      }
      want(d.scrollY > 0 && d.scrolled.btn.y < d.resized.btn.y, `desktop: the page did not scroll ${d.scrollY}`);
      want(d.breakpoint, 'desktop: the menu stayed open over the breakpoint');
      want(d.setup && d.setupBack, 'desktop setup ' + j([d.setup, d.setupBack]));
      // locked: the circle is the link
      for (const device of ['phone', 'desktop']) {
        const s = r[`locked-${device}`];
        want(s.btn && s.btn.tag === 'A' && !s.btn.popup && s.btn.label === DE['nvr.open'] && s.btn.href === href && s.btn.target === '_blank'
          && same([s.btn.w, s.btn.h], [44, 44]) && (device === 'phone' ? !!s.glass : !s.glass), `locked ${device} ${j(s.btn)}`);
      }
      // opaque: no blur with the menu open
      for (const device of ['phone', 'desktop']) {
        const s = r[`opaque-${device}`];
        want(s.menu && s.blurs === 0, `opaque ${device} ${j([!!s.menu, s.blurs])}`);
      }
      out.nvrMenu = { bad, phone: { closed: pc, open: p.open }, desktop: { closed: dc, open: d.open }, locked: r['locked-desktop'] };
      out.nvrMenuOk = bad.length === 0;
    });

    // 4. Reduced motion: no sliding lens on the camera page (the chosen tab's fill fades over in 200 ms), the recording
    //    dot of the tiles stands still (control: it pulses without)
    await block('nvrReducedMotion', async () => {
      const o = await open('phone', 'glas', '/nvr/1', { reduce: true });
      let res;
      try {
        await camReady(o.page, 'live');
        const lens = await ev(o.page, () => getComputedStyle(document.querySelector('.nvr-tabs'), '::before').display);
        await o.page.locator('.nvr-tabs button').nth(1).click();
        let anims = [];
        for (let i = 0; i < 10 && !anims.length; i++) {
          anims = await ev(o.page, () => __g.anims('.nvr-tabs button').filter((a) => a.ms > 1));
          if (!anims.length) await sleep(15);
        }
        await sleep(300);
        const fill = await ev(o.page, () => __n.rgba(getComputedStyle(document.querySelector('.nvr-tabs .nvr-tabs__tab--active')).backgroundColor)[3]);
        res = { lens, anims, fill };
      } finally {
        await o.close();
      }
      const dot = async (reduce) => {
        const p = await open('phone', 'glas', '/nvr', { reduce });
        try {
          // the overview's tiles are the NVR card's (`.nvr-gl-page`): a recording camera's dot in its capsule
          const sel = '.nvr-layout .nvr-gl__cam[data-state="ok"] .nvr-gl__dot';
          await until(p.page, (s) => !!document.querySelector(s), sel);
          return await ev(p.page, (s) => getComputedStyle(document.querySelector(s)).animationName, sel);
        } finally {
          await p.close();
        }
      };
      res.dot = { reduce: await dot(true), normal: await dot(false) };
      out.nvrReducedMotion = res;
      out.nvrReducedMotionOk = res.lens === 'none' && res.anims.length > 0 && res.anims.every((a) => a.ms === 200) && res.fill > 0.1
        && res.dot.reduce === 'none' && res.dot.normal !== 'none';
    });

    // 5. Forced colours: the floating parts of the camera page keep an edge, the playhead stays drawn, the lens is a
    //    ring; the date window's chosen day keeps a ring; the overview's tiles and its head's "⋯" keep an edge; every
    //    status dot (live, offline, hanging, the storage note, the home card) is drawn in CanvasText, the hero's
    //    retention warning in Highlight
    await block('nvrForcedColors', async () => {
      const res = {};
      /** The dots under `sel` with their state and fill, and the value of CanvasText (from a probe). */
      const dots = (page, sel) => ev(page, (s) => {
        const probe = document.createElement('span');
        probe.style.cssText = 'position:absolute;forced-color-adjust:none;color:CanvasText';
        document.body.append(probe);
        const ink = getComputedStyle(probe).color;
        probe.remove();
        const state = (d) => {
          if (d.matches('.nvr-note')) return 'warn';
          const cam = d.closest('[data-state]');
          if (cam) return cam.getAttribute('data-state');
          if (!d.classList.contains('nvr-camtile__dot--off')) return 'ok';
          return d.closest('.nvr-camtile').querySelector(':scope > .nvr-camtile__offline > .lucide-video-off') ? 'stalled' : 'offline';
        };
        // a warning dot is the ::before of its note
        const fill = (d) => getComputedStyle(d, d.matches('.nvr-note') ? '::before' : null).backgroundColor;
        return { ink, dots: [...document.querySelectorAll(s)].map((d) => ({ state: state(d), fill: fill(d) })) };
      }, sel);
      const allInk = (r, want) => want.every((st) => r.dots.some((d) => d.state === st)) && r.dots.every((d) => d.fill === r.ink);
      const o = await open('phone', 'glas', '/nvr/1', { forced: true });
      try {
        await camReady(o.page, 'live');
        res.cam = await ev(o.page, () => {
          const q = (s) => document.querySelector(s);
          const bw = (s) => (q(s) ? getComputedStyle(q(s)).borderTopWidth : null);
          return { pill: bw('.nvr-pill-ctl'), tabs: bw('.nvr-tabs'), chip: bw('.nvr-datechip'), back: bw('.nvr-cam__head .nvr-iconbtn'),
            tool: bw('.nvr-vtl .tool'), lens: getComputedStyle(q('.nvr-tabs'), '::before').borderTopWidth,
            playhead: __n.rgba(getComputedStyle(q('.nvr-vtl .vcenter')).backgroundColor)[3] };
        });
        await o.page.locator('.nvr-datechip__lbl').click();
        await until(o.page, () => !!document.querySelector('.nvr-dt__d--sel'));
        res.day = await ev(o.page, () => getComputedStyle(document.querySelector('.nvr-dt__d--sel')).borderTopWidth);
      } finally {
        await o.close();
      }
      // a retention target out of reach (60 days, about 49 fit): the hero's warning and the storage note's dot
      const ov = await open('desktop', 'glas', '/nvr', { forced: true, sentinel: { stats: { retentionDays: 60 } } });
      try {
        await until(ov.page, () => document.querySelectorAll('.nvr-layout .nvr-gl__cam').length === 4);
        res.overview = await ev(ov.page, () => [...document.querySelectorAll('.nvr-layout .nvr-gl__cam, .nvr-actions .g-hmenu__btn')]
          .map((t) => getComputedStyle(t).borderTopWidth));
        res.overviewDots = await dots(ov.page, '.nvr-layout :is(.nvr-gl__dot, .nvr-note--warn)');
        // the hero's retention out of reach: a tafel cell, its symbol and value in Highlight (tafel.css)
        res.heroWarn = await ev(ov.page, () => {
          const probe = document.createElement('span');
          probe.style.cssText = 'position:absolute;forced-color-adjust:none;color:Highlight';
          document.body.append(probe);
          const ink = getComputedStyle(probe).color;
          probe.remove();
          const c = document.querySelector('.nvr-overview .nvr-tafel .nvr-tafel__cell[data-tone="warn"]');
          return !!c && [c.querySelector('.nvr-tafel__label > svg'), c.querySelector('.nvr-tafel__value')].every((e) => getComputedStyle(e).color === ink);
        });
      } finally {
        await ov.close();
      }
      const home = await open('desktop', 'glas', '/', { forced: true });
      try {
        await until(home.page, () => document.querySelectorAll('.nvr-gl__cam .nvr-gl__dot').length === 4);
        res.homeDots = await dots(home.page, '.nvr-gl__cam .nvr-gl__dot');
      } finally {
        await home.close();
      }
      out.nvrForcedColors = res;
      out.nvrForcedColorsOk = ['pill', 'tabs', 'chip', 'back', 'tool'].every((k) => res.cam[k] === '1px') && res.cam.lens === '2px'
        && res.cam.playhead === 1 && res.day === '2px' && res.overview.length === 5 && res.overview.every((w) => w === '1px')
        && allInk(res.overviewDots, ['warn', 'ok', 'offline', 'stalled']) && res.heroWarn && allInk(res.homeDots, ['ok', 'offline', 'stalled']);
    });

    // 6. Opaque glass ("Deckend"; more contrast alike): no backdrop-filter on the camera page and the overview, the
    //    capsule over the picture solid, the date chip without the glass gradient
    await block('nvrOpaque', async () => {
      const res = {};
      for (const [key, device, extra] of [['phone', 'phone', { strength: 'opaque' }], ['desktop', 'desktop', { strength: 'opaque' }],
        ['contrast', 'phone', { contrast: true }]]) {
        const o = await open(device, 'glas', '/nvr/1', extra);
        try {
          await camReady(o.page, 'live');
          res[key] = await ev(o.page, () => ({ glass: document.documentElement.getAttribute('data-glass'), blur: __g.anyBlur(),
            capsule: __n.rgba(getComputedStyle(document.querySelector('.nvr-pill-ctl')).backgroundColor)[3],
            chip: getComputedStyle(document.querySelector('.nvr-datechip')).backgroundImage }));
          await go(o.page, '/nvr');
          await until(o.page, () => !!document.querySelector('.nvr-layout'));
          res[key].overview = await ev(o.page, () => __g.anyBlur());
        } finally {
          await o.close();
        }
      }
      out.nvrOpaque = res;
      out.nvrOpaqueOk = Object.values(res).every((x) => x.glass === 'opaque' && x.blur.length === 0 && x.overview.length === 0
        && x.capsule > 0.5 && x.chip === 'none');
    });

    // 7. Clip mode as in the app (@sentinel-nvr/web 0.25.0), in German and in English (the 12-hour clock: the widest
    //    times), on the phone, the upright tablet and in the desktop column: the bar stands above the timeline (radius
    //    26), its edges are two fields side by side of at least 52 and no time is cut, the buttons capsules 48. The clip
    //    begins at the picture with its end on the line, pulling the timeline gives it a length, a tap on "Von" puts the
    //    start there.
    const measureClip = () => {
      const q = (s) => document.querySelector(s);
      const all = (s) => [...document.querySelectorAll(s)];
      const r = (el) => el.getBoundingClientRect();
      const cut = (el) => el.scrollWidth > el.clientWidth + 1;
      const bar = q('.nvr-clipbar');
      return {
        chips: all('.nvr-clipbar .nvr-clipchip').map((c) => ({ text: c.querySelector('.nvr-clipchip__v').textContent, top: Math.round(r(c).top),
          h: Math.round(r(c).height), cut: cut(c) || [...c.children].some(cut), active: c.classList.contains('nvr-clipchip--active') })),
        bar: { radius: getComputedStyle(bar).borderTopLeftRadius, overTimeline: Math.round(r(q('.nvr-vtl')).top - r(bar).bottom) },
        btns: all('.nvr-clipbar__actions .nvr-btn').map((b) => [Math.round(r(b).height), getComputedStyle(b).borderTopLeftRadius, Math.round(r(b).top), cut(b)]),
        note: q('.nvr-clipbar__note').textContent, create: !q('.nvr-clipbar .nvr-btn--primary').disabled,
        tabs: !!q('.nvr-tabs') || !!q('.nvr-filters'), date: !!q('.nvr-datechip'),
        // px between the end's edge and the line, and the ruler's times that stick out of the timeline
        off: q('.vclip') ? Math.round(10 * (r(q('.vclip')).top - (r(q('.vcenter')).top + r(q('.vcenter')).height / 2))) / 10 : null,
        axisCut: all('.vaxis').filter((a) => r(a).left < r(q('.vtl-scroll')).left - 0.5).map((a) => a.textContent),
      };
    };
    /** bars of neighbouring events that touch (px between them), at one scale */
    const measureBars = () => {
      const b = [...document.querySelectorAll('.vev')].map((e) => e.getBoundingClientRect()).sort((x, y) => x.top - y.top);
      return { bars: b.length, touch: b.slice(1).map((x, i) => Math.round(10 * (x.top - b[i].bottom)) / 10).filter((d) => d < 2.9) };
    };
    await block('nvrClip', async () => {
      const res = {};
      const bad = [];
      for (const device of ['phone', 'ipadUpright', 'desktop']) {
        for (const lang of ['de', 'en']) {
          const key = `${device}-${lang}`;
          const T = lang === 'de' ? DE : textsOf(lang);
          const r = recording();
          const o = await open(device, 'glas', r.path, { sentinel: { now: r.now }, lang });
          try {
            await camReady(o.page, 'rec');
            await o.page.locator(`[aria-label="${T['nvr.clip.download']}"]`).filter({ visible: true }).first().click();
            await until(o.page, () => !!document.querySelector('.nvr-clipbar'));
            await settleAnimations(o.page);
            const m = await ev(o.page, measureClip);
            const b = [];
            if (!(m.chips.length === 2 && m.chips[0].top === m.chips[1].top && m.chips.every((c) => c.h >= 52))) b.push('fields ' + JSON.stringify(m.chips));
            if (m.chips.some((c) => c.cut)) b.push('time cut ' + JSON.stringify(m.chips));
            if (lang === 'en' && !m.chips.every((c) => /\b[AP]M\b/.test(c.text))) b.push('not the 12-hour clock ' + JSON.stringify(m.chips.map((c) => c.text)));
            if (!(m.bar.radius === '26px' && m.bar.overTimeline >= 0 && m.bar.overTimeline <= 12)) b.push('bar ' + JSON.stringify(m.bar));
            if (!(m.btns.length === 2 && m.btns.every(([h, rad, top, c]) => h === 48 && rad === '24px' && top === m.btns[0][2] && !c))) b.push('buttons ' + JSON.stringify(m.btns));
            if (m.tabs || m.date !== (device === 'ipadUpright')) b.push('around it ' + JSON.stringify([m.tabs, m.date]));
            // begun: the end is on the line, no length yet
            if (!(m.chips[0].text === m.chips[1].text && !m.chips[0].active && m.chips[1].active && !m.create && m.note === T['nvr.clip.pullEnd'])) {
              b.push('begun ' + JSON.stringify(m));
            }
            if (!(Math.abs(m.off) <= 1.5)) b.push(`the end is ${m.off} px beside the line`);
            if (m.axisCut.length) b.push('ruler cut ' + JSON.stringify(m.axisCut));
            // pulled: the end moves with the line, the start stays
            await o.page.locator('.nvr-vtl').hover();
            await o.page.mouse.wheel(0, -120);
            await until(o.page, () => !document.querySelector('.nvr-clipbar .nvr-btn--primary').disabled);
            const pulled = await ev(o.page, measureClip);
            if (!(pulled.create && pulled.chips[0].text === m.chips[0].text && pulled.chips[1].text !== m.chips[1].text)) b.push('pulled ' + JSON.stringify(pulled));
            // "Von" goes onto the line and says how, a second tap leaves it there
            for (let i = 0; i < 2; i++) await o.page.locator('.nvr-clipchip').first().click();
            await settleAnimations(o.page);
            const from = await ev(o.page, measureClip);
            if (!(from.chips[0].active && !from.chips[1].active && from.note.includes(T['nvr.clip.edgeHint']))) b.push('start ' + JSON.stringify(from));
            // from the finest scale to three days on the screen: bars never touch, no time of the ruler sticks out
            const zoom = [];
            for (let i = 0; i < 16; i++) {
              const z = { ...(await ev(o.page, measureBars)), cut: (await ev(o.page, measureClip)).axisCut };
              zoom.push(z.bars);
              if (z.touch.length || z.cut.length) b.push(`zoom ${i} ` + JSON.stringify(z));
              await o.page.locator('.vtl-zoom button').last().evaluate((el) => el.click());
              await o.page.waitForTimeout(60);
            }
            if (!(Math.max(...zoom) >= 3)) b.push('no bars seen ' + JSON.stringify(zoom));
            res[key] = { bad: b, chips: m.chips.map((c) => c.text), pulled: pulled.note, bar: m.bar, off: m.off, zoom };
            bad.push(...b.map((x) => `${key}: ${x}`));
          } finally {
            await o.close();
          }
        }
      }
      out.nvrClip = { bad, detail: res };
      out.nvrClipOk = bad.length === 0 && Object.keys(res).length === 6;
    });

    return done();
  }

  return { scenes, mockSentinel, sentinelData, media, haveMedia, shareMedia, NVR, BASE, liveShown, recordingShown, tab, nvrChecks };
};
