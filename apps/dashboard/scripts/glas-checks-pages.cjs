// [fork] glas-checks-pages.cjs — the other pages of Glas stage 5 for glas-shots.cjs (docs/glas/PLAN-ETAPPE-5.md §3):
// `checks --part pages`. glas-shots.cjs loads this file with its helpers; it is not run on its own.
//
// The checks run in real time and change the demo like the overview checks (glas-checks-home.cjs). Blocks so far:
// pagesSwitches (K91), pagesControls (K93), pagesFields (K94), pagesScrub, pagesTitles, pagesCardTitles and pagesFrame
// (K89, K90, K85), pagesEdit (K96), pagesSegments (K92), pagesKeep and pagesEmpty (§3.1), pagesMenus (K97: chip windows, More and
// rooms menus, "Klima alle" / "Rollläden alle"), pagesSettingsSplit (GLAS-DESIGN §7.35). Service calls the demo does not apply (the pool's mode, threshold,
// schedule, restart) are read from the demo's call log (`__hapulseDemo.calls()`), the statistics requests of the
// energy from its counter (`__hapulseDemo.energyLoads()`).

module.exports = function pages(h) {
  const { DE, DEVICES, ABORTED, settleAnimations, seedScript, run } = h;
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  // the energy checks' date (as `shoot`: 2026-10-06 12:30 Berlin): the demo's figures depend on the hour
  const ENERGY_AT = Date.parse('2026-10-06T10:30:00Z');

  /**
   * The list switches drawn as the iOS switch (K91), where the demo shows them. `box` is the control a tap
   * and Space reach (the label or the button), `capsule` the drawn track (null = the box itself), `knob` its knob
   * (null = the capsule's ::after), `state` reads on/off. `open` brings the switch on screen.
   */
  const KINDS = {
    automation: {
      path: '/automations', box: '.auto-row-toggle', capsule: '.auto-row-toggle__track', knob: '.auto-row-toggle__knob',
    },
    poolSchedule: {
      path: '/pool', open: (page) => click(page, '.pool-card__link'), box: '.pool-schedule .pool-switch', capsule: '.pool-switch__track', knob: '.pool-switch__thumb',
    },
    settings: {
      path: '/settings/appearance', box: `.admin-toggle[aria-label="${DE['glas.reduceTransparency.label']}"]`, capsule: null,
      knob: '.admin-toggle__thumb',
    },
    lights: {
      path: '/', open: (page) => click(page, '.summary-chip[data-chip="lights"]'),
      box: '.lights-modal__toggle', capsule: '.lights-modal__toggle-track', knob: null,
    },
    device: {
      path: '/devices', open: openDeviceWithSwitch, box: '.device-toggle', capsule: null, knob: '.device-toggle__knob',
    },
  };

  /** Click the first visible match (scrolled into view), then let it settle. */
  async function click(page, sel) {
    const el = page.locator(sel).filter({ visible: true }).first();
    if (!(await el.count())) throw new Error('not visible: ' + sel);
    await el.click();
    await sleep(80);
    await settleAnimations(page);
  }

  /** The devices page: a device whose window has switch rows. */
  function openDeviceWithSwitch(page) {
    return click(page, '.devices-list .g-sys-row:has-text("Living Room Lights")');
  }

  async function pagesChecks(browser, url, out, opts = {}) {
    const pageErrors = [];
    const ran = [];
    // --only names blocks (`pagesKeep`) or parts of one (`pagesKeep:devices`, the parts of a block with several pages):
    // after a fix only the affected checks run (plan §3)
    const onlyBlocks = (opts.only || []).map((o) => o.split(':')[0]);
    const onlyParts = (name) => (opts.only || []).filter((o) => o.startsWith(`${name}:`)).map((o) => o.slice(name.length + 1));
    const block = async (name, fn) => {
      if (onlyBlocks.length && !onlyBlocks.includes(name)) return;
      ran.push(name);
      try {
        await fn();
      } catch (e) {
        // WebKit has no CDP (Etappe 7, K112): a block that needs it is skipped and listed, never counted as green
        if (/CDP session is only available in Chromium/.test(String(e && e.message))) {
          ran.splice(ran.indexOf(name), 1);
          (out.skippedNoCdp = out.skippedNoCdp || []).push(name);
          return;
        }
        out[name + 'Error'] = String(e && e.message).split('\n')[0].slice(0, 300);
        out[name + 'Ok'] = false;
      }
    };
    const ev = (page, fn, a) => page.evaluate(fn, a);

    /** A real-time document of the demo. */
    const open = async (device, style, p, extra = {}) => {
      const ctx = await browser.newContext({
        ...DEVICES[device], ...(extra.viewport ? { viewport: extra.viewport } : {}), locale: 'de-DE',
        timezoneId: 'Europe/Berlin', colorScheme: extra.mode || 'light', reducedMotion: 'no-preference',
      });
      await ctx.route((u) => !/^https?:\/\/(127\.0\.0\.1|localhost)(:\d+)?\//.test(u.href), (r) => r.abort());
      await ctx.addInitScript(seedScript({ demo: true, mode: extra.mode || 'light', style, strength: 'clear', customization: extra.customization,
        state: extra.state, storage: extra.storage }));
      // a fixed date (timers keep running): the demo's energy figures depend on the hour, two documents must agree
      if (extra.fixedTime) await ctx.clock.setFixedTime(extra.fixedTime);
      const page = await ctx.newPage();
      const errors = [];
      page.on('pageerror', (e) => errors.push('exc: ' + String(e.message).slice(0, 200)));
      page.on('console', (m) => { if (m.type() === 'error' && !ABORTED.test(m.text())) errors.push('console: ' + m.text().slice(0, 200)); });
      await page.goto(url + p, { waitUntil: 'load' });
      await page.waitForFunction(() => document.querySelector('#root > *') && window.__hapulseDemo, null, { timeout: 15000 });
      await page.waitForLoadState('networkidle');
      await sleep(600);
      await settleAnimations(page);
      const close = async () => {
        if (errors.length) pageErrors.push({ device, style, path: p, errors: errors.slice(0, 3) });
        await ctx.close();
      };
      return { ctx, page, close };
    };

    /** The admin management as active (its meta in localStorage): the settings show this device's light/dark and the
     *  management's rows. The demo user is an admin, so nothing is locked. */
    const SETTINGS_MANAGED = { 'hapulse:global-meta': { state: { meta: { managed: true, rev: 3, activatedAt: '2026-10-02T18:00:00Z',
      activatedBy: { id: 'user_alice', name: 'Alice' }, updatedAt: '2026-10-09T07:30:00Z', updatedBy: { id: 'user_alice', name: 'Alice' },
      shareSecrets: true } }, version: 0 } };

    // ---- K91: every list switch is the iOS switch — 51 × 31, iOS green / grey, knob 27 white at 2 / 22, hit area
    //      64 × 44 (a point 5 px outside the capsule still reaches the control), click, Space and a tap on the edge of
    //      the hit area switch. The pill of a switch card (detail) lets the tap through to the card. Glas only. ----
    await block('pagesSwitches', async () => {
      const res = {};
      for (const [device, mode] of [['desktop', 'light'], ['phone', 'dark']]) {
        for (const [kind, k] of Object.entries(KINDS)) {
          const { page, close } = await open(device, 'glas', k.path, { mode });
          try {
            if (k.open) await k.open(page);
            const box = page.locator(k.box).filter({ visible: true }).first();
            if (!(await box.count())) throw new Error('not visible: ' + k.box);
            await box.evaluate((el) => el.scrollIntoView({ block: 'center', behavior: 'instant' }));
            await settleAnimations(page);
            const look = () => ev(page, ([sel, capSel, knobSel]) => {
              const boxEl = [...document.querySelectorAll(sel)].find((e) => e.getClientRects().length);
              const cap = capSel ? boxEl.querySelector(capSel) : boxEl;
              const knob = knobSel ? boxEl.querySelector(knobSel) : null;
              const kcs = knob ? getComputedStyle(knob) : getComputedStyle(cap, '::after');
              const input = boxEl.querySelector('input');
              const on = input ? input.checked : boxEl.getAttribute('aria-checked') === 'true';
              const c = cap.getBoundingClientRect();
              const kx = knob ? knob.getBoundingClientRect().left - c.left
                : parseFloat(kcs.left) + (new DOMMatrixReadOnly(kcs.transform === 'none' ? undefined : kcs.transform).m41 || 0);
              const tok = (name) => {
                const d = document.createElement('div');
                d.style.background = `var(${name})`;
                document.body.appendChild(d);
                const v = getComputedStyle(d).backgroundColor;
                d.remove();
                return v;
              };
              // a point 5 px outside each edge of the capsule still belongs to the control
              const owner = (x, y) => {
                const e = document.elementFromPoint(x, y);
                return !!e && e.closest(sel) === boxEl;
              };
              const mx = c.left + c.width / 2;
              const my = c.top + c.height / 2;
              return {
                on, w: c.width, h: c.height, kx: Math.round(kx), kw: parseFloat(kcs.width), kbg: kcs.backgroundColor,
                bg: getComputedStyle(cap).backgroundColor, want: tok(on ? '--g-switch-on' : '--g-switch-off'),
                knobWhite: tok('--g-knob'),
                hit: { left: owner(c.left - 5, my), right: owner(c.right + 5, my), top: owner(mx, c.top - 5), bottom: owner(mx, c.bottom + 5) },
                edge: { x: c.right + 5, y: my }, mid: { x: mx, y: my },
              };
            }, [k.box, k.capsule, k.knob]);
            const settle = async (was) => {
              await page.waitForFunction(([sel, w]) => {
                const b = [...document.querySelectorAll(sel)].find((e) => e.getClientRects().length);
                const input = b && b.querySelector('input');
                return b && (input ? input.checked : b.getAttribute('aria-checked') === 'true') !== w;
              }, [k.box, was], { timeout: 3000 }).catch(() => {});
              await sleep(80);
              await settleAnimations(page);
            };
            const a = await look();
            // click in the middle
            await page.mouse.click(a.mid.x, a.mid.y);
            await settle(a.on);
            const b = await look();
            // Space on the control (the label's input or the button)
            await ev(page, (sel) => {
              const boxEl = [...document.querySelectorAll(sel)].find((e) => e.getClientRects().length);
              (boxEl.querySelector('input') || boxEl).focus();
            }, k.box);
            await page.keyboard.press('Space');
            await settle(b.on);
            const c = await look();
            // a tap 5 px beside the capsule
            await page.mouse.click(c.edge.x, c.edge.y);
            await settle(c.on);
            const d = await look();
            const shape = (s) => Math.abs(s.w - 51) < 0.6 && Math.abs(s.h - 31) < 0.6 && Math.abs(s.kw - 27) < 0.6
              && s.kx === (s.on ? 22 : 2) && s.kbg === s.knobWhite && s.bg === s.want;
            const ok = [a, b, c, d].every(shape) && Object.values(a.hit).every(Boolean)
              && b.on !== a.on && c.on !== b.on && d.on !== c.on;
            res[`${device}-${kind}`] = { ok, a: { on: a.on, w: a.w, h: a.h, kx: a.kx, bg: a.bg, hit: a.hit }, flips: [a.on, b.on, c.on, d.on], shapes: [a, b, c, d].map(shape) };
          } catch (e) {
            res[`${device}-${kind}`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }
        // the detail's control card: the pill is a picture of the card's state; a tap on it switches the card
        {
          const { page, close } = await open(device, 'glas', '/', { mode });
          try {
            await ev(page, () => window.__hapulseDemo.openDetail('switch.coffee_machine'));
            await sleep(300);
            await settleAnimations(page);
            const state = () => ev(page, () => window.__hapulseDemo.entity('switch.coffee_machine').state);
            const track = page.locator('.entity-detail__control .pill-toggle__track').filter({ visible: true }).first();
            const s0 = await state();
            const t = await track.boundingBox();
            await page.mouse.click(t.x + t.width / 2, t.y + t.height / 2);
            await page.waitForFunction((w) => window.__hapulseDemo.entity('switch.coffee_machine').state !== w, s0, { timeout: 3000 }).catch(() => {});
            const s1 = await state();
            await page.locator('.entity-detail__control .toggle-card').first().focus();
            await page.keyboard.press('Space');
            await page.waitForFunction((w) => window.__hapulseDemo.entity('switch.coffee_machine').state !== w, s1, { timeout: 3000 }).catch(() => {});
            const s2 = await state();
            const size = await track.boundingBox();
            res[`${device}-detailPill`] = { ok: s1 !== s0 && s2 !== s1 && Math.abs(size.width - 51) < 0.6, states: [s0, s1, s2] };
          } catch (e) {
            res[`${device}-detailPill`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }
      }
      out.pagesSwitches = res;
      out.pagesSwitchesOk = Object.values(res).every((r) => r.ok);
    });

    /** The detail of a device on a room page: the tile's context menu → "Details" (a tap switches some of them). */
    const openRoomDetail = async (page, id) => {
      if (await page.locator('.modal-panel').filter({ visible: true }).count()) {
        await page.keyboard.press('Escape');
        await page.waitForFunction(() => !document.querySelector('.modal-panel[role="dialog"]'), null, { timeout: 3000 });
        await settleAnimations(page);
      }
      const tile = page.locator(`.room-page .g-rtile[data-entity="${id}"]`);
      await tile.evaluate((e) => e.scrollIntoView({ block: 'center', behavior: 'instant' }));
      await sleep(100);
      await tile.click({ button: 'right' });
      await page.locator('.g-ctx__menu [role="menuitem"]', { hasText: DE['glas.context.details'] }).click();
      await page.waitForSelector('.modal-panel .entity-detail', { timeout: 3000 });
      await page.waitForFunction(() => !document.querySelector('.g-ctx'), null, { timeout: 3000 });
      await settleAnimations(page);
    };

    // ---- K93 building blocks: steppers round 44 in fill (the climate card's setpoint is a capsule 40 in fill with
    //      − / + 40 inside and a hit area of 44, §7.11, K97), choice pills 36 (chosen = accentSoft), sliders in Glas
    //      colours (track fill2, brightness yellow, volume label2), gradient knobs 24, play 44 / 56 (playing = blue).
    //      A click on +, on a pill and on play still does what it did. Glas only. ----
    await block('pagesControls', async () => {
      const res = {};
      const probe = (page) => ev(page, () => {
        const tok = (name) => {
          const d = document.createElement('div');
          d.style.background = `var(${name})`;
          document.body.appendChild(d);
          const v = getComputedStyle(d).backgroundColor;
          d.remove();
          return v;
        };
        const vis = (sel) => [...document.querySelectorAll(sel)].find((e) => e.getClientRects().length);
        const box = (e) => e && { w: Math.round(e.getBoundingClientRect().width * 10) / 10, h: Math.round(e.getBoundingClientRect().height * 10) / 10, bg: getComputedStyle(e).backgroundColor, r: getComputedStyle(e).borderRadius };
        const step = vis('.climate-card__step-btn');
        const capsule = vis('.climate-card__target-control');
        capsule?.scrollIntoView({ block: 'center', behavior: 'instant' });
        const cr = capsule && capsule.getBoundingClientRect();
        // 1 px outside the capsule, beside − : still the button (its hit area reaches 2 px beyond the visible 40)
        const hit = cr && document.elementFromPoint(cr.left - 1, cr.top + cr.height / 2)?.closest('.climate-card__step-btn');
        const pills = [...document.querySelectorAll('.climate-card__mode-pill')].filter((e) => e.getClientRects().length);
        const active = pills.find((e) => e.classList.contains('climate-card__mode-pill--active'));
        const fill = vis('.light-card__fill:not(.light-card__fill--temp)');
        const temp = vis('.light-card__fill--temp');
        const play = vis('.media-card__play-btn');
        const pool = vis('.pool-stepper');
        const poolBtn = vis('.pool-stepper__btn');
        const np = vis('.g-mus-bigplay');
        const dot = vis('.g-dots__dot');
        const line = vis('.g-mus-time .g-mus-line');
        return {
          fill: tok('--g-fill'), fill2: tok('--g-fill-2'), yellow: tok('--g-yellow'), blue: tok('--g-blue'),
          soft: tok('--g-accent-soft'),
          step: box(step), capsule: box(capsule), stepHit: !!hit && hit === capsule.firstElementChild,
          pills: pills.map((p) => box(p).h), active: box(active),
          light: fill && { fill: getComputedStyle(fill).backgroundColor, track: getComputedStyle(fill.parentElement).backgroundColor },
          tempKnob: temp && parseFloat(getComputedStyle(temp, '::after').width),
          play: play && { ...box(play), playing: !!play.closest('.card--active') },
          pool: box(pool), poolBtn: box(poolBtn),
          np: np && { ...box(np), playing: !!np.querySelector(':scope > .lucide-pause') },
          dots: dot && {
            n: document.querySelectorAll('.g-dots__dot').length,
            chosen: document.querySelectorAll('.g-dots__dot[aria-checked="true"]').length,
            size: `${dot.offsetWidth}x${dot.offsetHeight} ${getComputedStyle(dot).borderTopLeftRadius}`,
            hit: ['width', 'height'].map((k) => Math.round(parseFloat(getComputedStyle(dot, '::after')[k]))).join('x'),
          },
          prominent: tok('--g-prominent'),
          line: line && { h: line.offsetHeight, drawn: getComputedStyle(line).backgroundImage.startsWith('linear-gradient') },
        };
      });
      const round44 = (b) => b && Math.abs(b.w - 44) < 0.6 && Math.abs(b.h - 44) < 0.6 && b.r === '50%';
      for (const [device, mode] of [['desktop', 'light'], ['phone', 'dark']]) {
        // a room's tiles open their detail: climate stepper and pills, light sliders, media card play
        {
          const { page, close } = await open(device, 'glas', '/room/living_room', { mode });
          try {
            await openRoomDetail(page, 'climate.living_room');
            const a = await probe(page);
            const value = () => ev(page, () => [...document.querySelectorAll('.climate-card__target-value')].find((e) => e.getClientRects().length)?.textContent);
            const v0 = await value();
            await page.locator('.climate-card__step-btn').filter({ visible: true }).nth(1).click();
            await sleep(150);
            const v1 = await value();
            const other = page.locator('.climate-card__mode-pill:not(.climate-card__mode-pill--active)').filter({ visible: true }).first();
            const otherText = await other.textContent();
            await other.click();
            await sleep(200);
            const nowActive = await ev(page, () => [...document.querySelectorAll('.climate-card__mode-pill--active')].find((e) => e.getClientRects().length)?.textContent);
            await openRoomDetail(page, 'light.living_room_ceiling');
            const l = await probe(page);
            await openRoomDetail(page, 'media_player.living_room_tv');
            a.play = (await probe(page)).play;
            await page.locator('.media-card__play-btn').filter({ visible: true }).first().click();
            await sleep(400);
            await settleAnimations(page);
            const b = await probe(page);
            const playOk = (p) => p && Math.abs(p.w - 44) < 0.6 && p.bg === (p.playing ? a.blue : a.fill);
            const ok = a.capsule && Math.abs(a.capsule.h - 40) < 0.6 && a.capsule.r === '20px' && a.capsule.bg === a.fill
              && Math.abs(a.step.w - 40) < 0.6 && Math.abs(a.step.h - 40) < 0.6 && a.step.bg === 'rgba(0, 0, 0, 0)' && a.stepHit
              && v1 !== v0
              && a.pills.length > 1 && a.pills.every((h) => Math.abs(h - 36) < 0.6) && a.active && a.active.bg === a.soft
              && nowActive === otherText
              && l.tempKnob === 24
              && playOk(a.play) && playOk(b.play) && a.play.playing !== b.play.playing;
            res[`${device}-room`] = { ok, capsule: a.capsule, step: a.step, stepHit: a.stepHit, values: [v0, v1], pills: a.pills, active: a.active, mode: [otherText, nowActive], tempKnob: l.tempKnob, play: [a.play, b.play] };
          } catch (e) {
            res[`${device}-room`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }
        // pool page stepper, music Now Playing, the accent's dots in the settings
        for (const [name, p] of [['pool', '/pool'], ['music', '/music'], ['settings', '/settings/name']]) {
          const { page, close } = await open(device, 'glas', p, { mode });
          try {
            const a = await probe(page);
            let ok;
            if (name === 'pool') ok = round44(a.poolBtn) && a.pool.h === 44 && a.pool.r === '22px' && a.pool.bg === a.fill;
            else if (name === 'settings') ok = !!a.dots && a.dots.n === 8 && a.dots.chosen === 1 && a.dots.size === '30x30 50%' && a.dots.hit === '40x44';
            else {
              await page.locator('.g-mus-bigplay').filter({ visible: true }).first().click();
              await sleep(400);
              await settleAnimations(page);
              const b = await probe(page);
              const npOk = (n) => n && Math.abs(n.w - 68) < 0.6 && n.bg === a.prominent; // the page's one accented control
              ok = npOk(a.np) && npOk(b.np) && a.np.playing !== b.np.playing && !!a.line && a.line.h === 32 && a.line.drawn;
              res[`${device}-${name}-after`] = b.np;
            }
            res[`${device}-${name}`] = { ok, pool: a.pool, np: a.np, line: a.line, dots: a.dots };
          } catch (e) {
            res[`${device}-${name}`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }
      }
      out.pagesControls = res;
      out.pagesControlsOk = Object.entries(res).filter(([k]) => !k.endsWith('-after')).every(([, r]) => r.ok);
    });

    // ---- K94 fields: fill, 36 visible in a hit area of 44, text 17; a click 2 px inside the hit area but outside the
    //      visible field still focuses it, and typing still reaches it. Glas only. (The pool's time fields are those of
    //      the times page, components/schedule, checked in the pool block.) ----
    await block('pagesFields', async () => {
      const res = {};
      const FIELDS = [
        ['devices', '/devices', '.g-search__input', '.g-search', 44],
        ['automations', '/automations', '.g-search__input', '.g-search', 44], // a page's head row: a capsule as high as its hit area
        ['settings', '/settings/devices', '.g-search__input', '.g-search', 44],
        ['music', '/music', '.g-search__input', '.g-search', 44],
      ];
      for (const [device, mode] of [['desktop', 'light'], ['phone', 'dark']]) {
        for (const [name, p, input, bar, height = 36] of FIELDS) {
          const { page, close } = await open(device, 'glas', p, { mode });
          try {
            const field = page.locator(input).filter({ visible: true }).first();
            if (!(await field.count())) throw new Error('not visible: ' + input);
            await field.evaluate((el) => el.scrollIntoView({ block: 'center', behavior: 'instant' }));
            await settleAnimations(page);
            const a = await ev(page, ([sel, barSel]) => {
              const el = [...document.querySelectorAll(sel)].find((e) => e.getClientRects().length);
              const shown = barSel ? el.closest(barSel) : el;
              const cs = getComputedStyle(shown);
              const d = document.createElement('div');
              d.style.background = 'var(--g-fill)';
              document.body.appendChild(d);
              const fill = getComputedStyle(d).backgroundColor;
              d.style.background = 'var(--g-card)'; // the settings' devices, as in the app
              const card = getComputedStyle(d).backgroundColor;
              d.remove();
              const r = el.getBoundingClientRect();
              const s = shown.getBoundingClientRect();
              const visible = barSel ? s.height : r.height - parseFloat(cs.borderTopWidth) - parseFloat(cs.borderBottomWidth);
              return { hit: r.height, visible, top: Math.min(r.top, s.top), x: r.left + Math.min(40, r.width / 2), bg: cs.backgroundColor, fill, card, font: getComputedStyle(el).fontSize, visTop: barSel ? s.top : r.top + parseFloat(cs.borderTopWidth) };
            }, [input, bar]);
            // a click at the hit area's upper edge: 2 px above the visible field where that is lower
            await page.mouse.click(a.x, a.visTop + (height < 44 ? -2 : 2));
            await sleep(100);
            const focused = await ev(page, (sel) => document.activeElement && document.activeElement.matches(sel), input);
            await page.keyboard.type('ab');
            await sleep(100);
            const typed = await field.inputValue();
            const reached = typed.endsWith('ab');
            const ok = Math.abs(a.hit - 44) < 0.6 && Math.abs(a.visible - height) < 0.6 && (a.bg === a.fill || a.bg === a.card) && a.font === '17px' && focused && reached;
            res[`${device}-${name}`] = { ok, hit: a.hit, visible: a.visible, bg: a.bg, font: a.font, focused, typed };
          } catch (e) {
            res[`${device}-${name}`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }
      }
      out.pagesFields = res;
      out.pagesFieldsOk = Object.values(res).every((r) => r.ok);
    });

    // ---- The value under the finger or the mouse on the energy page's charts (components/glas/ChartScrub.tsx): a mouse
    //      shows it by hovering, a finger by drawing sideways, a tap or a vertical move doesn't; it stays inside the
    //      chart, the other bars fade, and it goes when the pointer leaves. ----
    await block('pagesScrub', async () => {
      const res = {};
      const CHARTS = [['bars', '.en-card--usage .en-chart__plot'], ['curve', '.energy-page .en-bat__chart']];
      const state = (page, sel) =>
        ev(page, (q) => {
          const chart = document.querySelector(q);
          const b = chart.querySelector('.g-scrub__bubble');
          const c = chart.getBoundingClientRect();
          const r = b && b.getBoundingClientRect();
          return { text: b && b.innerText, inside: !!r && r.left >= c.left - 0.5 && r.right <= c.right + 0.5, dim: chart.querySelectorAll('.en-chart__bar--dim').length };
        }, sel);
      for (const [device, mode] of [['desktop', 'light'], ['phone', 'dark']]) {
        for (const [name, sel] of CHARTS) {
          const { page, close } = await open(device, 'glas', '/energy', { mode });
          try {
            const chart = page.locator(sel).first();
            await chart.evaluate((el) => el.scrollIntoView({ block: 'center', behavior: 'instant' }));
            await settleAnimations(page);
            const c = await chart.boundingBox();
            const y = c.y + c.height / 2;
            const at = (f) => ({ x: c.x + c.width * f, y });
            const shown = (s) => /\d.*\n.*\d/.test(s.text || '') && s.inside && (name !== 'bars' || s.dim > 0);
            const gone = (s) => !s.text && s.dim === 0;
            const steps = {};
            if (device === 'phone') {
              const cdp = await page.context().newCDPSession(page);
              const send = (type, touchPoints) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints });
              await send('touchStart', [at(0.02)]);
              await sleep(80);
              steps.rest = gone(await state(page, sel));
              for (let i = 1; i <= 6; i++) await send('touchMove', [at(0.02 + i * 0.03)]);
              await sleep(80);
              steps.draw = shown(await state(page, sel));
              await send('touchEnd', []);
              await sleep(80);
              steps.lift = gone(await state(page, sel));
            } else {
              await page.mouse.move(at(0.02).x, y);
              await sleep(80);
              steps.hover = shown(await state(page, sel));
              await page.mouse.move(at(0.2).x, y);
              await sleep(80);
              steps.move = shown(await state(page, sel));
              await page.mouse.move(at(0).x, c.y - 200);
              await sleep(80);
              steps.leave = gone(await state(page, sel));
            }
            res[`${device}-${name}`] = { ok: Object.values(steps).every(Boolean), ...steps };
          } catch (e) {
            res[`${device}-${name}`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }
      }
      out.pagesScrub = res;
      out.pagesScrubOk = Object.values(res).every((r) => r.ok);
    });

    // ---- K89 section titles: sentence case instead of capitals (the text itself starts with a capital, no CSS case),
    //      no hairline; 20 in label in rooms (also in edit mode) and in the settings. Glas only. ----
    await block('pagesTitles', async () => {
      const res = {};
      const read = (page) => ev(page, () => {
        const d = document.createElement('div');
        d.style.color = 'var(--g-label)';
        document.body.appendChild(d);
        const label = getComputedStyle(d).color;
        d.remove();
        return {
          label,
          titles: [...document.querySelectorAll('.section-label, .room-page .g-card-head__title, .g-set-title')].filter((e) => e.getClientRects().length && !e.closest('.home-page')).map((e) => {
            const text = e.matches('.g-set-title') ? e : e.firstElementChild; // the settings' title carries its text itself
            const cs = getComputedStyle(e);
            const line = e.querySelector('[aria-hidden="true"]:not(.g-set-title__icon, .g-set-title__icon *)');
            const first = getComputedStyle(text, '::first-letter').textTransform;
            const capital = !/^[^\p{L}\p{N}]*\p{Ll}/u.test(text.textContent.trim());
            return { size: cs.fontSize, caps: cs.textTransform, first, capital, color: cs.color, line: !!line && line.getClientRects().length > 0 };
          }),
        };
      });
      for (const [device, mode] of [['desktop', 'light'], ['phone', 'dark']]) {
        for (const [name, p] of [['room', '/room/living_room'], ['settings', '/settings']]) {
          const { page, close } = await open(device, 'glas', p, { mode });
          try {
            const runs = [await read(page)];
            if (name === 'room') {
              // edit mode: the header capsule on the desktop, the avatar menu on the phone (as the edit scene)
              if (device === 'phone') {
                await click(page, '.g-avatar__btn');
                await click(page, `.g-avatar-menu__item:has-text("${DE['glas.avatar.edit']}")`);
              } else await click(page, '.g-edit-capsule');
              await page.waitForSelector('.room-section__label-row', { timeout: 3000 });
              runs.push(await read(page));
            }
            const ok = runs.every((r) => r.titles.length > 0 && r.titles.every((t) => t.size === '20px'
              && t.caps === 'none' && t.first === 'none' && t.capital && t.color === r.label && !t.line));
            res[`${device}-${name}`] = { ok, n: runs.map((r) => r.titles.length), first: runs.map((r) => r.titles[0]) };
          } catch (e) {
            res[`${device}-${name}`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }
      }
      out.pagesTitles = res;
      out.pagesTitlesOk = Object.values(res).every((r) => r.ok);
    });

    // ---- K89 card titles on every page: above the surface (the card itself has no background, its ::before surface
    //      starts below the 44-px head + 6-px gap, the title (20, label) sits above it, the first body part 16 px
    //      inside it, the icon chip is a bare symbol). Water with one meter and gas carry their figure in the surface. Glas only. ----
    await block('pagesCardTitles', async () => {
      const res = {};
      // [page, card, title, chip, where, list, body, byDevice]: `list` = the body is an inset list (K94) that fills the
      // surface from its top edge (a number: it starts up to that many px below the edge — the activity card on the
      // system page, 6 below it on the desktop as on the overview; pagesKeep System compares both cards measure for
      // measure); any other body starts at least 16 below it. `body` = selectors tried in turn for the
      // body when it is not the card's second child (water and gas: the list of meters, or with one meter its figure,
      // whose header is `display: contents`). `byDevice` = another `where` on a device: `bare` = no surface at all, the
      // body 6 below the 44 head (the scenes' rooms on the phone, like the overview's scenes); `buttons` = "Alle
      // verriegeln" and "Alle schließen / öffnen" 6 below the head on the page, the surface 10 below them
      const CARDS = [
        ['/security', '.people-list-card', '.people-list-card__title', '.people-list-card__icon-chip', 'above', true],
        ['/security', '.alarm-panel-card', '.alarm-panel-card__title', '.alarm-panel-card__icon-chip', 'above', 6],
        ['/security', '.locks-section-card', '.locks-section-card__title', '.locks-section-card__icon-chip', 'buttons'],
        ['/security', '.garage-section-card', '.garage-section-card__title', '.garage-section-card__icon-chip', 'buttons'],
        ['/security', '.sensor-section-card', '.sensor-section-card__title', '.sensor-section-card__icon-chip', 'above', true],
        ['/energy', '.energy-sources', '.energy-card__title', '.energy-card__icon-chip', 'above'],
        ['/energy', '.energy-devices', '.energy-card__title', '.energy-card__icon-chip', 'above'],
        ['/energy', '.energy-solar', '.energy-card__title', '.energy-card__icon-chip', 'above'],
        ['/energy', '.energy-now', '.energy-card__title', '.energy-card__icon-chip', 'above'],
        ['/energy', '.energy-battery', '.energy-card__title', '.energy-card__icon-chip', 'above'],
        ['/energy', '.energy-water', '.energy-card__title', '.energy-card__icon-chip', 'above', false, ['.energy-kv-list', '.energy-card__sub']],
        ['/pool', '.pool-card', '.pool-card__title', '.pool-card__icon', 'above', true],
        ['/system', '.sys-monitor-card', '.sys-monitor-card__title', '.sys-monitor-card__icon-chip', 'above', true],
        ['/system', '.batteries-card', '.batteries-card__title', '.batteries-card__icon-chip', 'above', true],
        ['/system', '.activity-card', '.activity-card__title', '.activity-card__icon-chip', 'above', 6],
        ['/automations', '.auto-feed-card', '.auto-feed-card__title', null, 'above', true],
        ['/automations', '.auto-cat-card', '.auto-cat-card__title', null, 'above', true],
        ['/scenes', '.scene-feed-card', '.scene-feed-card__title', '.scene-feed-card__icon-chip', 'above', true],
        ['/scenes', '.scene-room-card', '.scene-room-card__title', '.scene-room-card__icon-chip', 'bare', false],
      ];
      const PAGES = [...new Set(CARDS.map((c) => c[0]))];
      for (const [device, mode] of [['desktop', 'light'], ['phone', 'dark']]) {
        for (const p of PAGES) {
          const { page, close } = await open(device, 'glas', p, { mode });
          try {
            const cards = await ev(page, (specs) => {
              const d = document.createElement('div');
              d.style.color = 'var(--g-label)';
              document.body.appendChild(d);
              const label = getComputedStyle(d).color;
              d.remove();
              return specs.flatMap(([, sel, titleSel, chipSel, where, list, bodySels]) => {
                const els = [...document.querySelectorAll(`.page ${sel}`)].filter((e) => e.getClientRects().length);
                if (!els.length) return [{ sel, missing: true }];
                return els.map((card) => {
                  const r = card.getBoundingClientRect();
                  const surface = r.top + 44 + 6;
                  const title = card.querySelector(titleSel);
                  const tr = title.getBoundingClientRect();
                  const tcs = getComputedStyle(title);
                  const bodyEl = bodySels ? bodySels.map((b) => card.querySelector(b)).find(Boolean) : card.children[1];
                  const body = bodyEl?.getBoundingClientRect();
                  const before = getComputedStyle(card, '::before');
                  const chip = card.querySelector(chipSel);
                  const base = { sel, where, size: tcs.fontSize, label: tcs.color === label,
                    chip: !chip || getComputedStyle(chip).backgroundColor === 'rgba(0, 0, 0, 0)' };
                  if (where === 'inside') {
                    return { ...base, ok: getComputedStyle(card).backgroundColor !== 'rgba(0, 0, 0, 0)'
                      && before.content === 'none' && tr.top >= r.top - 0.5 && tr.bottom <= surface + 0.5 };
                  }
                  if (where === 'buttons') {
                    const buttons = card.querySelector('[class$="section-card__controls"]')?.getBoundingClientRect();
                    const list = card.querySelector('.locks-list, .garage-list')?.getBoundingClientRect();
                    const top = r.top + parseFloat(before.top);
                    return { ...base, tops: [buttons?.top, buttons?.bottom, top, list?.top].map((v) => v && v - r.top),
                      ok: getComputedStyle(card).backgroundColor === 'rgba(0, 0, 0, 0)'
                      && before.content !== 'none' && before.backgroundColor !== 'rgba(0, 0, 0, 0)'
                      && tr.bottom <= surface + 0.5 && !!buttons && !!list
                      && Math.abs(buttons.top - surface) <= 1.5 && Math.abs(top - buttons.bottom - 10) <= 1.5
                      && list.top >= top - 0.5 };
                  }
                  if (where === 'bare') {
                    return { ...base, ok: getComputedStyle(card).backgroundColor === 'rgba(0, 0, 0, 0)'
                      && before.content === 'none' && tr.bottom <= r.top + 44.5 && !!body
                      && body.top >= surface - 0.5 && body.top <= surface + 1.5 };
                  }
                  return { ...base, ok: getComputedStyle(card).backgroundColor === 'rgba(0, 0, 0, 0)'
                    && before.content !== 'none' && before.backgroundColor !== 'rgba(0, 0, 0, 0)'
                    && tr.bottom <= surface + 0.5 && !!body
                    && (list
                      ? body.top >= surface - 0.5 && body.top <= surface + (list === true ? 0 : list) + 1.5
                      : body.top >= surface + 16 - 0.5) };
                });
              });
            }, CARDS.filter((c) => c[0] === p).map((c) => (c[7] && c[7][device] ? [...c.slice(0, 4), c[7][device], ...c.slice(5, 7)] : c.slice(0, 7))));
            const bad = cards.filter((c) => c.missing || !c.ok || c.size !== '20px' || !c.label || !c.chip);
            res[`${device}${p}`] = { ok: bad.length === 0, cards: cards.length, ...(bad.length ? { bad: bad.slice(0, 3) } : {}) };
          } catch (e) {
            res[`${device}${p}`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }
      }
      out.pagesCardTitles = res;
      out.pagesCardTitlesOk = Object.values(res).every((r) => r.ok);
    });

    // ---- K89/K90/K85 the frame. Columns by content width (1920/1440/1100/900: 4/3/2/2; a grid whose cards all span
    //      two columns takes four from 900 px of content), no page wider than the window; a card without a title above
    //      (hero) starts its surface on the line of its neighbours' surfaces; the heroes are
    //      tafeln (§7.34): the state as the head's colour (security disarmed/armed/triggered, system healthy), the
    //      symbol in a circle 56, no capitals, no wash, figures coloured only by state; the camera section has neither
    //      head nor surface; no element of a page that became a size container is fixed (windows and menus are
    //      portaled: open ones included), the notifications panel still hangs below its bell. Glas only. ----
    await block('pagesFrame', async () => {
      const res = {};
      const GRID = ['/security', '/energy', '/system', '/automations', '/scenes'];
      const tokens = (page) => ev(page, () => {
        const out = {};
        const d = document.createElement('div');
        document.body.appendChild(d);
        for (const t of ['--g-label', '--g-label-2', '--g-fill', '--g-green-ink', '--g-green-soft', '--g-red-ink', '--g-warn-ink', '--g-yellow-ink']) {
          d.style.color = `var(${t})`;
          out[t] = getComputedStyle(d).color;
        }
        d.remove();
        return out;
      });

      // columns and alignment
      const WANT = { 1920: [4, 4], 1440: [3, 4], 1100: [2, 2], 900: [2, 2] };
      for (const w of [1920, 1440, 1100, 900]) {
        for (const p of [...GRID, '/pool']) {
          const { page, close } = await open('desktop', 'glas', p, { viewport: { width: w, height: 1000 } });
          try {
            const got = await ev(page, () => {
              const grid = document.querySelector('.page > .overview-grid');
              const cols = grid ? getComputedStyle(grid).gridTemplateColumns.split(' ').filter(Boolean).length : 0;
              const wide = !!grid && ![...grid.children].some((c) => c.classList.contains('overview-grid__cell')
                && ![...c.classList].some((k) => k.startsWith('overview-grid__cell--span-')));
              // a headless card next to a card with a title above: same row = cells start on the same line
              const HEADLESS = '.security-hero-card, .energy-hero, .system-hero-card, .auto-hero-card, .scene-hero-card';
              const titled = [...document.querySelectorAll('.page .card')].filter((c) => getComputedStyle(c, '::before').content !== 'none'
                && getComputedStyle(c).backgroundColor === 'rgba(0, 0, 0, 0)' && c.getClientRects().length);
              const pairs = [];
              // the grid item and the top of its grid area
              const item = (el) => el.closest('.overview-grid__cell') || el;
              const rowTop = (el) => {
                const it = item(el);
                return it.getBoundingClientRect().top - (it === el ? parseFloat(getComputedStyle(el).marginTop) || 0 : 0);
              };
              for (const h of document.querySelectorAll(`.page :is(${HEADLESS})`)) {
                if (!h.getClientRects().length) continue;
                const hr = item(h).getBoundingClientRect();
                const top = rowTop(h);
                const mate = titled.find((t) => Math.abs(rowTop(t) - top) < 1 && item(t).getBoundingClientRect().left !== hr.left);
                const full = Math.abs(hr.width - item(h).parentElement.getBoundingClientRect().width) < 1;
                pairs.push({ h: h.classList[1] || h.classList[0], mate: !!mate, full,
                  d: mate ? Math.round(h.getBoundingClientRect().top - (mate.getBoundingClientRect().top + 50)) : null,
                  top: Math.round(h.getBoundingClientRect().top - top) });
              }
              // security, three columns: people fill the column beside hero and alarm, above the full-width cameras
              const top = (sel) => document.querySelector(sel)?.getBoundingClientRect().top;
              const people = top('.security-page .people-list-card'), cams = top('.security-page__camera-section');
              // energy: the battery fills the column beside the hero
              const hero = document.querySelector('.energy-page .energy-hero')?.getBoundingClientRect();
              const battery = top('.energy-page .energy-battery');
              const gap = cols === 3 && ((people !== undefined && cams !== undefined && people > cams)
                || (hero !== undefined && battery !== undefined && battery > hero.bottom));
              return { cols, wide, gap, overflow: document.documentElement.scrollWidth > innerWidth + 0.5, pairs };
            });
            // a column of the scenes page holds two tiles, at least 330 wide: three at 1920 (as in the app)
            const want = p === '/pool' ? null : p === '/scenes' ? Math.min(3, WANT[w][0]) : WANT[w][got.wide ? 1 : 0];
            // with a mate the surface sits on its line; alone in its row (or full width) it keeps its place
            const pairOk = got.pairs.every((x) => (x.mate ? Math.abs(x.d) <= 1 : x.top === 0 || !x.full));
            const ok = (want === null || got.cols === want) && !got.overflow && !got.gap && pairOk;
            const aligned = got.pairs.filter((x) => x.mate).map((x) => x.h);
            res[`cols-${w}${p}`] = { ok, cols: got.cols, ...(got.wide ? { wide: true } : {}), aligned, ...(ok ? {} : got) };
          } catch (e) {
            res[`cols-${w}${p}`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }
      }

      // heroes (GLAS-DESIGN §7.34): every page's head is a tafel — the plain card (no wash, no gradient), the symbol in
      // a circle 56, the kicker 13 without capitals, the state 22/28 700 in the ink of its state; figures: a count's
      // symbol `label2`, warn and danger in their ink at symbol and value, solar yellowInk; no value cut. Security by
      // alarm state (disarmed `label`, armed green, triggered red), system healthy green; the camera section has
      // neither head nor surface.
      const tafel = (page) => ev(page, () => {
        const card = document.querySelector('.page .card.g-tafel');
        if (!card) return null;
        // energy has no head: the period segment and the home's consumption instead
        const badge = card.querySelector('.g-tafel__badge');
        const br = badge && badge.getBoundingClientRect();
        const titleEl = card.querySelector('.g-tafel__title');
        const title = titleEl && getComputedStyle(titleEl);
        const totalEl = card.querySelector('.g-tafel__total-value');
        const total = totalEl && getComputedStyle(totalEl);
        const kicker = card.querySelector('.g-tafel__kicker');
        const cells = [...card.querySelectorAll('.g-tafel__cell')].map((c) => {
          const svg = c.querySelector('.g-tafel__label > svg');
          const v = c.querySelector('.g-tafel__value');
          return { key: c.dataset.tafel, tone: c.dataset.tone, svg: svg ? getComputedStyle(svg).color : null,
            value: getComputedStyle(v).color, cut: v.scrollWidth > v.clientWidth + 0.5 };
        });
        return {
          grad: getComputedStyle(card).backgroundImage, before: getComputedStyle(card, '::before').content,
          badge: badge && { w: Math.round(br.width), round: parseFloat(getComputedStyle(badge).borderTopLeftRadius) >= br.width / 2 - 0.5,
            color: getComputedStyle(badge).color },
          title: title && { color: title.color, size: title.fontSize, weight: title.fontWeight },
          total: total && `${total.fontWeight} ${total.fontSize}/${total.lineHeight}`,
          seg: !!card.querySelector(':scope > .g-tafel__bar > .g-seg--energy'),
          kicker: kicker ? { caps: getComputedStyle(kicker).textTransform, size: getComputedStyle(kicker).fontSize } : null,
          cells,
        };
      });
      const tafelOk = (t, tk) => !!t && t.grad === 'none' && t.before === 'none'
        && (t.badge ? t.badge.round && Math.abs(t.badge.w - 56) <= 1 && t.title.size === '22px' && t.title.weight === '700'
          : t.seg && t.total === '600 34px/41px')
        && (!t.kicker || (t.kicker.caps === 'none' && t.kicker.size === '13px'))
        && t.cells.every((c) => !c.cut && (
          c.tone === 'warn' ? c.svg === tk['--g-warn-ink'] && c.value === tk['--g-warn-ink'] :
          c.tone === 'danger' ? c.svg === tk['--g-red-ink'] && c.value === tk['--g-red-ink'] :
          c.tone === 'solar' ? c.svg === tk['--g-yellow-ink'] : (c.svg === null || c.svg === tk['--g-label-2']) && c.value === tk['--g-label']));
      for (const [device, mode] of [['desktop', 'light'], ['phone', 'dark']]) {
        // security: disarmed, armed (green), triggered (red); the camera section: a title, no surface of its own
        {
          const { page, close } = await open(device, 'glas', '/security', { mode });
          try {
            const tk = await tokens(page);
            const runs = { disarmed: await tafel(page) };
            for (const [st, key] of [['armed_home', 'armed'], ['triggered', 'triggered']]) {
              await ev(page, (s2) => window.__hapulseDemo.patch('alarm_control_panel.home', { state: s2 }), st);
              await sleep(200);
              runs[key] = await tafel(page);
            }
            await ev(page, () => window.__hapulseDemo.patch('alarm_control_panel.home', { state: 'disarmed' }));
            const cam = await ev(page, () => {
              const c = document.querySelector('.security-page__camera-section');
              return c ? { before: getComputedStyle(c, '::before').content, bg: getComputedStyle(c).backgroundColor,
                title: c.querySelector('.security-page__camera-title')?.textContent } : null;
            });
            const d = runs.disarmed;
            const ok = Object.values(runs).every((r) => tafelOk(r, tk)) && d.cells.length > 0
              && d.title.color === tk['--g-label'] && d.badge.color === tk['--g-label-2']
              && runs.armed.title.color === tk['--g-green-ink'] && runs.armed.badge.color === tk['--g-green-ink']
              && runs.triggered.title.color === tk['--g-red-ink'] && runs.triggered.badge.color === tk['--g-red-ink']
              && !!cam && cam.before === 'none' && cam.bg === 'rgba(0, 0, 0, 0)' && cam.title === DE['home.security.camerasLabel'];
            res[`hero-${device}/security`] = { ok, ...(ok ? {} : { runs, cam }) };
          } catch (e) {
            res[`hero-${device}/security`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }
        // the other heads; system healthy = green
        for (const p of ['/system', '/energy', '/automations', '/scenes', '/devices']) {
          const { page, close } = await open(device, 'glas', p, { mode });
          try {
            const tk = await tokens(page);
            const got = await tafel(page);
            const healthy = p === '/system' && (await ev(page, () => document.querySelector('.system-hero-card')?.dataset.health)) === 'healthy';
            const ok = tafelOk(got, tk) && (!healthy || (got.title.color === tk['--g-green-ink'] && got.badge.color === tk['--g-green-ink']));
            res[`hero-${device}${p}`] = { ok, ...(p === '/system' ? { healthy } : {}), ...(ok ? {} : { got }) };
          } catch (e) {
            res[`hero-${device}${p}`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }
      }

      // nothing fixed inside a page that became a size container, also with its windows and menus open
      for (const p of [...GRID, '/pool']) {
        const { page, close } = await open('desktop', 'glas', p);
        try {
          const fixedIn = () => ev(page, () => [...document.querySelectorAll('.page *')]
            .filter((e) => getComputedStyle(e).position === 'fixed').map((e) => e.className && String(e.className).slice(0, 40)));
          const container = await ev(page, () => getComputedStyle(document.querySelector('.pool-layout') || document.querySelector('.page')).containerType);
          const found = [...(await fixedIn())];
          let opened = 'none';
          if (p === '/security') {
            // arming asks for the code: in Glas the pad is a window (portaled), whole inside the browser window
            await click(page, '.alarm-btn:not(:disabled)');
            const pad = await ev(page, () => {
              const o = document.querySelector('.numpad-modal')?.closest('[role="dialog"]');
              if (!o) return null;
              const r = o.getBoundingClientRect();
              return { inPage: !!o.closest('.page'), inside: r.left >= 0 && r.top >= 0 && r.right <= innerWidth + 0.5
                && r.bottom <= innerHeight + 0.5, w: Math.round(r.width) };
            });
            opened = pad ? 'numpad' : 'no numpad';
            found.push(...(await fixedIn()));
            if (!pad || pad.inPage || !pad.inside) found.push('numpad: ' + JSON.stringify(pad));
            await page.keyboard.press('Escape');
            await sleep(300);
            await settleAnimations(page);
          }
          if (p === '/system' || p === '/energy') {
            // an entity's detail as a tap opens it (the inspector from 1100 px), outside the page
            await ev(page, () => window.__hapulseDemo.openDetail('light.living_room_ceiling'));
            await sleep(400);
            await settleAnimations(page);
            const win = await ev(page, () => {
              const d = [...document.querySelectorAll('[role="dialog"], [role="complementary"]')].find((e) => e.getClientRects().length);
              if (!d) return null;
              const r = d.getBoundingClientRect();
              return { inPage: !!d.closest('.page'), inside: r.left >= -0.5 && r.right <= innerWidth + 0.5 && r.top >= -0.5 };
            });
            opened = win ? 'detail' : 'no detail';
            found.push(...(await fixedIn()));
            if (!win || win.inPage || !win.inside) found.push('detail: ' + JSON.stringify(win));
            await page.keyboard.press('Escape');
            await sleep(300);
            await settleAnimations(page);
          }
          const bell = page.locator('.header-cluster .notifications-trigger').filter({ visible: true }).first();
          let panel = null;
          if (await bell.count()) {
            await bell.click();
            await sleep(250);
            await settleAnimations(page);
            panel = await ev(page, () => {
              const pn = document.querySelector('.notifications-panel');
              const b = document.querySelector('.header-cluster .notifications-trigger').getBoundingClientRect();
              if (!pn) return null;
              const r = pn.getBoundingClientRect();
              return { gap: Math.round(r.top - b.bottom), inPage: !!pn.closest('.page'), right: Math.round(innerWidth - r.right) };
            });
            found.push(...(await fixedIn()));
            await page.keyboard.press('Escape');
          }
          // the pool page is no size container since F67 (it only aligned the schedule card), the rest still holds there
          const ok = (container !== 'normal' || p === '/pool') && found.length === 0 && !!panel && !panel.inPage && panel.gap >= 0 && panel.gap <= 24;
          res[`fixed${p}`] = { ok, container, opened, panel, ...(found.length ? { found: found.slice(0, 4) } : {}) };
        } catch (e) {
          res[`fixed${p}`] = { ok: false, error: String(e.message).slice(0, 160) };
        }
        await close();
      }
      out.pagesFrame = res;
      out.pagesFrameOk = Object.values(res).every((r) => r.ok);
    });

    // ---- K96 edit bar on the pages with a card grid (pagesEdit): S / M / L write the fields (span, height,
    //      `tallSections` `<page>:<id>`), "⋯" sets columns and a cap, ‹ › keep the focus, the eye and the phone toggle;
    //      the bar covers nothing (desktop, iPad, phone); after a reload the same order, spans and hidden cards. One page
    //      after the other as they come in. ----
    const EDIT_PAGES = [
      { page: 'security', path: '/security', root: '.security-page', spans: 'securitySectionSpans', heights: 'securitySectionHeights',
        hidden: 'hiddenSecuritySections', mobile: 'mobileHiddenSecuritySections', card: 'people' },
      { page: 'energy', path: '/energy', root: '.energy-page', spans: 'energySectionSpans', heights: 'energySectionHeights',
        hidden: 'hiddenEnergySections', mobile: 'mobileHiddenEnergySections', card: 'devices' },
      { page: 'automations', path: '/automations', root: '.automations-page', spans: 'automationSectionSpans',
        heights: 'automationSectionHeights', hidden: 'hiddenAutomationSections', mobile: 'mobileHiddenAutomationSections', card: 'cat_comfort' },
      { page: 'scenes', path: '/scenes', root: '.scenes-page', spans: 'sceneSectionSpans', heights: 'sceneSectionHeights',
        hidden: 'hiddenSceneSections', mobile: 'mobileHiddenSceneSections', card: 'room_kitchen' },
      { page: 'system', path: '/system', root: '.system-page', spans: 'systemSectionSpans', heights: 'systemSectionHeights',
        hidden: 'hiddenSystemSections', mobile: 'mobileHiddenSystemSections', card: 'batteries' },
    ];
    /** Edit mode: the header capsule, on a phone the avatar menu. */
    const enterEdit = async (page) => {
      if (await page.locator('.g-edit-capsule:visible').count()) await click(page, '.g-edit-capsule');
      else {
        await click(page, '.g-avatar__btn');
        await click(page, `.g-avatar-menu__item:has-text("${DE['glas.avatar.edit']}")`);
      }
      await sleep(300);
      await settleAnimations(page);
    };
    /** Per card in edit mode: what of its contents a visible part of its bar covers (text, controls). */
    const barCovers = (page, root) => ev(page, (r) => {
      const hits = [];
      for (const cell of document.querySelectorAll(`${r} .overview-grid__cell--editing`)) {
        const parts = [...cell.querySelectorAll(':scope > .g-size-bar > *')].filter((e) => e.getClientRects().length
          && getComputedStyle(e).visibility !== 'hidden' && !e.classList.contains('g-size-bar__space'))
          .map((e) => {
            const b = e.getBoundingClientRect();
            const inset = e.classList.contains('g-size-bar__btn') ? 4 : 0; // the circles are 36 in a 44 hit area
            return { l: b.left + inset, t: b.top + inset, r: b.right - inset, b: b.bottom - inset };
          });
        const content = [...cell.querySelectorAll('.edit-section-outline *')].filter((e) => {
          if (!e.getClientRects().length || getComputedStyle(e).visibility === 'hidden') return false;
          if (e.matches('button, a, input, [role="button"], svg')) return true;
          return [...e.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim());
        });
        for (const e of content) {
          const b = e.getBoundingClientRect();
          if (b.width < 1 || b.height < 1) continue;
          if (parts.some((p) => p.l < b.right - 1 && p.r > b.left + 1 && p.t < b.bottom - 1 && p.b > b.top + 1)) {
            hits.push(`${cell.dataset.section}:${(e.className && e.className.baseVal !== undefined ? e.className.baseVal : e.className) || e.tagName}`);
          }
        }
      }
      return hits;
    }, root);

    await block('pagesEdit', async () => {
      const res = {};
      // parts: a page of EDIT_PAGES or `music` (`--only pagesEdit:automations`)
      const editPart = (name) => !onlyParts('pagesEdit').length || onlyParts('pagesEdit').includes(name);
      for (const cfg of EDIT_PAGES.filter((c) => editPart(c.page))) {
        // S / M / L, "⋯", ‹ ›, eye and phone on the desktop; then a reload
        {
          const { page, close } = await open('desktop', 'glas', cfg.path);
          try {
            const r = {};
            const settle = async (ms = 250) => {
              await sleep(ms);
              await settleAnimations(page);
            };
            const bar = (id) => `${cfg.root} [data-section="${id}"] > .g-size-bar`;
            const order = () => ev(page, (root) => [...document.querySelectorAll(`${root} .overview-grid [data-section]`)].map((e) => e.dataset.section), cfg.root);
            const cust = () => ev(page, () => JSON.parse(localStorage.getItem('hapulse:settings') || '{}').state?.customization || {});
            const A = cfg.card;
            const isTall = (c) => (c.tallSections || []).includes(`${cfg.page}:${A}`);
            const focusOn = () => ev(page, () => {
              const a = document.activeElement;
              const sec = a && a.closest('[data-section]');
              return a ? `${a.dataset.move || a.getAttribute('aria-haspopup') || ''}|${sec ? sec.dataset.section : ''}` : '';
            });
            await enterEdit(page);
            const o1 = await order();
            r.name = await ev(page, (sel) => document.querySelector(sel)?.getAttribute('aria-label'), bar(A));

            await page.click(`${bar(A)} [role="radio"]:has-text("L")`);
            await settle();
            let c = await cust();
            r.L = { span: (c[cfg.spans] || {})[A], tall: isTall(c), height: (c[cfg.heights] || {})[A] || 0,
              cell: await ev(page, (sel) => Math.round(document.querySelector(sel).getBoundingClientRect().height), `${cfg.root} [data-section="${A}"]`) };
            await page.click(`${bar(A)} [role="radio"]:has-text("S")`);
            await settle();
            c = await cust();
            r.S = { span: c[cfg.spans][A], tall: isTall(c) };

            await page.click(`${bar(A)} [aria-haspopup="dialog"]`);
            await settle(450);
            r.sheetTitle = await ev(page, () => [...document.querySelectorAll('[role="dialog"]')].map((d) => d.textContent.slice(0, 80)).join('|'));
            await page.click('[role="dialog"] [role="radiogroup"] >> nth=0 >> [role="radio"]:has-text("3")');
            await settle();
            c = await cust();
            r.cols = { span: c[cfg.spans][A], none: await ev(page, (sel) => document.querySelector(sel + ' .g-seg').hasAttribute('data-none'), bar(A)) };
            await page.click('[role="dialog"] [role="radiogroup"] >> nth=1 >> [role="radio"]:has-text("280")');
            await settle();
            r.cap = ((await cust())[cfg.heights] || {})[A];
            await page.click('[role="dialog"] [role="radiogroup"] >> nth=1 >> [role="radio"] >> nth=0');
            await settle();
            r.capOff = ((await cust())[cfg.heights] || {})[A];
            await page.keyboard.press('Escape');
            await settle(450);
            r.focusBack = await focusOn();

            const second = o1[1];
            await page.focus(`${bar(second)} [data-move="1"]`);
            await page.keyboard.press('Enter');
            await settle(400);
            r.move = { order: await order(), focus: await focusOn() };
            await page.focus(`${bar(second)} [data-move="-1"]`);
            await page.keyboard.press('Enter');
            await settle(400);
            r.moveBack = await order();

            const toggle = async (nth, field) => {
              const btn = page.locator(`${bar(A)} [aria-pressed]`).nth(nth);
              await btn.click();
              await settle(300);
              const on = { stored: ((await cust())[field] || []).includes(A), pressed: await btn.getAttribute('aria-pressed') };
              await btn.click();
              await settle(300);
              return { ...on, back: ((await cust())[field] || []).includes(A) };
            };
            r.eye = await toggle(0, cfg.hidden);
            r.phone = await toggle(1, cfg.mobile);

            // the same layout after a reload: A is L, the second card hidden
            await page.click(`${bar(A)} [role="radio"]:has-text("L")`);
            await settle();
            await page.locator(`${bar(second)} [aria-pressed]`).nth(0).click();
            await settle(300);
            const layout = () => ev(page, (root) => [...document.querySelectorAll(`${root} .overview-grid [data-section]`)].map((e) => {
              const m = `${e.parentElement.className} ${e.className}`.match(/span-(\d)/);
              return `${e.dataset.section}:${m ? m[1] : 1}:${e.classList.contains('overview-grid__cell--hidden') ? 'h' : ''}`;
            }).join(','), cfg.root);
            r.before = await layout();
            await page.reload({ waitUntil: 'load' });
            await page.waitForFunction(() => document.querySelector('#root > *'));
            await settle(900);
            await enterEdit(page);
            r.reloaded = await layout();

            const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
            const ok = !!r.name && r.L.span === 2 && r.L.tall && !r.L.height && r.L.cell >= 470 + 38
              && r.S.span === 1 && !r.S.tall && r.sheetTitle.includes(r.name)
              && r.cols.span === 3 && r.cols.none && r.cap === 2 && !r.capOff && r.focusBack === `dialog|${A}`
              && r.move.order[2] === second && r.move.focus === `1|${second}` && same(r.moveBack, o1)
              && r.eye.stored && r.eye.pressed === 'true' && !r.eye.back
              && r.phone.stored && r.phone.pressed === 'true' && !r.phone.back
              && r.before.split(',').includes(`${A}:2:`) && new RegExp(`(^|,)${second}:\\d:h(,|$)`).test(r.before) && r.before === r.reloaded;
            res[`${cfg.page}-desktop`] = { ok, order: o1, ...r };
          } catch (e) {
            res[`${cfg.page}-desktop`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }

        // the bar covers nothing: default sizes, then with a capped titled card, an L card and a hero sharing a row
        for (const device of ['desktop', 'ipad', 'phone']) {
          for (const [variant, extra] of [['default', {}], ['sized', { [cfg.heights]: { [cfg.card]: 1 }, tallSections: [`${cfg.page}:${cfg.card}`] }]]) {
            const { page, close } = await open(device, 'glas', cfg.path, { customization: extra });
            try {
              await enterEdit(page);
              await page.evaluate(() => window.scrollTo(0, 0));
              await settleAnimations(page);
              const bars = await ev(page, (root) => document.querySelectorAll(`${root} .overview-grid__cell--editing > .g-size-bar`).length, cfg.root);
              const cells = await ev(page, (root) => document.querySelectorAll(`${root} .overview-grid__cell--editing`).length, cfg.root);
              const hits = await barCovers(page, cfg.root);
              // none of the older edit controls beside the bar
              const old = await ev(page, (root) => [...document.querySelectorAll(`${root} .overview-grid__cell--editing > :is(.edit-badge, .overview-span-dots, .overview-resize-handle, .section-height-dots, .section-height-handle)`)]
                .filter((e) => e.getClientRects().length).length, cfg.root);
              res[`${cfg.page}-${device}-${variant}`] = { ok: bars > 0 && bars === cells && hits.length === 0 && old === 0, bars, cells, hits: hits.slice(0, 6), old };
            } catch (e) {
              res[`${cfg.page}-${device}-${variant}`] = { ok: false, error: String(e.message).slice(0, 200) };
            }
            await close();
          }
        }
      }
      // Music (K96, no card grid): the eye and the phone stand at each card's corner and cover nothing of a card (text,
      // controls); they write their fields; a hidden card dims its content, not its badges (the eye inverted); after a
      // reload the same cards are hidden
            const musicCust = (page) => ev(page, () => JSON.parse(localStorage.getItem('hapulse:settings') || '{}').state?.customization || {});
      const musicLayout = (page) => ev(page, () => [...document.querySelectorAll('.music-page .edit-entity-wrap--editing')].map((w) => {
        return `${w.dataset.section}:${w.classList.contains('edit-entity-wrap--hidden') ? 'h' : ''}${w.querySelector('.edit-badge__btn--mobile-hidden') ? 'm' : ''}`;
      }).join(','));
      for (const [device, mode] of editPart('music') ? [['desktop', 'light'], ['ipad', 'light'], ['phone', 'dark']] : []) {
        const { page, close } = await open(device, 'glas', '/music', { mode });
        try {
          const settle = async (ms = 300) => {
            await sleep(ms);
            await settleAnimations(page);
          };
          await enterEdit(page);
          await page.evaluate(() => window.scrollTo(0, 0));
          await settleAnimations(page);
          const covers = () => ev(page, () => {
            const hits = [];
            const wraps = [...document.querySelectorAll('.music-page .edit-entity-wrap--editing')];
            for (const w of wraps) {
              const btns = [...w.querySelectorAll(':scope > .edit-badge .edit-badge__btn')].filter((e) => e.getClientRects().length)
                .map((e) => e.getBoundingClientRect());
              const content = [...w.querySelectorAll('.edit-item-outline *')].filter((e) => {
                if (!e.getClientRects().length || getComputedStyle(e).visibility === 'hidden') return false;
                if (e.matches('button, a, input, select, [role="button"], [role="radio"], svg')) return true;
                return [...e.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim());
              });
              for (const e of content) {
                const b = e.getBoundingClientRect();
                if (b.width < 1 || b.height < 1) continue;
                if (btns.some((p) => p.left < b.right - 1 && p.right > b.left + 1 && p.top < b.bottom - 1 && p.bottom > b.top + 1)) {
                  const c = e.className && e.className.baseVal !== undefined ? e.className.baseVal : e.className;
                  hits.push(`${w.dataset.section}:${c || e.tagName}`);
                }
              }
            }
            return { wraps: wraps.length, badges: wraps.filter((w) => w.querySelectorAll(':scope > .edit-badge .edit-badge__btn').length === 2).length, hits };
          });
          const look = await covers();
          const r = { look };
          if (device === 'desktop') {
            // eye and phone on the zones card: the stored field, the look of a hidden card, and back
            const wrap = page.locator('.music-page .edit-entity-wrap--editing[data-section="zones"]');
            const eye = wrap.locator(':scope > .edit-badge .edit-badge__btn--eye');
            const phone = wrap.locator(':scope > .edit-badge .edit-badge__btn--mobile');
            await eye.click();
            await settle();
            r.eye = { stored: ((await musicCust(page)).hiddenMusicSections || []).includes('zones'), ...(await wrap.evaluate((w) => {
              const tok = (n) => {
                const d = document.createElement('div');
                d.style.background = `var(${n})`;
                document.body.appendChild(d);
                const v = getComputedStyle(d).backgroundColor;
                d.remove();
                return v;
              };
              const btn = w.querySelector(':scope > .edit-badge .edit-badge__btn--eye');
              return { wrap: getComputedStyle(w).opacity, content: getComputedStyle(w.querySelector(':scope > .edit-item-outline')).opacity,
                badge: getComputedStyle(w.querySelector(':scope > .edit-badge')).opacity, inverted: getComputedStyle(btn).backgroundColor === tok('--g-label') };
            })) };
            await phone.click();
            await settle();
            r.phone = { stored: ((await musicCust(page)).mobileHiddenMusicSections || []).includes('zones'), pressed: await phone.getAttribute('aria-pressed') };
            r.before = await musicLayout(page);
            // a reload: the same cards hidden
            await page.reload({ waitUntil: 'load' });
            await page.waitForFunction(() => document.querySelector('#root > *'));
            await settle(900);
            await enterEdit(page);
            r.reloaded = await musicLayout(page);
            // and back: both toggles off
            await page.locator('.music-page .edit-entity-wrap--editing[data-section="zones"]').locator(':scope > .edit-badge .edit-badge__btn--eye').click();
            await settle();
            await page.locator('.music-page .edit-entity-wrap--editing[data-section="zones"]').locator(':scope > .edit-badge .edit-badge__btn--mobile').click();
            await settle();
            const c = await musicCust(page);
            r.back = (c.hiddenMusicSections || []).includes('zones') || (c.mobileHiddenMusicSections || []).includes('zones');
          }
          const ok = look.wraps === 5 && look.badges === 5 && look.hits.length === 0
            && (device !== 'desktop' || (r.eye.stored && r.eye.wrap === '1' && r.eye.content === '0.4' && r.eye.badge === '1' && r.eye.inverted
              && r.phone.stored && r.phone.pressed === 'true' && r.before.includes('zones:hm') && r.before === r.reloaded
              && r.back === false));
          res[`music-${device}`] = { ok, ...r, look: { ...look, hits: look.hits.slice(0, 6) } };
        } catch (e) {
          res[`music-${device}`] = { ok: false, error: String(e.message).slice(0, 200) };
        }
        await close();
      }
      out.pagesEdit = res;
      out.pagesEditOk = Object.values(res).every((r) => r.ok);
    });

    // ---- K92: the segments with the lens. The pool's mode, on the page and in the chip's window: "Automatik" sends one
    //      select_option call; manual activation (the arrows only move the focus, Space chooses); "Manuell" asks for the
    //      run length on every tap, also when it is the mode, and sends nothing; the labels are in the UI language
    //      and never cut; six options are buttons instead. ----
    await block('pagesSegments', async () => {
      const res = {};
      // parts: pool, energy, devices, settings (`--only pagesSegments:settings`)
      const segPart = (name) => !onlyParts('pagesSegments').length || onlyParts('pagesSegments').includes(name);
      const MODE = 'input_select.modus_poolpumpe';
      const calls = (page) => ev(page, () => window.__hapulseDemo.calls().map(({ domain, service, data, target }) => ({ domain, service, data, target })));
      const clear = (page) => ev(page, () => window.__hapulseDemo.clearCalls());
      const setMode = (page, state, options) => ev(page, ([i, st, o]) => window.__hapulseDemo.patch(i, { state: st, ...(o ? { attributes: { options: o } } : {}) }), [MODE, state, options]);
      /** The pool's window from the chip row (a JS click: on the phone the chip may sit outside the scrolled row). */
      const openChip = async (page) => {
        await ev(page, () => document.querySelector('.summary-chip[data-chip="pool"]').click());
        await sleep(400);
        await settleAnimations(page);
      };
      const ROOT = { page: '.pool-hero', sheet: '[role="dialog"]:has(.pool-modal)' };
      /** The buttons that six options show instead of the segment. */
      const BUTTONS = { page: '.pool-hero .pool-mode__btn', sheet: '[role="dialog"] .pool-mode__btn' };
      // the call "Automatik" sends (as the mode buttons send it)
      const AUTO_CALL = [{ domain: 'input_select', service: 'select_option', data: { option: 'Automatik' }, target: { entity_id: MODE } }];

      if (segPart('pool')) {
        for (const [device, mode] of [['desktop', 'light'], ['phone', 'dark']]) {
          for (const where of ['page', 'sheet']) {
            const { page, close } = await open(device, 'glas', where === 'page' ? '/pool' : '/', { mode });
            try {
              const reopen = async () => {
                if (where === 'sheet' && !(await page.locator(ROOT.sheet).count())) await openChip(page);
              };
              await reopen();
              const seg = page.locator(`${ROOT[where]} .g-seg--pool`).first();
              const opt = (v) => seg.locator(`.g-seg__opt[data-value="${v}"]`);
              const state = () => seg.evaluate((el) => ({
                options: [...el.querySelectorAll('.g-seg__opt')].map((o) => o.dataset.value),
                checked: el.querySelector('.g-seg__opt[aria-checked="true"]')?.dataset.value ?? null,
                focus: document.activeElement?.closest('.g-seg') === el ? document.activeElement.dataset.value : null,
                labels: [...el.querySelectorAll('.g-seg__opt')].map((o) => o.textContent.trim()),
                tight: el.hasAttribute('data-tight'),
                cut: [...el.querySelectorAll('.g-seg__opt')].filter((o) => o.scrollWidth > o.clientWidth + 0.5).map((o) => o.dataset.value),
              }));
              const look = await state();
              const picker = () => page.locator('.pool-manual-modal').filter({ visible: true }).count();
              const closePicker = async () => {
                await page.keyboard.press('Escape');
                await sleep(300);
                await settleAnimations(page);
              };

              // "Automatik" with a tap: one select_option call
              await clear(page);
              await opt('Automatik').click();
              await sleep(200);
              const tap = await calls(page);

              // manual activation: from "Ausgeschalten" the arrow moves the focus only, Space chooses
              await reopen();
              await setMode(page, 'Ausgeschalten');
              await sleep(200);
              await clear(page);
              await opt('Ausgeschalten').focus();
              await page.keyboard.press('ArrowRight');
              await sleep(150);
              const arrow = { ...(await state()), calls: (await calls(page)).length };
              await page.keyboard.press('Space');
              await sleep(200);
              const space = await calls(page);

              // "Manuell": asks while another mode is set and when it is the mode (twice), the mode stays, nothing is sent
              await reopen();
              await setMode(page, 'Automatik');
              await sleep(200);
              await clear(page);
              const manual = [];
              for (const [st, n] of [['Automatik', 1], ['Manuell', 2]]) {
                await reopen();
                await setMode(page, st);
                await sleep(200);
                for (let k = 0; k < n; k++) {
                  await reopen();
                  await opt('Manuell').click();
                  await sleep(400);
                  await settleAnimations(page);
                  const m = { mode: st, asked: await picker(), sheetClosed: where === 'sheet' ? (await page.locator(ROOT.sheet).count()) === 0 : null };
                  await closePicker();
                  await reopen();
                  m.checked = (await state()).checked;
                  manual.push(m);
                }
              }
              await reopen();
              const after = { calls: (await calls(page)).length, checked: (await state()).checked };

              // six options: buttons
              await setMode(page, 'Automatik', ['Ausgeschalten', 'Automatik', 'Manuell', 'Eco', 'Boost', 'Urlaub']);
              await sleep(300);
              await reopen();
              const six = { segments: await page.locator(`${ROOT[where]} .g-seg--pool`).count(), buttons: await page.locator(BUTTONS[where]).count() };

              // the pump does not answer (F103): the state says so, "Manuell" is locked and skipped by the arrows, the
              // other modes still write; a run that is on keeps its mode
              const away = {};
              {
                await setMode(page, 'Ausgeschalten', ['Ausgeschalten', 'Automatik', 'Manuell']);
                await ev(page, () => window.__hapulseDemo.patch('switch.esppoolpumpe_poolpumpe', { state: 'unavailable' }));
                await sleep(300);
                await reopen();
                await clear(page);
                away.text = await ev(page, (sel) => document.querySelector(sel)?.textContent, `${ROOT[where]} .pool-hero__status`.replace('.pool-hero .pool-hero', '.pool-hero'));
                away.hint = await ev(page, (sel) => document.querySelector(`${sel} .pool-block > .pool-hero + .pool-note`)?.textContent, where === 'page' ? '.pool-layout' : '.pool-modal');
                away.locked = await seg.evaluate((el) => [...el.querySelectorAll('.g-seg__opt')].filter((o) => o.disabled).map((o) => o.dataset.value));
                await opt('Ausgeschalten').focus();
                await page.keyboard.press('ArrowRight');
                await page.keyboard.press('ArrowRight');
                away.focus = (await state()).focus; // past "Manuell" to the first one
                away.none = (await calls(page)).length;
                if (where === 'page') {
                  away.start = await ev(page, () => document.querySelector('.pool-manual__idle .pool-manual__action')?.disabled ?? 'timer runs');
                  away.admin = await ev(page, () => document.querySelector('.pool-admin .pool-row input').disabled);
                }
                await opt('Automatik').click();
                await sleep(200);
                away.auto = (await calls(page)).length;
              }
              const awayOk = away.text === DE['entityState.unavailable'] && away.hint === DE['pool.pump.unreachable']
                && JSON.stringify(away.locked) === '["Manuell"]' && away.focus === 'Ausgeschalten' && away.none === 0 && away.auto === 1
                && (where === 'sheet' || (away.start !== false && away.admin === true));

              const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
              const ok = awayOk && same(look.options, ['Ausgeschalten', 'Automatik', 'Manuell']) && look.checked === 'Manuell' && look.cut.length === 0
                // named in the UI language (F103); the short names fit without the tight size
                && same(look.labels, [DE['pool.pump.idle'], DE['pool.mode.auto'], DE['pool.mode.manual']]) && !look.tight
                && same(tap, AUTO_CALL)
                && arrow.calls === 0 && arrow.checked === 'Ausgeschalten' && arrow.focus === 'Automatik'
                && space.length === 1 && space[0].data.option === 'Automatik' && space[0].target.entity_id === MODE
                && manual.length === 3 && manual.every((m) => m.asked === 1 && m.sheetClosed !== false && m.checked === m.mode)
                && after.calls === 0 && after.checked === 'Manuell'
                && six.segments === 0 && six.buttons === 6;
              res[`${device}-${where}`] = { ok, look, tap, arrow, space, manual, after, six, away };
            } catch (e) {
              res[`${device}-${where}`] = { ok: false, error: String(e.message).slice(0, 200) };
            }
            await close();
          }
        }
      }
      if (segPart('energy')) {
        // The energy period: a view, so a tap and the arrows choose at once; the hero shows the period's figure (the
        // demo's figures at ENERGY_AT, as the period tabs before Glas showed them). While a period loads (the demo holds
        // its statistics: energyHold) the page keeps the cards and dims them (`data-g-stale`, .5; in the hero all but
        // its period segment), so the segment keeps the focus and the arrows can go on.
        const LABEL = { today: DE['energy.period.today'], week: DE['energy.period.week'], month: DE['energy.period.month'], year: DE['energy.period.year'] };
        // the home's consumption: the tafel's total (spaces normalised)
        const figure = (page) => ev(page, () => document.querySelector('.energy-hero .g-tafel__total-value')
          ?.textContent.replace(/\s+/g, ' ').trim() ?? null);
        const FIGURES = { today: '8,40 kWh', week: '26,9 kWh', month: '101 kWh', year: '5.023 kWh' };
        for (const [device, mode] of [['desktop', 'light'], ['phone', 'dark']]) {
          const { page, close } = await open(device, 'glas', '/energy', { mode, fixedTime: ENERGY_AT });
          try {
            const seg = page.locator('.energy-hero .g-seg--energy');
            const opt = (v) => seg.locator(`.g-seg__opt[data-value="${v}"]`);
            const state = async () => ({ figure: await figure(page), ...(await seg.evaluate((el) => {
              const cell = document.querySelector('.energy-page .overview-grid__cell:not([data-section="hero"]) > *');
              return {
                role: el.getAttribute('role'),
                options: [...el.querySelectorAll('.g-seg__opt')].map((o) => `${o.dataset.value}:${o.textContent.trim()}`),
                checked: el.querySelector('.g-seg__opt[aria-checked="true"]')?.dataset.value ?? null,
                focus: document.activeElement?.closest('.g-seg') === el ? document.activeElement.dataset.value : null,
                cut: [...el.querySelectorAll('.g-seg__opt')].filter((o) => o.scrollWidth > o.clientWidth + 0.5).map((o) => o.dataset.value),
                h: Math.round(el.getBoundingClientRect().height),
                stale: document.querySelector('.energy-page')?.hasAttribute('data-g-stale') ?? null,
                loading: !!document.querySelector('.energy-page__loading'),
                dim: { card: cell && getComputedStyle(cell).opacity,
                  stats: getComputedStyle(document.querySelector('.energy-hero .g-tafel__grid')).opacity,
                  head: getComputedStyle(el).opacity },
              };
            })) });
            const waitFigure = (want) => page.waitForFunction((w) => document.querySelector('.energy-hero .g-tafel__total-value')
              ?.textContent.replace(/\s+/g, ' ').trim() === w
              && !document.querySelector('.energy-page[data-g-stale]'), want, { timeout: 5000 }).catch(() => {});
            const look = await state();
            // a tap on "Woche"
            await opt('week').click();
            await waitFigure(FIGURES.week);
            await sleep(300);
            const tap = await state();
            // the arrow from "Woche" while the load is held: "Monat" is chosen, the cards stay dimmed, the focus stays
            await ev(page, () => window.__hapulseDemo.energyHold(true));
            await page.keyboard.press('ArrowRight');
            await sleep(400);
            const held = await state();
            await ev(page, () => window.__hapulseDemo.energyHold(false));
            await waitFigure(FIGURES.month);
            await sleep(300);
            const loaded = await state();
            // and on: End chooses "Jahr", Home "Heute"
            await page.keyboard.press('End');
            await waitFigure(FIGURES.year);
            const end = await state();
            await page.keyboard.press('Home');
            await waitFigure(FIGURES.today);
            const home = await state();
            const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
            const plain = (st) => st.stale === false && !st.loading && st.dim.card === '1' && st.dim.stats === '1' && st.dim.head === '1';
            const ok = look.role === 'radiogroup'
              && same(look.options, ['today', 'week', 'month', 'year'].map((v) => `${v}:${LABEL[v]}`))
              && look.checked === 'today' && look.figure === FIGURES.today && look.cut.length === 0 && look.h === 44 && plain(look)
              && tap.checked === 'week' && tap.figure === FIGURES.week && plain(tap)
              && held.checked === 'month' && held.focus === 'month' && held.stale === true && !held.loading
              && held.figure === FIGURES.week && held.dim.card === '0.5' && held.dim.stats === '0.5' && held.dim.head === '1'
              && loaded.checked === 'month' && loaded.focus === 'month' && loaded.figure === FIGURES.month && plain(loaded)
              && end.checked === 'year' && end.focus === 'year' && end.figure === FIGURES.year
              && home.checked === 'today' && home.focus === 'today' && home.figure === FIGURES.today;
            res[`${device}-energy`] = { ok, look, tap, held, loaded, end: [end.checked, end.figure], home: [home.checked, home.figure] };
          } catch (e) {
            res[`${device}-energy`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }
      }

      // Settings: the glass strength is a segment, light/dark three overviews in a radio group, both with manual
      // activation (they write): the arrows only move the focus, Space, Enter and a tap choose and write. Light/dark is
      // this device's (`modeOverride`), the shared `mode` stays; the management's meta is seeded as active.
      if (segPart('settings')) {
        const settingsState = (page) => ev(page, () => JSON.parse(localStorage.getItem('hapulse:settings') || '{}').state || {});
        const written = async (page) => {
          await sleep(150);
          const st = await settingsState(page);
          return { mode: st.mode, modeOverride: st.modeOverride ?? null, glassStrength: st.customization?.glassStrength ?? null };
        };
        /** What has the focus: the value of a segment option or an overview, or else. */
        const focused = (page) => ev(page, () => {
          const a = document.activeElement;
          return a?.dataset.value ?? a?.dataset.mode ?? a?.tagName.toLowerCase() ?? null;
        });
        for (const [device, mode] of [['desktop', 'light'], ['phone', 'dark']]) {
          const { page, close } = await open(device, 'glas', '/settings/appearance', { mode, storage: SETTINGS_MANAGED });
          try {
            const look = await ev(page, (label) => {
              const el = document.querySelector(`.g-seg[aria-label="${label}"]`);
              const b = el.getBoundingClientRect();
              const row = el.closest('.settings-card__row').getBoundingClientRect();
              const lab = el.closest('.settings-card__row').querySelector('.settings-card__row-label').getBoundingClientRect();
              const modes = [...document.querySelectorAll('.g-modes__opt')];
              return {
                strength: {
                  role: el.getAttribute('role'),
                  options: [...el.querySelectorAll('.g-seg__opt')].map((o) => `${o.dataset.value}:${o.textContent.trim()}`).join(),
                  checked: el.querySelector('.g-seg__opt[aria-checked="true"]')?.dataset.value ?? null,
                  h: Math.round(b.height), tight: el.hasAttribute('data-tight'),
                  cut: [...el.querySelectorAll('.g-seg__opt')].filter((o) => o.scrollWidth > o.clientWidth + 0.5).length,
                  // beside the label (right edge of the row's padding) or, on the phone, a line of its own across the row
                  left: Math.round(b.left - row.left), right: Math.round(row.right - b.right), beside: b.top < lab.bottom,
                },
                modes: {
                  role: modes[0].parentElement.getAttribute('role'),
                  names: modes.map((o) => `${o.dataset.mode}:${o.querySelector('.g-modes__name').textContent}`).join(),
                  checked: modes.filter((o) => o.getAttribute('aria-checked') === 'true').map((o) => o.dataset.mode).join(),
                  // light and dark show one small overview, automatic both halves
                  pictures: modes.map((o) => o.querySelectorAll('.g-mini').length).join(),
                },
              };
            }, DE['glas.strength.groupAria']);
            const strength = (v) => page.locator(`.g-seg[aria-label="${DE['glas.strength.groupAria']}"] .g-seg__opt[data-value="${v}"]`);
            const look3 = (v) => page.locator(`.g-modes__opt[data-mode="${v}"]`);
            const step = async (key) => {
              await page.keyboard.press(key);
              await sleep(150);
              return { focus: await focused(page), ...(await written(page)) };
            };
            // light/dark: the arrow moves the focus only, Space chooses; a tap on "Automatisch" writes it
            const next = mode === 'light' ? 'dark' : 'auto';
            await look3(mode).focus();
            const before = (await written(page)).modeOverride;
            const modeArrow = await step('ArrowRight');
            const modeSpace = await step('Space');
            await look3('auto').click();
            const modeTap = await written(page);
            // strength: a tap, the arrow, Enter
            await strength('tinted').click();
            const strengthTap = { focus: await focused(page), ...(await written(page)) };
            const strengthArrow = await step('ArrowRight');
            const strengthEnter = await step('Enter');
            const l = look.strength;
            const where = device === 'desktop' ? l.right === 16 && l.beside : l.left === 16 && l.right === 16 && !l.beside;
            const ok = l.role === 'radiogroup' && l.checked === 'clear' && l.h === 44 && !l.tight && l.cut === 0 && where
              && l.options === ['clear', 'tinted', 'opaque'].map((v) => `${v}:${DE[`glas.strength.${v}`]}`).join()
              && look.modes.role === 'radiogroup' && look.modes.checked === mode && look.modes.pictures === '1,1,2'
              && look.modes.names === [`light:${DE['settings.appearance.mode.light']}`, `dark:${DE['settings.appearance.mode.dark']}`,
                `auto:${DE['settings.value.auto']}`].join()
              && modeArrow.focus === next && modeArrow.modeOverride === before
              && modeSpace.focus === next && modeSpace.modeOverride === next && modeTap.modeOverride === 'auto' && modeTap.mode === mode
              && strengthTap.glassStrength === 'tinted' && strengthTap.focus === 'tinted'
              && strengthArrow.focus === 'opaque' && strengthArrow.glassStrength === 'tinted' && strengthEnter.glassStrength === 'opaque';
            res[`${device}-settings`] = { ok, look, before, mode: [modeArrow, modeSpace, modeTap], strength: [strengthTap, strengthArrow, strengthEnter] };
          } catch (e) {
            res[`${device}-settings`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }
      }
      out.pagesSegments = res;
      out.pagesSegmentsOk = Object.values(res).every((r) => r.ok);
    });

    // ---- §3.1 "Nicht verlieren" (pagesKeep) page by page: what a page could do before Glas it still does (Klassisch
    //      was the reference until its removal on 17.12.2026; each step's result is checked on its own).
    //      Service calls are counted on the entity's last_updated (the demo stamps it on every call it applies). ----
    /** A watch on the calls that reach `id`; `count()` = calls so far, `stop()` ends it and returns the count. */
    const watchCalls = async (page, id) => {
      await ev(page, (i) => {
        const w = { n: 0, last: window.__hapulseDemo.entity(i)?.last_updated };
        w.t = setInterval(() => {
          const v = window.__hapulseDemo.entity(i)?.last_updated;
          if (v !== w.last) { w.n += 1; w.last = v; }
        }, 4);
        window.__gKeepWatch = w;
      }, id);
      return {
        count: () => ev(page, () => window.__gKeepWatch.n),
        stop: () => ev(page, () => { clearInterval(window.__gKeepWatch.t); return window.__gKeepWatch.n; }),
      };
    };
    const entity = (page, id) => ev(page, (i) => window.__hapulseDemo.entity(i), id);
    const customization = (page) => ev(page, () => JSON.parse(localStorage.getItem('hapulse:settings') || '{}').state?.customization || {});
    /** Drag a range from `from` to `to` (fractions of its width): calls while the pointer is down and after the release. */
    const dragRange = async (page, loc, id, from, to) => {
      await loc.evaluate((e) => e.scrollIntoView({ block: 'center', behavior: 'instant' }));
      await settleAnimations(page);
      const b = await loc.boundingBox();
      const y = b.y + b.height / 2;
      const w = await watchCalls(page, id);
      await page.mouse.move(b.x + b.width * from, y);
      await page.mouse.down();
      for (let k = 1; k <= 6; k++) await page.mouse.move(b.x + b.width * (from + ((to - from) * k) / 6), y);
      await sleep(250);
      const during = await w.count();
      await page.mouse.up();
      await sleep(400);
      return { during, after: (await w.stop()) - during };
    };
    /** Section titles of a room in their order. */
    const roomSections = (page) => ev(page, () => [...document.querySelectorAll('.room-page__section')]
      .filter((e) => e.getClientRects().length)
      .map((e) => e.querySelector('.section-label, .g-card-head__title')?.textContent.trim()));

    await block('pagesKeep', async () => {
      const res = {};
      const keepPart = (name) => !onlyParts('pagesKeep').length || onlyParts('pagesKeep').includes(name);
      for (const [device, mode] of [['desktop', 'light'], ['phone', 'dark']]) {
        // Room G: the sections; half/full writes the room's span (desktop: the handle is dragged by one column)
        if (keepPart('room')) {
          const got = {};
          for (const style of ['glas']) {
            const { page, close } = await open(device, style, '/room/living_room', { mode });
            try {
              got[style] = { order: await roomSections(page) };
              if (device === 'desktop') {
                await page.locator('.g-edit-capsule:visible').first().click();
                await sleep(300);
                await settleAnimations(page);
                const handle = page.locator('.room-page__section:has([data-entity^="light."]) .room-section__resize-handle').first();
                await handle.evaluate((e) => e.scrollIntoView({ block: 'center', behavior: 'instant' }));
                await settleAnimations(page);
                const hb = await handle.boundingBox();
                const gw = await ev(page, () => document.querySelector('.room-page__sections').getBoundingClientRect().width);
                await page.mouse.move(hb.x + hb.width / 2, hb.y + hb.height / 2);
                await page.mouse.down();
                for (let k = 1; k <= 5; k++) await page.mouse.move(hb.x + hb.width / 2 - (gw / 2) * (k / 5), hb.y + hb.height / 2);
                await page.mouse.up();
                await sleep(300);
                got[style].spans = (await customization(page)).roomSectionSpans || {};
                got[style].half = await ev(page, () => document.querySelector('.room-page__section:has([data-entity^="light."])').classList.contains('room-page__section--span-1'));
              }
            } catch (e) {
              got[style] = { error: String(e.message).slice(0, 160) };
            }
            await close();
          }
          const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
          const ok = !got.glas.error && got.glas.order.length > 3
            && (device !== 'desktop' || (same(Object.values(got.glas.spans), [1]) && got.glas.half));
          res[`${device}-room-sections`] = { ok, ...got };
        }

        // Room tiles: a light, a scene and the thermostat's − / + act at once, a sensor opens its detail; the light's and
        // the media player's controls are in their detail, sliders send once on release; the sensors' wording; a device
        // that does not answer is dimmed and its tap opens the detail instead of switching
        if (keepPart('room')) {
          const { page, close } = await open(device, 'glas', '/room/living_room', { mode });
          try {
            const tile = (id) => page.locator(`.room-page .g-rtile[data-entity="${id}"]`);
            const LAMP = 'light.living_room_floor_lamp';
            const lamp = async () => ({ state: (await entity(page, LAMP)).state, pressed: await tile(LAMP).getAttribute('aria-pressed'), chip: await tile(LAMP).getAttribute('data-chip') });
            const s0 = await lamp();
            await tile(LAMP).click();
            await sleep(200);
            const s1 = await lamp();
            await tile(LAMP).focus();
            await page.keyboard.press('Space');
            await sleep(200);
            const s2 = await lamp();
            const switches = s0.state === 'on' && s0.pressed === 'true' && s0.chip === 'lit-yellow'
              && s1.state === 'off' && s1.pressed === 'false' && s1.chip === null && s2.state === 'on';

            // two quick taps on + are one step each, the value answers at once
            const CLIMATE = 'climate.living_room';
            const c0 = (await entity(page, CLIMATE)).attributes.temperature;
            const plus = tile(CLIMATE).locator('.g-rtile__step button').nth(1);
            await plus.click();
            await plus.click();
            await sleep(900);
            const c1 = (await entity(page, CLIMATE)).attributes.temperature;
            const shown = await tile(CLIMATE).locator('output').textContent();
            const target = c1 === c0 + 1 && shown === `${String(c1.toFixed(1)).replace('.', ',')}°`;

            const sw = await watchCalls(page, 'scene.living_room_movie');
            await page.locator('.room-page .scene-tile', { hasText: 'Movie Night' }).first().click();
            await sleep(300);
            const scene = (await sw.stop()) === 1;

            const words = await ev(page, () => [...document.querySelectorAll('.room-page .g-rtile')]
              .filter((e) => /^(binary_)?sensor\./.test(e.dataset.entity)).map((e) => e.querySelector('.g-device__state').textContent.trim()));
            const sensorsOk = words.length >= 3 && words.some((w) => ['Erkannt', 'Frei'].includes(w)) && words.some((w) => /^\d+,\d °C$/u.test(w.replace(/\s/gu, ' ')));

            await openRoomDetail(page, 'light.living_room_ceiling');
            const temp = await dragRange(page, page.locator('.modal-panel .light-card__range').first(), 'light.living_room_ceiling', 0.7, 0.3);
            const hue = await dragRange(page, page.locator('.modal-panel .light-card__hue-range').first(), 'light.living_room_ceiling', 0.3, 0.6);
            const sliders = [temp, hue].every((x) => x.during === 0 && x.after === 1);

            // volume by keyboard (the slider throttles while it moves)
            await openRoomDetail(page, 'media_player.living_room_tv');
            const v0 = (await entity(page, 'media_player.living_room_tv')).attributes.volume_level;
            await page.locator('.modal-panel .media-card__volume-input').first().focus();
            for (let k = 0; k < 4; k++) await page.keyboard.press('ArrowRight');
            await sleep(700);
            const v1 = (await entity(page, 'media_player.living_room_tv')).attributes.volume_level;
            await page.keyboard.press('Escape');
            await page.waitForFunction(() => !document.querySelector('.modal-panel[role="dialog"]'), null, { timeout: 3000 });
            await settleAnimations(page);

            const SHELF = 'light.living_room_shelf';
            await ev(page, (id) => window.__hapulseDemo.patch(id, { state: 'unavailable' }), SHELF);
            await sleep(300);
            const calls = await watchCalls(page, SHELF);
            const dim = await tile(SHELF).getAttribute('data-dim');
            await tile(SHELF).click();
            await page.waitForSelector('.modal-panel .entity-detail', { timeout: 3000 });
            const unavailable = { dim, calls: await calls.stop() };

            const ok = switches && target && scene && sensorsOk && sliders && v1 !== v0 && dim === 'true' && unavailable.calls === 0;
            res[`${device}-room-tiles`] = { ok, lamp: [s0, s1, s2], target: [c0, c1, shown], scene, words, temp, hue, volume: [v0, v1], unavailable };
          } catch (e) {
            res[`${device}-room-tiles`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }

        // blinds: close, stop, open (the narrow card shows symbols, its buttons keep their names)
        if (keepPart('room')) {
          const { page, close } = await open(device, 'glas', '/room/bedroom', { mode });
          try {
            const card = page.locator('.room-page .cover-card').first();
            await card.evaluate((e) => e.scrollIntoView({ block: 'center', behavior: 'instant' }));
            const st = async () => (await entity(page, 'cover.bedroom_blinds')).state;
            // the little blind follows the position (§7.12): open = a 4 px rail, closed = slats over the whole 40
            const slats = () => card.evaluate((c) => parseFloat(getComputedStyle(c.querySelector('.cover-card__chip'), '::before').height));
            const s0 = await st();
            const h0 = await slats();
            const press = async (key) => {
              await card.getByRole('button', { name: DE[key], exact: true }).click();
              await sleep(500);
              return st();
            };
            const states = [s0, await press('cards.cover.open')];
            const h1 = await slats();
            states.push(await press('cards.cover.stop'), await press('cards.cover.close'));
            const ok = states.join() === 'closed,open,stopped,closed' && Math.abs(h0 - 40) < 0.6 && Math.abs(h1 - 4) < 0.6;
            res[`${device}-room-blinds`] = { ok, states, slats: [h0, h1] };
          } catch (e) {
            res[`${device}-room-blinds`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }

        // garage: the tile opens the detail and never moves the gate; opening there asks first (Escape leaves it as it is)
        if (keepPart('room')) {
          const { page, close } = await open(device, 'glas', '/room/garage', { mode });
          try {
            const s0 = (await entity(page, 'cover.garage_door')).state;
            await page.locator('.room-page .g-rtile[data-entity="cover.garage_door"]').click();
            await page.locator('.modal-panel .garage-card__btn').first().click();
            await sleep(300);
            await settleAnimations(page);
            const asked = await page.locator('.garage-confirm__text').filter({ visible: true }).count();
            await page.keyboard.press('Escape');
            await sleep(300);
            const s1 = (await entity(page, 'cover.garage_door')).state;
            const ok = s0 === 'closed' && asked === 1 && s1 === s0;
            res[`${device}-room-garage`] = { ok, states: [s0, s1], asked };
          } catch (e) {
            res[`${device}-room-garage`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }

        // hallway: the lock's tile opens the detail and never unlocks; there a lock with a code reaches the code entry
        // (Escape leaves it locked); the camera card is there
        if (keepPart('room')) {
          const { page, close } = await open(device, 'glas', '/room/hallway', { mode });
          try {
            await ev(page, () => window.__hapulseDemo.patch('lock.front_door', { attributes: { code_format: '^\\d{4}$' } }));
            await sleep(200);
            await page.locator('.room-page .g-rtile[data-entity="lock.front_door"]').click();
            await page.locator('.modal-panel .lock-card__btn').first().click();
            await sleep(300);
            await settleAnimations(page);
            const code = await page.locator('.lock-confirm__code').filter({ visible: true }).count();
            await page.keyboard.press('Escape');
            await sleep(300);
            const s1 = (await entity(page, 'lock.front_door')).state;
            const camera = await page.locator('.room-page .camera-card').filter({ visible: true }).count();
            const ok = code === 1 && s1 === 'locked' && camera >= 1;
            res[`${device}-room-hallway`] = { ok, code, lock: s1, camera };
          } catch (e) {
            res[`${device}-room-hallway`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }

        // button and vacuum (the demo has none: two are placed in the living room)
        if (keepPart('room')) {
          const { page, close } = await open(device, 'glas', '/room/living_room', { mode });
          try {
            await ev(page, () => {
              const d = window.__hapulseDemo;
              d.patch('button.doorbell', { state: 'unknown', attributes: { friendly_name: 'Doorbell' } });
              d.patch('vacuum.robo', { state: 'docked', attributes: { friendly_name: 'Robo', battery_level: 80 } });
              d.placeEntity('button.doorbell', 'living_room');
              d.placeEntity('vacuum.robo', 'living_room');
            });
            await sleep(400);
            // the button's tile presses it and pulses once, without a state (the time it last ran); the vacuum's opens it
            const bell = page.locator('.room-page .g-rtile[data-entity="button.doorbell"]');
            const presses = await watchCalls(page, 'button.doorbell');
            await bell.click();
            await sleep(100);
            const button = { calls: await presses.stop(), pulse: await bell.getAttribute('data-pulse'), state: await bell.locator('.g-device__state').count() };
            await page.locator('.room-page .g-rtile[data-entity="vacuum.robo"]').click();
            await page.waitForSelector('.modal-panel .vacuum-card', { timeout: 3000 });
            const vac = await ev(page, () => {
              const card = document.querySelector('.modal-panel .vacuum-card');
              return { state: card.querySelector('.vacuum-card__state')?.textContent.trim(),
                buttons: [...card.querySelectorAll('.vacuum-card__btn')].map((b) => b.getAttribute('aria-label')) };
            });
            await page.locator('.modal-panel .vacuum-card__btn--start').first().click();
            const ok = button.calls <= 1 && button.pulse === 'a' && button.state === 0 && !!vac.state && vac.buttons.length >= 1 && vac.buttons.every(Boolean);
            res[`${device}-room-button-vacuum`] = { ok, button, vacuum: vac };
          } catch (e) {
            res[`${device}-room-button-vacuum`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }

        // Security H: the hero by alarm state (demo control), the alarm list's row that stands out; a mode reaches the code
        // pad (Escape leaves the state), without a code one tap switches; there is no "unlock all", "lock all"
        // locks; the garage's "open all" asks, "close all" closes; the camera badge, people, doors, windows and motion
        if (keepPart('security')) {
          const { page, close } = await open(device, 'glas', '/security', { mode });
          try {
            const ALARM = 'alarm_control_panel.home';
            const patch = (id, v) => ev(page, ([i, x]) => window.__hapulseDemo.patch(i, x), [id, v]);
            const waitFor = (fn, a, timeout = 3000) => page.waitForFunction(fn, a, { timeout }).then(() => true, () => false);
            const tok = (n) => ev(page, (name) => {
              const d = document.createElement('div');
              d.style.color = `var(${name})`;
              document.body.appendChild(d);
              const v = getComputedStyle(d).color;
              d.remove();
              return v;
            }, n);
            const [label, green, red, actDel, onBadge] = [await tok('--g-label'), await tok('--g-green-ink'),
              await tok('--g-red-ink'), await tok('--g-act-del'), await tok('--g-on-badge')];
            // the demo's hallway motion burst writes its snapshot back after 3 s and would undo a patch made meanwhile:
            // without the sensor there is no burst (drop, wait a pending one out, drop again; it returns for the badge)
            const HALL = 'binary_sensor.hallway_motion';
            const hall = await entity(page, HALL);
            await patch(HALL, null);
            await sleep(3200);
            await patch(HALL, null);

            // the hero's word in the colour of its state
            const hero = {};
            for (const [st, want] of [['disarmed', label], ['armed_home', green], ['armed_away', green], ['armed_night', green],
              ['armed_vacation', green], ['arming', label], ['pending', red], ['triggered', red]]) {
              await patch(ALARM, { state: st });
              await sleep(200);
              hero[st] = (await ev(page, () => {
                const e = document.querySelector('.security-page .security-hero-card .g-tafel__title');
                return e && getComputedStyle(e).color;
              })) === want;
            }
            // the one row that stands out: the mode the panel is in, or disarming while it arms or has gone off
            const rows = {};
            for (const [st, want] of [['disarmed', 'disarm calm'], ['armed_night', 'night armed'], ['arming', 'disarm urged'],
              ['triggered', 'disarm urged'], ['unavailable', '']]) {
              await patch(ALARM, { state: st });
              await sleep(200);
              rows[st] = (await ev(page, () => [...document.querySelectorAll('.security-page .alarm-btn[data-marked]')]
                .map((b) => `${/alarm-btn--(home|away|night|vacation|disarm)/.exec(b.className)[1]} ${b.dataset.marked}`).join())) === want;
            }
            const rowsOk = Object.values(rows).every(Boolean);
            await patch(ALARM, { state: 'disarmed' });
            await sleep(200);

            // a mode with a code: the pad, its dots, Escape changes nothing
            const modeBtn = (key) => page.locator('.security-page .alarm-btn', { hasText: DE[key] }).first();
            await modeBtn('security.alarmPanel.action.armAway').click();
            await sleep(300);
            await settleAnimations(page);
            const pad = await ev(page, () => {
              const d = [...document.querySelectorAll('[role="dialog"]')].find((x) => x.querySelector('.numpad-modal'));
              return d ? { keys: d.querySelectorAll('.numpad-key').length, text: d.textContent.slice(0, 60) } : null;
            });
            for (const k of ['1', '2', '3']) await page.locator('.numpad-modal .numpad-key', { hasText: k }).first().click();
            const dots = await ev(page, () => document.querySelectorAll('.numpad-modal .numpad-modal__dot--filled').length);
            await page.keyboard.press('Escape');
            await sleep(300);
            await settleAnimations(page);
            const padLeft = { state: (await entity(page, ALARM)).state, open: await page.locator('.numpad-modal').count() };
            // without a code one tap arms
            await patch(ALARM, { attributes: { code_format: null } });
            await sleep(200);
            const aw = await watchCalls(page, ALARM);
            await modeBtn('security.alarmPanel.action.armHome').click();
            await sleep(400);
            const direct = { calls: await aw.stop(), state: (await entity(page, ALARM)).state };
            const alarmOk = !!pad && pad.keys === 12 && pad.text.includes(DE['security.alarmPanel.action.armAway']) && dots === 3
              && padLeft.state === 'disarmed' && padLeft.open === 0 && direct.calls === 1 && direct.state === 'armed_home';

            // locks: a second one; there is no "unlock all" (a door opener looks like any lock), "lock all" locks both
            // without a question
            await patch('lock.front_door', { state: 'unlocked' });
            await patch('lock.back_door', { state: 'unlocked', attributes: { friendly_name: 'Back Door Lock' } });
            await sleep(300);
            const lockStates = async () => [(await entity(page, 'lock.front_door')).state, (await entity(page, 'lock.back_door')).state].join();
            const l1 = await lockStates();
            const lockButtons = await page.locator('.security-page .locks-section-card__controls button').allInnerTexts();
            await page.locator('.security-page .locks-section-card__ctrl-btn--lock').click();
            await sleep(500);
            const l2 = { states: await lockStates(), asked: await page.locator('.lock-confirm__text').count() };
            const locksOk = l1 === 'unlocked,unlocked' && lockButtons.length === 1 && lockButtons[0].trim() === DE['security.locks.lockAll']
              && l2.states === 'locked,locked' && l2.asked === 0;

            // garage: "open all" asks (Escape keeps it closed), "close all" closes an open door at once
            await page.locator('.security-page .garage-section-card__ctrl-btn--open').click();
            await sleep(300);
            await settleAnimations(page);
            const gAsked = await page.locator('.garage-confirm__text').filter({ visible: true }).count();
            await page.keyboard.press('Escape');
            await sleep(300);
            await settleAnimations(page);
            const g1 = (await entity(page, 'cover.garage_door')).state;
            await patch('cover.garage_door', { state: 'open', attributes: { current_position: 100 } });
            await sleep(300);
            await page.locator('.security-page .garage-section-card__ctrl-btn--close').click();
            await sleep(400);
            const g2 = (await entity(page, 'cover.garage_door')).state;
            const garageOk = gAsked === 1 && g1 === 'closed' && g2 === 'closed';

            // the camera badge: a capsule in actDel with the badge colour, sentence case
            await patch(HALL, { state: 'on', attributes: hall.attributes });
            const shown = await waitFor(() => !!document.querySelector('.security-page .camera-tile__motion-badge'));
            const badge = shown ? await ev(page, () => {
              const b = document.querySelector('.security-page .camera-tile__motion-badge');
              const cs = getComputedStyle(b);
              return { text: b.innerText.trim(), bg: cs.backgroundColor, color: cs.color, radius: parseFloat(cs.borderRadius) };
            }) : null;
            const badgeOk = !!badge && badge.bg === actDel && badge.color === onBadge && badge.radius >= 10
              && badge.text === DE['security.sensor.motion'];

            // people, doors, windows and motion with their rows
            const lists = await ev(page, () => {
              const names = (sel) => [...document.querySelectorAll(sel)].filter((e) => e.getClientRects().length).map((e) => e.textContent.trim());
              return {
                people: names('.security-page .people-list__name'),
                sensors: [...document.querySelectorAll('.security-page .sensor-section-card')].map((c) => ({
                  title: c.querySelector('.sensor-section-card__title')?.textContent.trim(),
                  rows: [...c.querySelectorAll('.motion-list__row')].map((r) => `${r.querySelector('.motion-list__name')?.textContent.trim()}|${r.querySelector('.motion-list__pill')?.textContent.trim()}`),
                })),
              };
            });
            const titles = lists.sensors.map((x) => x.title);
            const listsOk = lists.people.length >= 2 && ['doors', 'windows', 'motion'].every((k) => titles.includes(DE[`security.section.label.${k}`]))
              && lists.sensors.every((x) => x.rows.length >= 1 && x.rows.every((r) => !r.endsWith('|') && !r.startsWith('|')));

            const ok = Object.values(hero).every(Boolean) && rowsOk && alarmOk && locksOk && garageOk && badgeOk && listsOk;
            res[`${device}-security`] = { ok, hero, rows, pad, dots, padLeft, direct, locks: [l1, lockButtons, l2],
              garage: [gAsked, g1, g2], badge, lists };
          } catch (e) {
            res[`${device}-security`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }

        // Pool K: the hero's word and the rings in their Glas colours (K99; the battery's charge green, its chip
        // plain without a free run — the demo has no grid meter —, the filter time teal before its target); the sun row's stepper writes the
        // threshold, the filter time's steppers the target and "done by", the battery's "on from" its helper (F78),
        // "Stopp" the automatic mode; the schedule: the ring's start knob moved by 5 min (and its arc there and back) and saved sends scheduler.edit with the new
        // switch point; a figure opens its detail; the restart asks first (Escape: nothing is sent, the danger button
        // presses). The demo applies none of these calls: they are read from its call log (demoCalls.ts).
        if (keepPart('pool')) {
          const { page, close } = await open(device, 'glas', '/pool', { mode });
          try {
            const calls = () => ev(page, () => window.__hapulseDemo.calls().map(({ domain, service, data, target }) => ({ domain, service, data, target })));
            const clear = () => ev(page, () => window.__hapulseDemo.clearCalls());
            const tok = (n) => ev(page, (name) => {
              const d = document.createElement('div');
              d.style.color = `var(${name})`;
              document.body.appendChild(d);
              const v = getComputedStyle(d).color;
              d.remove();
              return v;
            }, n);
            // sun & battery and the schedule open from the filter time card's "Details" (a window, F78)
            const openDetails = async () => {
              const row = page.locator('.pool-card__link');
              await row.evaluate((e) => e.scrollIntoView({ block: 'center', behavior: 'instant' }));
              await row.click();
              await sleep(400);
              await settleAnimations(page);
            };
            const closeDetails = async () => {
              await page.keyboard.press('Escape');
              await sleep(400);
              await settleAnimations(page);
            };
            await openDetails();
            const folded = (await page.locator('[role="dialog"] .pool-battery').count()) === 1 ? 'true' : 'false';
            const look = await ev(page, () => {
              const cs = (sel, prop) => {
                const e = document.querySelector(sel);
                return e ? getComputedStyle(e)[prop] : null;
              };
              return {
                running: !!document.querySelector('.pool-hero--running'),
                status: cs('.pool-hero__status', 'color'),
                track: cs('.pool-battery .pool-gauge__track', 'stroke'),
                manualTrack: cs('.pool-manual .pool-gauge__track', 'stroke'),
                solar: cs('.pool-battery .pool-gauge__value', 'stroke'),
                solarText: cs('.pool-battery .pool-gauge__primary', 'color'),
                freeRun: !!document.querySelector('.pool-battery .pool-chip--positive'),
                target: cs('.pool-target .pool-gauge__value', 'stroke'),
                targetText: cs('.pool-target .pool-gauge__primary', 'color'),
                noMeter: !!document.querySelector('.pool-block:has(.pool-battery) > .pool-note'),
                manual: cs('.pool-manual .pool-gauge__value', 'stroke'),
                manualText: cs('.pool-manual .pool-gauge__primary', 'color'),
              };
            });
            const [tealInk, fill2, green, label, teal] = [await tok('--g-teal-ink'), await tok('--g-fill-2'), await tok('--g-green'),
              await tok('--g-label'), await tok('--g-teal')];
            const colours = folded === 'true' && look.running && look.status === tealInk && look.track === fill2 && look.manualTrack === fill2 && !look.freeRun
              && look.noMeter && look.solar === green && look.solarText === label && look.target === teal && look.targetText === tealInk
              && look.manual === teal && look.manualText === tealInk;

            // a stepper's button writes its helper (the demo applies none: one call each in its log)
            const press = async (sel, n) => {
              await clear();
              const b = page.locator(sel).nth(n);
              await b.evaluate((e) => e.scrollIntoView({ block: 'center', behavior: 'instant' }));
              await b.click();
              await sleep(200);
              const c = await calls();
              return c.length === 1 ? c[0] : { count: c.length };
            };
            const sun = await press('.pool-battery .pool-stepper__btn', 5);
            const onFrom = await press('.pool-battery .pool-stepper__btn', 0);
            await closeDetails();
            const goal = await press('.pool-target .pool-stepper__btn', 1);
            const finish = await press('.pool-target .pool-stepper__btn', 3);
            const set = (c, domain, service, key, value, entity) => !!c && c.domain === domain && c.service === service
              && !!c.data && c.data[key] === value && !!c.target && c.target.entity_id === entity;
            const stepperOk = set(sun, 'input_number', 'set_value', 'value', 450, 'input_number.schwellwert_poolpumpe_solarleistung')
              && set(goal, 'input_number', 'set_value', 'value', 8.5, 'input_number.poolpumpe_tagesziel')
              && set(finish, 'input_datetime', 'set_datetime', 'time', '20:30:00', 'input_datetime.poolpumpe_tagesziel_fertig_bis')
              && set(onFrom, 'input_number', 'set_value', 'value', 85, 'input_number.poolpumpe_akku_uberschuss_ab');
            const stepper = { sun, goal, finish, onFrom };

            // "Stopp" while the manual run is on: back to Automatik
            await clear();
            await page.locator('.pool-manual .pool-manual__action').click();
            await sleep(200);
            const stop = await calls();
            const stopOk = stop.length === 1 && stop[0].domain === 'input_select' && stop[0].service === 'select_option'
              && stop[0].data.option === 'Automatik' && stop[0].target.entity_id === 'input_select.modus_poolpumpe';

            // the schedule (the shared period editor, glas/pool-zeiten/PLAN.md): the ring's start knob at 12:00 moved
            // to 12:05 with a key and saved with ✓ sends scheduler.edit with the new switch point and closes the window
            await openDetails();
            await page.locator('.pool-schedule__edit').click();
            await sleep(400);
            await settleAnimations(page);
            const knob = page.locator('[role="dialog"] .sched-ring__knob--from');
            await knob.evaluate((e) => e.scrollIntoView({ block: 'center', behavior: 'instant' }));
            await settleAnimations(page);
            const h0 = Number(await knob.getAttribute('aria-valuenow'));
            await knob.focus();
            await page.keyboard.press('ArrowRight');
            await sleep(200);
            const moved = {
              now: Number(await knob.getAttribute('aria-valuenow')),
              time: await page.locator('[role="dialog"] .sched__input').first().inputValue(),
              tone: await ev(page, () => getComputedStyle(document.querySelector('[role="dialog"] .sched-ring__arc--selected')).stroke),
            };
            // the arc dragged a quarter turn on moves the run as a whole, by six hours; dragged back it is where it was
            const drag = async (from, to) => {
              const at = await ev(page, (ms) => {
                const b = document.querySelector('[role="dialog"] .sched-ring').getBoundingClientRect();
                const r = (b.width * 120) / 310;
                return ms.map((m) => [b.left + b.width / 2 + r * Math.sin((m / 720) * Math.PI), b.top + b.height / 2 - r * Math.cos((m / 720) * Math.PI)]);
              }, [from, (from + to) / 2, to]);
              await page.mouse.move(...at[0]);
              await page.mouse.down();
              await page.mouse.move(...at[1], { steps: 6 });
              await page.mouse.move(...at[2], { steps: 6 });
              await page.mouse.up();
              return ev(page, () => [...document.querySelectorAll('[role="dialog"] .sched__input')].map((i) => i.value).join('-'));
            };
            moved.arc = [await drag(780, 1140), await drag(1140, 780)];
            await clear();
            await page.locator('[role="dialog"] .g-sched-done').click();
            await sleep(500);
            await settleAnimations(page);
            const saved = await calls();
            const edit = saved[0];
            const slot = edit && Array.isArray(edit.data.timeslots) ? edit.data.timeslots.find((s) => s.start === '12:05') : null;
            const scheduleOk = h0 === 720 && moved.now === 725 && moved.time === '12:05' && moved.arc.join() === '18:05-20:00,12:05-14:00' && moved.tone === (await tok('--g-teal'))
              && saved.length === 1
              && edit.domain === 'scheduler' && edit.service === 'edit' && edit.data.entity_id === 'switch.schedule_zeitplan_poolpumpe'
              && !!slot && slot.actions[0].service === 'input_boolean.turn_on' && Array.isArray(edit.data.weekdays) && edit.data.weekdays.length > 0
              && (await page.locator('[role="dialog"] .sched').count()) === 0;

            await closeDetails();

            // a figure opens its detail (the inspector from 1100 px, the sheet on the phone)
            const tile = page.locator('.pool-data button.pool-row').first();
            await tile.evaluate((e) => e.scrollIntoView({ block: 'center', behavior: 'instant' }));
            await tile.click();
            await sleep(400);
            await settleAnimations(page);
            const detail = await ev(page, () => {
              const p = [...document.querySelectorAll('[role="dialog"]')].find((d) => !d.closest('.g-sheet-ghost'));
              const hd = p && p.querySelector('.g-sheet-header');
              return hd ? { pres: p.parentElement.getAttribute('data-g-pres'), title: (hd.querySelector('.g-sheet-header__title') || {}).textContent } : null;
            });
            const detailOk = !!detail && detail.title === 'Laufzeit Poolpumpe Heute' && detail.pres === (device === 'desktop' ? 'inspector' : 'sheet');
            await page.keyboard.press('Escape');
            await sleep(400);
            await settleAnimations(page);

            // the restart: asks, Escape sends nothing, the danger button presses
            await clear();
            const restart = page.locator('.pool-row--danger');
            await restart.evaluate((e) => e.scrollIntoView({ block: 'center', behavior: 'instant' }));
            await restart.click();
            await sleep(300);
            await settleAnimations(page);
            const question = await ev(page, () => document.querySelector('[role="dialog"] .g-confirm__text')?.textContent.trim());
            await page.keyboard.press('Escape');
            await sleep(300);
            await settleAnimations(page);
            const afterEsc = { calls: (await calls()).length, open: await page.locator('.g-confirm__text').count() };
            await restart.click();
            await sleep(300);
            await settleAnimations(page);
            await page.locator('[role="dialog"] .g-confirm__actions .btn--danger').click();
            await sleep(300);
            const pressed = await calls();
            const restartOk = question === DE['pool.admin.restartConfirm'] && afterEsc.calls === 0 && afterEsc.open === 0 && pressed.length === 1
              && pressed[0].domain === 'button' && pressed[0].service === 'press' && pressed[0].target.entity_id === 'button.poolpumpe_esppoolpumpe_geraeteneustart';

            const ok = colours && stepperOk && stopOk && scheduleOk && detailOk && restartOk;
            res[`${device}-pool`] = { ok, colours: colours ? 'ok' : look, stepper: stepperOk || stepper, stop: stopOk || stop,
              schedule: scheduleOk || { h0, moved, saved }, detail, restart: restartOk || { question, afterEsc, pressed } };
          } catch (e) {
            res[`${device}-pool`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }

        // Energy N (since draft v5, plan glas/energie-neu/umsetzung): on a fixed date the hero's consumption, comparison
        // and amounts (the solar yield as the line under the consumption), the big shares, the share rows, the bars of "Consumption" and "Solar" (their heights and
        // parts), "Now" (sentence, nodes, bands) and "Battery" (state line, chart), devices and water; in Glas the chart
        // grey, green and yellow, the flow's columns and the battery ring in their colours, 24 columns of today at most 14 wide, the
        // device bars orange; every card in the picture, no value cut, the page no wider than the window; the hero does not
        // tint under the pointer (desktop); the loading line 15/20 label2.
        if (keepPart('energy')) {
          const texts = (page) => ev(page, () => {
            const txt = (e) => (e ? e.textContent.replace(/\s+/g, ' ').trim() : null);
            const flat = (e) => (e ? e.textContent.replace(/\s+/g, '') : null);
            const all = (sel) => [...document.querySelectorAll(sel)].map(txt);
            const styles = (sel) => [...document.querySelectorAll(sel)].map((e) => e.getAttribute('style'));
            const bars = (card) => [...document.querySelectorAll(`${card} .en-chart__bar`)].map((b) => {
              const col = b.querySelector('.en-chart__col');
              if (!col) return b.querySelector('.en-chart__stub') ? 'stub' : 'empty';
              return `${col.style.height}:${[...col.children].map((p) => `${p.className.replace(/.*--/, '')}=${p.style.flexGrow}`).join(',')}`;
            });
            // the hero's amounts without the solar yield (Glas: the line under the consumption), spaces removed
            const cells = [...document.querySelectorAll('.energy-stat, .energy-hero .g-tafel__cell')]
              .filter((e) => !e.querySelector('.lucide-sun')).map(flat).sort();
            const solarTile = [...document.querySelectorAll('.energy-stat')].find((e) => e.querySelector('.lucide-sun'));
            return {
              figure: txt(document.querySelector('.energy-hero__primary-value, .energy-hero .g-tafel__total-value')),
              label: txt(document.querySelector('.energy-hero__primary-label, .energy-hero .g-tafel__total-label')),
              compare: txt(document.querySelector('.energy-hero__compare, .energy-hero .g-tafel__compare')),
              cells,
              pv: solarTile ? txt(solarTile.querySelector('.energy-stat__value')) : txt(document.querySelector('.energy-hero .g-tafel__pv-value')),
              bigs: all('.en-big'),
              shares: all('.en-shares__row'),
              usage: bars('.en-card--usage'),
              solar: bars('.en-card--solar'),
              nowSay: all('.en-now__say'),
              nowNodes: all('.en-now__node'),
              bands: document.querySelectorAll('.en-now__band').length,
              batSub: all('.en-bat__sub'),
              batChart: [...document.querySelectorAll('.en-bat__chart')].map((e) => e.getAttribute('aria-label')),
              foot: all('.en-chart__foot'),
              devices: all('.energy-device'),
              deviceBars: styles('.energy-device__bar'),
              heads: all('.energy-card__sub'),
              sections: [...document.querySelectorAll('.energy-page .overview-grid [data-section]')].map((e) => e.dataset.section),
            };
          });
          const { page, close } = await open(device, 'glas', '/energy', { mode, fixedTime: ENERGY_AT });
          try {
            await page.waitForSelector('.energy-hero .g-tafel__compare', { timeout: 5000 }).catch(() => {});
            const glasTexts = await texts(page);
            const look = await ev(page, () => {
              const tok = (n, prop = 'backgroundColor') => {
                const d = document.createElement('div');
                d.style[prop === 'color' ? 'color' : 'background'] = `var(${n})`;
                document.body.appendChild(d);
                const v = getComputedStyle(d)[prop];
                d.remove();
                return v;
              };
              const bg = (e) => getComputedStyle(e).backgroundColor;
              const each = (sel, fn) => [...document.querySelectorAll(sel)].every(fn);
              const cols = [...document.querySelectorAll('.en-card--usage .en-chart__col')];
              const fig = getComputedStyle(document.querySelector('.energy-hero .g-tafel__total-value'));
              // values: a block that clips (ellipsis) must not; an inline value must stay inside its card
              const cut = [...document.querySelectorAll('.energy-page :is(.g-tafel__total-value, .g-tafel__value, .g-tafel__label-text, .g-tafel__pv, .g-tafel__compare, .en-big, .en-shares__row, .en-chart__tick, .en-chart__foot, .en-now__say, .en-now__node, .en-bat__sub, .energy-device__value, .energy-card__sub)')]
                .filter((e) => {
                  const card = e.closest('.card') || e.closest('[data-section]');
                  const r = e.getBoundingClientRect();
                  const c = card.getBoundingClientRect();
                  const clipped = getComputedStyle(e).display !== 'inline' && e.scrollWidth > e.clientWidth + 0.5;
                  return clipped || r.right > c.right + 0.5 || r.left < c.left - 0.5;
                }).map((e) => e.className);
              const out = [...document.querySelectorAll('.energy-page .overview-grid [data-section]')]
                .filter((e) => { const r = e.getBoundingClientRect(); return r.width < 1 || r.left < -0.5 || r.right > innerWidth + 0.5; })
                .map((e) => e.dataset.section);
              // the loading line (the first load only, a moment): its rule, read on a copy
              const box = document.createElement('div');
              box.className = 'page energy-page';
              box.innerHTML = '<p class="energy-page__loading">x</p>';
              document.body.appendChild(box);
              const ld = getComputedStyle(box.firstChild);
              const loading = `${ld.fontSize}/${ld.lineHeight}` === '15px/20px' && ld.color === tok('--g-label-2', 'color');
              box.remove();
              return {
                grid: each('.en-chart__part--grid, .en-dot--grid', (e) => bg(e) === tok('--g-chart-netz')),
                battery: each('.en-chart__part--battery, .en-dot--battery', (e) => bg(e) === tok('--g-chart-battery')),
                solar: each('.en-chart__part--solar, .en-dot--solar', (e) => bg(e) === tok('--g-chart-solar')),
                // "Now" in Glas is the house (EnergyNowHouse.tsx): no bands, two wires in the colour of their source
                // (12:30: solar into battery and grid), each with moving dots, four labels in the corners
                house: !!document.querySelector('.energy-now .g-house[role="img"]')
                  && document.querySelectorAll('.energy-now .en-now__band').length === 0
                  && document.querySelectorAll('.energy-now .g-house__wire').length === 2
                  && each('.energy-now .g-house__wire.g-house__line--solar', (e) => getComputedStyle(e).stroke === tok('--g-chart-solar', 'color'))
                  && document.querySelectorAll('.energy-now .g-house__wire.g-house__line--solar').length === 2
                  && [...document.querySelectorAll('.energy-now .g-house__dots')].filter((e) => getComputedStyle(e).animationName === 'g-house-flow').length === 2
                  && document.querySelectorAll('.energy-now .g-house__lbl').length === 4
                  && document.querySelectorAll('.energy-now .g-house__panel--lit').length === 8,
                ring: each('.en-bat__ring-fill', (e) => getComputedStyle(e).stroke === tok('--g-chart-battery'))
                  && each('.en-bat__line', (e) => getComputedStyle(e).stroke === tok('--g-green-ink')),
                bars: document.querySelectorAll('.en-card--usage .en-chart__bar').length,
                widths: [...new Set(cols.map((e) => Math.round(e.getBoundingClientRect().width)))],
                // every column filled by its parts from the base up, also below 1 kWh (fractional flex-grow left it hollow)
                hollow: [...document.querySelectorAll('.energy-page .en-chart__col')].filter((c) => {
                  const kids = [...c.children];
                  const gap = parseFloat(getComputedStyle(c).rowGap) || 0;
                  const sum = kids.reduce((a, k) => a + k.getBoundingClientRect().height, 0) + gap * (kids.length - 1);
                  // empty space left in the column (a 2-px column of three parts is all gaps, not hollow)
                  return sum < c.getBoundingClientRect().height - 0.5;
                }).length,
                deviceBars: each('.energy-device__bar', (e) => bg(e) === tok('--g-prominent')),
                figure: `${fig.fontWeight} ${fig.fontSize}/${fig.lineHeight}`, figureColor: fig.color === tok('--g-label', 'color'),
                // the tafel's cells: no tile of their own (the card's colour), the symbol bare
                tiles: each('.energy-hero .g-tafel__cell', (e) => bg(e) === 'rgba(0, 0, 0, 0)'),
                icons: each('.energy-hero .g-tafel__label > svg', (e) => Math.round(e.getBoundingClientRect().width) === 15),
                cut, out, wide: document.documentElement.scrollWidth > innerWidth, loading,
              };
            });
            let hover = null;
            if (device === 'desktop') {
              const hero = page.locator('.energy-hero');
              const b = await hero.boundingBox();
              await page.mouse.move(b.x + b.width - 30, b.y + b.height - 12);
              await sleep(300);
              hover = await ev(page, () => {
                const d = document.createElement('div');
                d.style.background = 'var(--bg-card)';
                document.body.appendChild(d);
                const want = getComputedStyle(d).backgroundColor;
                d.remove();
                return getComputedStyle(document.querySelector('.energy-hero')).backgroundColor === want;
              });
              await page.mouse.move(0, 0);
            }
            // the house shows the same nodes as the bands, in its corners' order; it has no bands
            const ok = glasTexts.sections.join() === 'hero,now,battery,usage,solar,devices,water' && glasTexts.usage.length === 24
              && glasTexts.compare !== null && glasTexts.pv !== null && glasTexts.bigs.length === 3
              && glasTexts.nowSay.length === 1 && glasTexts.nowNodes.length === 4 && glasTexts.bands === 0
              && glasTexts.batSub.length === 1 && look.grid && look.battery && look.solar && look.house && look.ring && look.bars === 24 && look.widths.length === 1 && look.widths[0] <= 14 && look.hollow === 0
              && look.deviceBars && look.figure === '600 34px/41px' && look.figureColor && look.tiles && look.icons
              && look.cut.length === 0 && look.out.length === 0 && !look.wide && look.loading && hover !== false;
            res[`${device}-energy`] = { ok, ...(ok ? {} : { glas: glasTexts }), look, hover };
          } catch (e) {
            res[`${device}-energy`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }

        // Music: each step sends its call and changes the page — the head's transport, mute, source, seek and volume (keys);
        // another player's play and choosing it, which then has the head; a room's mute and volume; shuffle, repeat, playing
        // together and moving the music in "Wo soll es spielen?"; the queue's window: removing and dragging a title; the
        // library's favourites, search, a title's menu (Escape), playing a tile, and all albums with the way back. Then the
        // three lines dragged: one call each, when the finger lifts.
        if (keepPart('music')) {
          const calls = (page) => ev(page, () => window.__hapulseDemo.calls().map(({ domain, service, data, target }) => ({ domain, service, data, target })));
          const clear = (page) => ev(page, () => window.__hapulseDemo.clearCalls());
          const texts = (page, sel) => ev(page, (s) => [...document.querySelectorAll(s)].filter((e) => e.getClientRects().length)
            .map((e) => e.textContent.replace(/\s+/g, ' ').trim()), sel);
          const show = async (page, sel, nth = 0) => {
            const loc = page.locator(sel).filter({ visible: true }).nth(nth);
            await loc.evaluate((e) => e.scrollIntoView({ block: 'center', behavior: 'instant' }));
            await settleAnimations(page);
            return loc;
          };
          const runMusic = async (page) => {
            const steps = {};
            const tap = async (sel, nth) => {
              await (await show(page, sel, nth)).click({ timeout: 2500 });
              await sleep(250);
              await settleAnimations(page);
            };
            const keys = async (sel, n) => {
              await (await show(page, sel)).focus();
              for (let k = 0; k < n; k++) {
                await page.keyboard.press('ArrowRight');
                await sleep(60);
              }
              await sleep(250);
            };
            const escape = async () => {
              await page.keyboard.press('Escape');
              await sleep(250);
              await settleAnimations(page);
            };
            const step = async (name, fn, dom) => {
              await clear(page);
              await fn();
              const sent = (await calls(page)).map((c) => `${c.service} ${JSON.stringify(c.target || {})} ${JSON.stringify(c.data || {})}`);
              steps[name] = { sent, ...(dom ? { dom: await dom() } : {}) };
            };
            const HEAD = '.g-mus-head';
            const MENU = '.g-hmenu__item';
            const QUEUE = '.g-mus-queue .g-mus-section .g-mus-title';
            const place = async () => (await texts(page, '.g-mus-pill--place'))[0];
            const title = async () => (await texts(page, `${HEAD} .g-mus-head__title`))[0];
            const tiles = () => texts(page, '[data-music="playlist"] .g-mus-tile__name');
            const queued = () => texts(page, `${QUEUE} .g-mus-title__name`);
            const label = (key) => `${HEAD} [aria-label="${DE[key]}"]`;

            await step('start', async () => {}, async () => ({ place: await place(), title: await title(), tiles: await tiles() }));
            await step('previous', () => tap(label('music.control.previous')));
            await step('next', () => tap(label('music.control.next')));
            await step('pause', () => tap(`${HEAD} .g-mus-bigplay`), () => page.locator(`${HEAD} .g-mus-bigplay`).getAttribute('aria-label'));
            await step('mute', () => tap(`${HEAD} .g-mus-volume__mute`));
            await step('source', async () => {
              await tap('.g-mus-pill:not(.g-mus-pill--place)');
              await tap(MENU, 1);
            });
            await step('volume', () => keys(`${HEAD} .g-mus-volume .g-mus-line`, 2));
            await step('seek', () => keys('.g-mus-time .g-mus-line', 2));
            await step('playerPlay', () => tap('[data-music="players"] .g-mus-play'), place);
            await step('zoneMute', () => tap('.g-mus-zone .g-mus-volume__mute'));
            await step('zoneVolume', () => keys('.g-mus-zone .g-mus-line', 2));
            let picked = '';
            await step('playerChosen', async () => {
              const at = (await texts(page, '[data-music="players"] .g-mus-row__name')).indexOf('Bedroom Speaker');
              picked = at < 0 ? await place() : 'Bedroom Speaker'; // it may have the head already, since it plays
              if (at >= 0) await tap('[data-music="players"] .g-mus-row__main', at);
            }, place);
            await step('shuffle', () => tap('.g-mus-transport__side', 0), () => page.locator('.g-mus-transport__side').first().getAttribute('aria-pressed'));
            await step('repeat', () => tap('.g-mus-transport__side', 1), () => page.locator('.g-mus-transport__side').last().getAttribute('aria-pressed'));
            await step('together', async () => {
              await tap('.g-mus-pill--place');
              await tap('.g-mus-places [role="checkbox"]', 1);
            }, async () => {
              const on = await page.locator('.g-mus-places [role="checkbox"][aria-checked="true"]').count();
              await escape();
              return { on, place: await place() };
            });
            await step('queue', () => tap('[data-music="queue"] .g-mus-more'), queued);
            await step('queueRemove', async () => {
              const row = await show(page, '.g-mus-title--movable');
              await row.hover();
              if (device === 'desktop') await row.locator('.g-mus-title__remove').click({ timeout: 2500 });
              else await row.locator('.g-mus-title__remove').evaluate((e) => e.click()); // a finger swipes the row (gestures)
              await sleep(300);
              await settleAnimations(page);
            }, queued);
            // the first title that can move, dragged by its grip below the next one (the pointer sensor starts after 6 px)
            await step('queueMove', async () => {
              const g = await (await show(page, '.g-mus-title__grip')).boundingBox();
              const next = await page.locator('.g-mus-title--movable').nth(1).boundingBox();
              const [x, y] = [g.x + g.width / 2, g.y + g.height / 2];
              const ty = next.y + next.height * 0.75;
              await page.mouse.move(x, y);
              await page.mouse.down();
              for (let k = 1; k <= 8; k++) {
                await page.mouse.move(x, y + ((ty - y) * k) / 8);
                await sleep(30);
              }
              await sleep(150);
              await page.mouse.up();
              await sleep(400);
            }, async () => {
              const names = await queued();
              await escape();
              return names;
            });
            await step('favourites', () => tap('.g-mus-star'), tiles);
            await step('favouritesOff', () => tap('.g-mus-star'), tiles);
            const search = async (text) => {
              await (await show(page, '.g-search__input')).fill(text);
              await sleep(700);
              await settleAnimations(page);
            };
            await step('search', () => search('night'), () => texts(page, '.g-mus-shelves :is(.g-mus-tile__name, .g-mus-title__name)'));
            await step('searchNone', () => search('xyz'), async () => (await texts(page, '.g-mus-shelves')).length);
            await step('searchOff', () => tap('.g-search__clear'), () => page.locator('.g-mus-head').count());
            await escape(); // the phone's field lets go
            await step('menu', () => tap('.g-mus-title__more'), () => texts(page, MENU));
            await step('menuEscape', escape, () => page.locator(MENU).count());
            await step('replace', async () => {
              await tap('.g-mus-title__more');
              await tap(MENU, 3);
            }, title);
            await step('tile', () => tap('[data-music="album"] .g-mus-tile__play', 1), title);
            await step('all', () => tap('[data-music="album"] .g-mus-more'), async () => ({ path: new URL(page.url()).pathname, n: (await texts(page, '.g-mus-grid .g-mus-tile__name')).length }));
            await step('back', () => tap('.g-set-sub__back'), async () => new URL(page.url()).pathname);
            await step('move', async () => {
              await tap('.g-mus-pill--place');
              await tap('.g-mus-places .g-mus-plain__row');
            }, place);
            return { steps, picked };
          };
          /** A line dragged from `from` to `to` (fractions of its width): the calls while the finger is down, those after it
           *  lifted, and the last one. */
          const dragCalls = async (page, sel, from, to) => {
            const line = await show(page, sel);
            const b = await line.boundingBox();
            const y = b.y + b.height / 2;
            await clear(page);
            await page.mouse.move(b.x + b.width * from, y);
            await page.mouse.down();
            for (let k = 1; k <= 6; k++) await page.mouse.move(b.x + b.width * (from + ((to - from) * k) / 6), y);
            await sleep(250);
            const during = (await calls(page)).length;
            await page.mouse.up();
            await sleep(400);
            const all = await calls(page);
            return { during, after: all.length - during, last: all.length ? all[all.length - 1].data : null, max: Number(await line.getAttribute('max')) };
          };

          let got = {};
          let drags = {};
          const { page, close } = await open(device, 'glas', '/music', { mode });
          try {
            drags = {
              seek: await dragCalls(page, '.g-mus-time .g-mus-line', 0.2, 0.6),
              volume: await dragCalls(page, '.g-mus-head .g-mus-volume .g-mus-line', 0.2, 0.7),
              zone: await dragCalls(page, '.g-mus-zone .g-mus-line', 0.2, 0.7),
            };
            await page.reload({ waitUntil: 'load' });
            await page.waitForFunction(() => document.querySelector('.g-mus-tile'));
            await sleep(300);
            await settleAnimations(page);
            got = await runMusic(page);
          } catch (e) {
            got.error = String(e.message).slice(0, 300);
          }
          await close();
          const g = got.steps || {};
          const once = { previous: 'media_previous_track', next: 'media_next_track', pause: 'media_', mute: 'volume_mute', source: 'select_source', playerPlay: 'media_',
            zoneMute: 'volume_mute', shuffle: 'shuffle_set', repeat: 'repeat_set', together: 'join', replace: 'play_media', tile: 'play_media', move: 'transfer_queue' };
          const sends = Object.entries(once).filter(([k, service]) => !(g[k] && g[k].sent.length === 1 && g[k].sent[0].startsWith(service))).map(([k]) => k);
          // two keys, two calls; what was muted sounds again with the first
          const twice = Object.entries({ seek: ['media_seek', 0], volume: ['volume_set', 1], zoneVolume: ['volume_set', 1] }).filter(([k, [service, unmuted]]) => {
            const names = g[k] ? g[k].sent.map((c) => c.split(' ')[0]) : [];
            return names.filter((n) => n === service).length !== 2 || names.filter((n) => n === 'volume_mute').length !== unmuted;
          }).map(([k]) => k);
          const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
          const rules = got.error ? {} : {
            pause: g.pause.dom === DE['music.control.play'],
            chosen: g.playerChosen.dom === got.picked && got.picked !== g.start.dom.place && g.playerChosen.sent.length === 0,
            pressed: g.shuffle.dom === 'true' && g.repeat.dom === 'true',
            together: g.together.dom.on === 2 && g.together.dom.place.endsWith('+ 1'),
            removed: g.queueRemove.dom.length === g.queue.dom.length - 1,
            moved: g.queueMove.dom.length === g.queueRemove.dom.length && !same(g.queueMove.dom, g.queueRemove.dom)
              && same([...g.queueMove.dom].sort(), [...g.queueRemove.dom].sort()),
            favourites: g.favourites.dom.length > 0 && g.favourites.dom.length < g.favouritesOff.dom.length && same(g.favouritesOff.dom, g.start.dom.tiles),
            search: g.search.dom.length > 0 && g.search.dom.every((n) => /night/i.test(n)) && g.searchNone.dom === 0 && g.searchOff.dom === 1,
            menu: same(g.menu.dom, ['playNow', 'playNext', 'addQueue', 'replaceQueue'].map((k) => DE[`music.library.${k}`])) && g.menuEscape.dom === 0,
            played: g.replace.dom !== g.tile.dom && g.tile.dom === 'Paper Planes',
            all: g.all.dom.path === '/music/album' && g.all.dom.n === 12 && g.back.dom === '/music',
            move: g.move.dom !== g.together.dom.place,
          };
          const share = (d, key) => d.last[key] / (key === 'seek_position' ? d.max : 1);
          const dragged = !got.error && Object.values(drags).every((d) => d.during === 0 && d.after === 1)
            && share(drags.seek, 'seek_position') > 0.5 && share(drags.seek, 'seek_position') < 0.7
            && share(drags.volume, 'volume_level') > 0.6 && share(drags.volume, 'volume_level') < 0.8;
          const bad = Object.keys(rules).filter((k) => !rules[k]);
          res[`${device}-music`] = { ok: !got.error && dragged && sends.length + twice.length + bad.length === 0, bad, sends, twice, steps: g,
            errors: [got.error].filter(Boolean), drags };
        }

        // Devices: the rooms as lists and as tiles, search and filters (also without a match, and back), the page of the
        // devices without a room; a device's window: a switch, the name into the detail, editing with star, eye and "hide
        // all", a thermostat's stepper, a TV's transport, blinds, the lock (unlocking asks first) and the garage door
        // (opening asks first). Then rows, tiles and controls in their measures.
        if (keepPart('devices')) {
          const texts = (page, sel) => ev(page, (s) => [...document.querySelectorAll(s)].filter((e) => e.getClientRects().length)
            .map((e) => e.textContent.replace(/\s+/g, ' ').trim()), sel);
          const settled = async (page, ms = 250) => { await sleep(ms); await settleAnimations(page); };
          const tapOn = async (page, sel, text) => {
            const loc = (text ? page.locator(sel, { hasText: text }) : page.locator(sel)).filter({ visible: true }).first();
            await loc.evaluate((e) => e.scrollIntoView({ block: 'center', behavior: 'instant' }));
            await settleAnimations(page);
            await loc.click({ timeout: 2500 });
            await settled(page);
          };
          const ROW = '.devices-page .g-sys-row';
          const names = (page) => texts(page, `${ROW} .g-sys-row__name, .device-card__name`);
          const label = (key, name) => `[role="dialog"] .device-modal [aria-label="${DE[key]}: ${name}"]`;
          const win = (page) => ev(page, () => {
            const el = document.querySelector('.modal-body .device-modal');
            if (!el) return null;
            return {
              title: document.getElementById(el.closest('[role="dialog"]')?.getAttribute('aria-labelledby') || '')?.textContent.trim(),
              sections: [...el.querySelectorAll('.g-list-head')].map((s) => s.textContent.replace(/\s+/g, ' ').trim()),
              rows: [...el.querySelectorAll('.device-entity-row')].map((r) => [r.querySelector('.device-entity-row__name').textContent.trim(),
                r.hasAttribute('data-hidden') ? 'hidden' : 'shown',
                r.querySelector('[data-kind="favorite"]')?.getAttribute('aria-pressed') === 'true' ? 'fav' : '-'].join('|')),
              hideAll: el.querySelector('.device-modal__hide-all')?.textContent.trim() ?? null,
            };
          });
          const lists = async (page) => {
            const out = {};
            const search = (q) => page.locator('.g-search__input').fill(q).then(() => settled(page));
            const choose = async (key, option) => {
              await tapOn(page, '.g-hmenu__btn');
              await tapOn(page, `.g-hmenu__item[data-key="${key}"]`);
              await tapOn(page, '.g-hmenu__item[role="menuitemradio"]', option);
            };
            const view = async (key) => { await tapOn(page, '.g-hmenu__btn'); await tapOn(page, '.g-hmenu__item[role="menuitemradio"]', DE[key]); };
            const start = await names(page);
            out.start = { n: start.length, status: (await texts(page, '.devices-hero .g-tafel__title'))[0],
              figures: (await texts(page, '.devices-hero .g-tafel__value')).map((v) => v.replace(/\D/g, '')),
              rooms: await texts(page, '.devices-page .g-list-head h2'), rest: start.at(-1) };
            await search('kitchen');
            out.search = await names(page);
            await search('zzzz');
            out.none = [...await texts(page, '.g-no-results > :is(strong, span)'), (await names(page)).length];
            await tapOn(page, '.g-no-results > button');
            out.reset = (await names(page)).length;
            await choose('room', 'Bedroom');
            out.room = await names(page);
            await choose('room', DE['devices.toolbar.allRooms']);
            await choose('integration', 'Z-Wave');
            out.integration = [await names(page), await page.locator('.g-hmenu__btn[data-active]').count()];
            await choose('integration', DE['devices.toolbar.allIntegrations']);
            out.all = (await names(page)).length;
            await view('devices.toolbar.tiles');
            out.tiles = [await page.locator('.device-card').count(), await page.locator(ROW).count()];
            await page.reload();
            await page.waitForSelector('.device-card');
            out.kept = await page.locator('.device-card').count();
            await view('devices.toolbar.list');
            out.list = [await page.locator('.device-card').count(), (await names(page)).length];
            await tapOn(page, ROW, out.start.rest);
            out.unassigned = [new URL(page.url()).pathname, await names(page)];
            await tapOn(page, '.g-set-sub__back');
            out.back = new URL(page.url()).pathname;
            const n = out.start.n;
            const some = (list) => list.length > 0 && list.length < n;
            out.ok = n > 10 && out.start.rooms.length === 7 && out.start.rest === DE['devices.card.unassigned']
              && some(out.search) && some(out.room) && some(out.integration[0]) && out.integration[1] === 1
              && out.none.join('|') === `${DE['devices.results.none']}|${DE['devices.emptyFilter']}|0` && out.reset === n && out.all === n
              && out.tiles.join() === `${n - 1},1` && out.kept === n - 1 && out.list.join() === `0,${n}`
              && out.unassigned[0] === '/devices/unassigned' && out.unassigned[1].length === 5 && out.back === '/devices';
            return out;
          };
          const windows = async (page) => {
            const out = {};
            const step = async (name, fn, dom) => {
              await ev(page, () => window.__hapulseDemo.clearCalls());
              await fn();
              const calls = await ev(page, () => window.__hapulseDemo.calls().map(({ domain, service, data, target }) => ({ domain, service, data, target })));
              out[name] = { sent: calls.map((c) => `${c.domain}.${c.service} ${JSON.stringify(c.target || {})} ${JSON.stringify(c.data || {})}`),
                dom: dom ? await dom() : null };
            };
            const openWin = (name) => tapOn(page, ROW, name);
            const shut = async () => { await page.keyboard.press('Escape'); await settled(page, 350); };
            const stored = async () => {
              const c = await customization(page);
              return [(c.favorites || []).filter((i) => /bedroom/.test(i)).length, (c.hiddenEntities || []).filter((i) => /bedroom/.test(i)).length].join();
            };
            const look = async () => ({ win: await win(page), stored: await stored() });
            const edit = (kind) => tapOn(page, `[role="dialog"] [data-kind="${kind}"]`);
            await step('open', () => openWin('Bedroom Lights'), () => win(page));
            await step('toggle', () => tapOn(page, '[role="dialog"] .device-toggle'));
            await step('detail', () => tapOn(page, '[role="dialog"] .device-entity-row__open'),
              () => ev(page, () => [...document.querySelectorAll('[role="dialog"]')].filter((d) => !d.closest('[inert]') && d.getClientRects().length).at(-1)?.querySelector('.device-modal') === null));
            await shut();
            if (!(await win(page))) await openWin('Bedroom Lights');
            await step('edit', () => tapOn(page, '[role="dialog"] .g-head-btn'), look);
            for (const [name, act] of [['fav', () => edit('favorite')], ['favOff', () => edit('favorite')], ['hide', () => edit('hide')], ['unhide', () => edit('hide')],
              ['hideAll', () => tapOn(page, '.device-modal__hide-all')], ['showAll', () => tapOn(page, '.device-modal__hide-all')]]) await step(name, act, look);
            await step('done', () => tapOn(page, '[role="dialog"] .g-head-btn'), () => win(page));
            await shut();
            out.closed = await win(page);
            await openWin('Living Room Thermostat');
            const target = (await entity(page, 'climate.living_room')).attributes.temperature;
            await step('warmer', async () => { await tapOn(page, label('devices.row.increaseAria', 'Living Room Thermostat')); await settled(page, 900); });
            await shut();
            await step('media', async () => {
              await openWin('Living Room TV');
              for (const key of ['previousAria', 'pauseAria', 'nextAria']) await tapOn(page, label(`devices.row.${key}`, 'Living Room TV'));
            });
            await shut();
            await step('blinds', async () => {
              await openWin('Bedroom Blinds');
              for (const key of ['openAria', 'stopAria', 'closeAria']) await tapOn(page, `[role="dialog"] .device-icon-btn[aria-label^="${DE[`devices.row.${key}`]}: "]`);
            });
            await shut();
            await step('lockAsk', async () => { await openWin('Front Door Lock'); await tapOn(page, '[role="dialog"] .device-row-action'); }, () => texts(page, '.lock-confirm__text'));
            await step('lockConfirm', () => tapOn(page, '.lock-confirm__actions .btn--danger'), () => texts(page, '.lock-confirm__text'));
            await shut();
            await step('garageAsk', async () => {
              await openWin('Garage Door');
              await tapOn(page, `[role="dialog"] .device-icon-btn[aria-label^="${DE['devices.row.openAria']}: "]`);
            }, () => texts(page, '.garage-confirm__text'));
            await step('garageConfirm', () => tapOn(page, '.garage-confirm__actions .btn--danger'), () => texts(page, '.garage-confirm__text'));
            await shut();
            const sent = (k, ...want) => out[k].sent.length === want.length && want.every((w, i) => out[k].sent[i].startsWith(w));
            const rows = (k, mark) => out[k].dom.win.rows.filter((r) => r.includes(mark)).length;
            out.ok = out.open.dom.title === 'Bedroom Lights' && out.open.dom.rows.length === 2 && out.open.dom.hideAll === null
              && sent('toggle', 'light.turn_') && sent('detail') && out.detail.dom === true
              && out.edit.dom.win.hideAll === DE['devices.modal.hideAllEntities']
              && rows('fav', '|fav') === 1 && out.fav.dom.stored === '1,0' && out.favOff.dom.stored === '0,0'
              && rows('hide', '|hidden') === 1 && out.hide.dom.stored === '0,1' && out.unhide.dom.stored === '0,0'
              && rows('hideAll', '|hidden') === 2 && out.hideAll.dom.stored === '0,2' && out.hideAll.dom.win.hideAll === DE['devices.modal.showAllEntities']
              && out.showAll.dom.stored === '0,0' && out.done.dom.hideAll === null && out.closed === null
              && sent('warmer', `climate.set_temperature {"entity_id":"climate.living_room"} {"temperature":${target + 0.5}}`)
              && sent('media', 'media_player.media_previous_track', 'media_player.media_pause', 'media_player.media_next_track')
              && sent('blinds', 'cover.open_cover', 'cover.stop_cover', 'cover.close_cover')
              && sent('lockAsk') && out.lockAsk.dom.length === 1 && sent('lockConfirm', 'lock.unlock') && out.lockConfirm.dom.length === 0
              && sent('garageAsk') && out.garageAsk.dom.length === 1 && sent('garageConfirm', 'cover.open_cover') && out.garageConfirm.dom.length === 0;
            return out;
          };
          /** Rows, tiles, and the window's controls: every one reaches 44 and stays inside its row. */
          const measures = async (page) => {
            const out = {};
            out.rows = await ev(page, () => {
              const box = document.querySelector('.devices-list');
              const rows = [...document.querySelectorAll('.devices-page .g-sys-row')].map((r) => r.getBoundingClientRect().height);
              const tone = getComputedStyle(document.querySelector('.g-sys-row__icon[data-tone="yellow"]')).backgroundColor;
              return { radius: getComputedStyle(box).borderTopLeftRadius, minH: Math.round(Math.min(...rows)), tone };
            });
            await tapOn(page, ROW, DE['devices.card.unassigned']);
            await tapOn(page, ROW, 'Garden Gate');
            out.window = await ev(page, () => {
              const el = document.querySelector('.modal-body .device-modal');
              const controls = [...el.querySelectorAll('.device-icon-btn, .device-row-action, .device-toggle, .device-entity-row__open, select')];
              const row = (c) => c.closest('.device-entity-row').getBoundingClientRect();
              return {
                small: controls.filter((c) => !c.matches('.device-toggle') && c.getBoundingClientRect().height < 44).map((c) => c.className),
                outside: controls.filter((c) => c.getBoundingClientRect().right > row(c).right + 0.5 || c.getBoundingClientRect().left < row(c).left).map((c) => c.className),
                cut: [...el.querySelectorAll('.device-entity-row__name')].filter((n) => n.scrollWidth > n.clientWidth + 1).map((n) => n.textContent),
                rows: Math.round(Math.min(...[...el.querySelectorAll('.device-entity-row')].map((r) => r.getBoundingClientRect().height))), n: controls.length,
              };
            });
            out.ok = out.rows.radius === '26px' && out.rows.minH >= 52 && out.rows.tone !== 'rgba(0, 0, 0, 0)'
              && out.window.n > 5 && !out.window.small.length && !out.window.outside.length && !out.window.cut.length && out.window.rows >= 48;
            return out;
          };
          for (const [name, run_] of [['lists', lists], ['windows', windows], ['measures', measures]]) {
            const { page, close } = await open(device, 'glas', '/devices', { mode });
            let got;
            try {
              got = await run_(page);
            } catch (e) {
              got = { ok: false, error: String(e.message).slice(0, 300) };
            }
            await close();
            res[`${device}-devices-${name}`] = got;
          }
        }

        // Automations P1–P4: the tafel's figures, the day's runs, the activity, the categories; a row's switch (a tap and
        // Space); the search (also without a match, and back) and the menu's room and category; an automation's window and
        // the page behind "Alle". Then the measures: rows, separators, lists to the surface's edges, the tafel.
        if (keepPart('automations')) {
          const automationsRun = async (page) => {
            const steps = {};
            const step = async (name, fn, dom) => {
              await ev(page, () => window.__hapulseDemo.clearCalls());
              await fn();
              await sleep(250);
              const sent = (await ev(page, () => window.__hapulseDemo.calls().map(({ domain, service, target }) => ({ domain, service, target }))))
                .map((c) => `${c.domain}.${c.service} ${JSON.stringify(c.target || {})}`);
              steps[name] = { sent, dom: dom ? await dom() : null };
            };
            const texts = (sel) => ev(page, (s) => [...document.querySelectorAll(s)].filter((e) => e.getClientRects().length)
              .map((e) => e.textContent.replace(/\s+/g, ' ').trim()), sel);
            const figures = async () => (await texts('.auto-hero-card .g-tafel__value')).join();
            const names = async () => (await texts('.auto-cat-row__name')).join();
            const search = (q) => page.locator('.g-search__input').fill(q);
            const choose = async (key, label) => {
              await page.locator('.g-hmenu__btn').click();
              await settleAnimations(page);
              await page.locator(`.g-hmenu__item[data-key="${key}"]`).click();
              await settleAnimations(page);
              await page.locator('.g-hmenu__item', { hasText: label }).first().click();
              await settleAnimations(page);
            };
            const row = (name) => page.locator('.auto-cat-row', { hasText: name }).first();

            await ev(page, () => window.__hapulseDemo.placeEntity('automation.evening_lights', 'living_room'));
            await step('start', async () => {}, async () => ({ figures: await figures(), cards: (await texts('.auto-cat-card')).length,
              recent: (await texts('.auto-feed-card .g-sys-row')).length, bars: (await texts('.auto-hero-card .g-hours__bars')).length }));
            await step('tap', async () => {
              const sw = row('Humidity Alert').locator('.auto-row-toggle');
              await sw.evaluate((e) => e.scrollIntoView({ block: 'center', behavior: 'instant' }));
              await settleAnimations(page);
              await sw.click({ timeout: 2500 });
            }, figures);
            await step('space', async () => {
              await row('Away Mode').locator('.auto-row-toggle input').focus();
              await page.keyboard.press('Space');
            }, figures);
            await step('search', () => search('light'), names);
            await step('none', () => search('zzzz'), async () => (await texts('.g-no-results > span')).join());
            await step('reset', () => page.locator('.g-no-results > button').click(), async () => (await names()).split(',').length);
            await step('room', () => choose('room', 'Living Room'), names);
            await step('category', async () => { await choose('room', DE['automations.toolbar.allRooms']); await choose('category', 'Security'); }, names);
            await step('all', () => choose('category', DE['automations.toolbar.allCategories']), async () => (await names()).split(',').length);
            await step('window', () => row('Evening Lights').locator('.auto-cat-row__open').click(), async () => {
              await settleAnimations(page);
              return ev(page, () => ['.g-auto-window .auto-row-toggle', '.g-auto-window .g-hours__bars', '.g-auto-trigger', '.g-auto-run']
                .map((s) => !!document.querySelector(s)).join());
            });
            await page.keyboard.press('Escape');
            await settleAnimations(page);
            await step('day', () => page.locator('.auto-feed-card .g-card-head__link').click(), async () => {
              await settleAnimations(page);
              return ev(page, () => {
                const count = (e) => Number((e.textContent.match(/(\d+)-mal/) || [])[1] || 1);
                const groups = [...document.querySelectorAll('.g-sys-page .g-sys-list')].map((l) => [...l.querySelectorAll('.g-sys-row')]);
                return { title: document.querySelector('.g-set-sub__title').textContent, groups: groups.length,
                  runs: groups.flat().reduce((n, r) => n + count(r.querySelector('.g-sys-row__sub') || r), 0),
                  said: count(document.querySelector('.g-auto-day__head > strong')) };
              });
            });
            await step('back', () => page.locator('.g-set-sub__back').click(), async () => {
              await settleAnimations(page);
              return ev(page, () => window.location.pathname);
            });
            return steps;
          };
          /** Rows at least 60 with the text from 16, separators from there and none above the first, the list from the
           *  surface's top to the card's edges, a disabled automation grey and not dimmed, nothing in the tafel cut, its
           *  figures 28/34 600. */
          const automationsLook = (page) => ev(page, () => {
            const card = [...document.querySelectorAll('.auto-cat-card')].find((c) => c.textContent.includes('Alarm Notification'));
            const rows = [...card.querySelectorAll('.auto-cat-row')];
            const box = (e) => e.getBoundingClientRect();
            const [cb, lb] = [box(card), box(card.querySelector('.auto-cat-card__list'))];
            const probe = document.createElement('div');
            probe.style.color = 'var(--g-label-2)';
            document.body.appendChild(probe);
            const grey = getComputedStyle(probe).color;
            probe.remove();
            const off = card.querySelector('.auto-cat-row[data-state="off"]');
            const value = getComputedStyle(document.querySelector('.auto-hero-card .g-tafel__value'));
            const line = getComputedStyle(rows[1], '::before');
            return {
              rows: Math.min(...[...document.querySelectorAll('.auto-cat-row')].map((r) => box(r).height)) >= 59.5,
              recent: Math.min(...[...document.querySelectorAll('.auto-feed-card .g-sys-row')].map((r) => box(r).height)) >= 55.5,
              text: Math.round(box(rows[0].querySelector('.auto-cat-row__name')).left - box(rows[0]).left) === 16,
              lines: line.left === '16px' && line.content !== 'none' && getComputedStyle(rows[0], '::before').content === 'none',
              edges: [lb.left - cb.left, cb.right - lb.right, cb.bottom - lb.bottom].every((d) => Math.abs(d) <= 1.5),
              top: Math.abs(lb.top - cb.top - parseFloat(getComputedStyle(card, '::before').top)) <= 1.5,
              off: getComputedStyle(off).opacity === '1' && getComputedStyle(off.querySelector('.auto-cat-row__name')).color === grey,
              cut: ![...document.querySelectorAll('.auto-hero-card :is(.g-tafel__label-text, .g-tafel__value, .g-tafel__title)')]
                .some((e) => e.scrollWidth > e.clientWidth + 0.5),
              figures: `${value.fontWeight} ${value.fontSize}/${value.lineHeight}` === '600 28px/34px',
            };
          });
          const { page, close } = await open(device, 'glas', '/automations', { mode });
          try {
            const look = await automationsLook(page);
            const g = await automationsRun(page);
            const fine = {
              start: g.start.dom.figures === '16,14,2,6' && g.start.dom.cards === 6 && g.start.dom.recent === 5 && g.start.dom.bars === 1,
              tap: g.tap.sent.join() === 'automation.turn_on {"entity_id":"automation.comfort_humidity"}' && g.tap.dom === '16,15,1,6',
              space: g.space.sent.join() === 'automation.turn_off {"entity_id":"automation.away_mode"}' && g.space.dom === '16,14,2,6',
              search: g.search.dom === 'Evening Lights,Morning Lights',
              none: g.none.dom === DE['automations.emptyFilter'] && g.reset.dom === 16,
              room: g.room.dom === 'Advanced Heating Living Room,Evening Lights',
              category: g.category.dom === 'Front Door Alert,Motion Alert,Alarm Notification' && g.all.dom === 16,
              window: g.window.dom === 'true,true,true,true' && g.window.sent.length === 0,
              day: g.day.dom.title === DE['automations.activity.title'] && g.day.dom.groups > 3 && g.day.dom.runs === g.day.dom.said,
              back: g.back.dom === '/automations',
            };
            const wrong = Object.entries({ ...fine, ...look }).filter(([, ok]) => !ok).map(([k]) => k);
            res[`${device}-automations`] = { ok: wrong.length === 0, wrong, ...(wrong.length ? { steps: g } : {}) };
          } catch (e) {
            res[`${device}-automations`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }

        // Scenes Q1–Q4: the hero's figures, the activity, the rooms with their
        // tiles; a tile activates its scene by tap, Enter and Space, then it and the hero say "Aktiv" (as in the app), the
        // others name their devices. Then the tiles in the overview's look (radius 22, at least 64 high, circle 36, name
        // 15/20 600, the glyph in the ink of its tone, no inline colour), two columns (four in a card two columns wide),
        // on the page background; the activity's rows with the room below the name, all in view; nothing in the hero cut.
        if (keepPart('scenes')) {
          const calls = (page) => ev(page, () => window.__hapulseDemo.calls().map(({ domain, service, data, target }) => ({ domain, service, data, target })));
          const clear = (page) => ev(page, () => window.__hapulseDemo.clearCalls());
          const runScenes = async (page) => {
            const steps = {};
            const step = async (name, fn, dom) => {
              await clear(page);
              await fn();
              await sleep(250);
              const sent = (await calls(page)).map((c) => `${c.domain}.${c.service} ${JSON.stringify(c.target || {})} ${JSON.stringify(c.data || {})}`);
              steps[name] = { sent, ...(dom ? { dom: await dom() } : {}) };
            };
            const view = () => ev(page, () => {
              const txt = (e) => (e ? e.textContent.replace(/\s+/g, ' ').trim() : null);
              const vis = (s, root = document) => [...root.querySelectorAll(s)].filter((e) => e.getClientRects().length);
              const hero = document.querySelector('.scene-hero-card');
              // the hero's facts: the tafel's cells and head (as the automations')
              const cell = (k) => hero.querySelector(`.g-tafel__cell[data-tafel="${k}"]`);
              const fig = (c) => `${txt(c.querySelector('.g-tafel__value'))} ${txt(c.querySelector('.g-tafel__label'))}`;
              return {
                hero: hero && { total: txt(cell('total').querySelector('.g-tafel__value')),
                  lastUsed: ['kicker', 'title', 'pill', 'sub'].map((k) => txt(hero.querySelector(`.g-tafel__${k}`))).filter(Boolean).join(' '),
                  stats: ['today', 'rooms'].map((k) => fig(cell(k))) },
                feed: vis('.scene-feed-row').map((r) => ['name', 'room', 'time'].map((k) => txt(r.querySelector(`.scene-feed-row__${k}`))).join('|')),
                rooms: vis('.scene-room-card').map((c) => [txt(c.querySelector('.scene-room-card__title')), txt(c.querySelector('.scene-room-card__count')),
                  ...vis('.scene-tile', c).map((t) => txt(t.querySelector('.scene-tile__name'))
                    + (t.hasAttribute('data-active') ? ` + ${txt(t.querySelector('.scene-tile__sub'))}` : ''))].join(' / ')),
                subs: vis('.scene-room-card .scene-tile:not([data-active]) .scene-tile__sub').map(txt),
              };
            });
            const tile = (name) => page.locator('.scene-room-card .scene-tile', { hasText: name }).first();
            await step('start', async () => {}, view);
            await step('tap', async () => {
              const t = tile('Relax Mode');
              await t.evaluate((e) => e.scrollIntoView({ block: 'center', behavior: 'instant' }));
              await settleAnimations(page);
              await t.click({ timeout: 2500 });
            }, view);
            await step('enter', async () => {
              await tile('Meeting').focus();
              await page.keyboard.press('Enter');
            }, view);
            await step('space', async () => {
              await tile('Away Mode').focus();
              await page.keyboard.press('Space');
            }, view);
            return { steps };
          };
          /** Glas: the tiles (look, tone, columns, on the phone without a surface), the activity's rows and list, the
           *  hero's stats; `wide` = the living room's card two columns wide. */
          const scenesLook = (page) => ev(page, () => {
            const tok = (n, prop = 'color') => {
              const d = document.createElement('div');
              d.style[prop] = `var(${n})`;
              document.body.appendChild(d);
              const v = getComputedStyle(d)[prop];
              d.remove();
              return v;
            };
            const bw = (el, side) => parseFloat(getComputedStyle(el)[`border${side}Width`]);
            const card = [...document.querySelectorAll('.scene-room-card')].find((c) => c.textContent.includes('Living Room'));
            const grid = card.querySelector('.scene-room-card__grid');
            const tiles = [...document.querySelectorAll('.scenes-page .scene-tile')];
            const t0 = tiles[0];
            const cs = getComputedStyle(t0);
            const icb = t0.querySelector('.scene-tile__icon').getBoundingClientRect();
            const name = getComputedStyle(t0.querySelector('.scene-tile__name'));
            const feed = document.querySelector('.scene-feed-card__list');
            const fcard = feed.closest('.scene-feed-card');
            const fcb = fcard.getBoundingClientRect();
            const flb = feed.getBoundingClientRect();
            const feedRows = [...feed.querySelectorAll('.scene-feed-row')];
            const fname = feedRows[0].querySelector('.scene-feed-row__name');
            const froom = getComputedStyle(feedRows[0].querySelector('.scene-feed-row__room'));
            return {
              radius: cs.borderTopLeftRadius, border: cs.borderTopWidth, bg: cs.backgroundColor === tok('--bg-card', 'backgroundColor'),
              h: Math.round(t0.getBoundingClientRect().height),
              circle: `${Math.round(icb.width)}x${Math.round(icb.height)}`, name: `${name.fontWeight} ${name.fontSize}/${name.lineHeight}`,
              tones: tiles.every((t) => !!t.dataset.tone && !t.querySelector('.scene-tile__icon').getAttribute('style')
                && getComputedStyle(t.querySelector('.scene-tile__icon')).color === tok(`--g-${t.dataset.tone}-ink`)),
              cols: getComputedStyle(grid).gridTemplateColumns.split(' ').length,
              surface: getComputedStyle(card, '::before').content,
              gridTop: Math.round(grid.getBoundingClientRect().top - card.getBoundingClientRect().top - bw(card, 'Top')),
              feedRows: Math.round(Math.min(...feedRows.map((r) => r.getBoundingClientRect().height))),
              feedTextStart: Math.round(fname.getBoundingClientRect().left - feedRows[0].getBoundingClientRect().left),
              sep: `${getComputedStyle(feedRows[1].parentElement).backgroundImage.slice(0, 15)} ${getComputedStyle(feedRows[1].parentElement).backgroundPosition}`,
              firstSep: getComputedStyle(feedRows[0].parentElement).backgroundImage,
              edges: [flb.left - fcb.left - bw(fcard, 'Left'), fcb.right - flb.right - bw(fcard, 'Right'),
                fcb.bottom - flb.bottom - bw(fcard, 'Bottom')].map(Math.round),
              top: Math.round(flb.top - fcb.top - bw(fcard, 'Top')) === Math.round(parseFloat(getComputedStyle(fcard, '::before').top)),
              feedH: Math.round(flb.height), feedScrolls: feed.scrollHeight > feed.clientHeight,
              feedName: fname.scrollWidth <= fname.clientWidth,
              feedRoom: `${froom.fontSize}/${froom.lineHeight} ${froom.backgroundColor} ${froom.color === tok('--g-label-2')}`,
              statsCut: [...document.querySelectorAll('.scene-hero-card :is(.g-tafel__label-text, .g-tafel__value, .g-tafel__title)')]
                .filter((e) => e.scrollWidth > e.clientWidth + 0.5).length,
            };
          });
          const got = {};
          for (const style of ['glas']) {
            const { page, close } = await open(device, style, '/scenes', { mode });
            try {
              got[style] = await runScenes(page);
            } catch (e) {
              got[style] = { error: String(e.message).slice(0, 200) };
            }
            await close();
          }
          let look;
          let wide = null;
          {
            const { page, close } = await open(device, 'glas', '/scenes', { mode });
            try {
              look = await scenesLook(page);
            } catch (e) {
              look = { error: String(e.message).slice(0, 200) };
            }
            await close();
          }
          if (device === 'desktop') {
            const { page, close } = await open(device, 'glas', '/scenes', { mode, customization: { sceneSectionSpans: { room_living_room: 2 } } });
            try {
              wide = await ev(page, () => {
                const card = [...document.querySelectorAll('.scene-room-card')].find((c) => c.textContent.includes('Living Room'));
                return getComputedStyle(card.querySelector('.scene-room-card__grid')).gridTemplateColumns.split(' ').length;
              });
            } catch (e) {
              wide = { error: String(e.message).slice(0, 200) };
            }
            await close();
          }
          const g = (got.glas && got.glas.steps) || {};
          const same = !!got.glas && !got.glas.error; // the steps ran
          const st = g.start ? g.start.dom : {};
          const first = (step) => (step && step.dom && step.dom.feed[0]) || '';
          const ROOM_OF = { 'Relax Mode': 'Living Room', Meeting: 'Office', 'Away Mode': 'Hallway' };
          const lastUsed = (step, n) => !!step && !!step.dom && !!step.dom.hero && step.dom.hero.lastUsed === `${DE['scenes.hero.lastUsed']} ${n} ${DE['home.scenes.active']} ${ROOM_OF[n]} · ${DE['scenes.time.justNow']}`
            && step.dom.rooms.some((x) => x.includes(`${n} + ${DE['home.scenes.active']}`));
          const hourAgo = DE['scenes.time.hoursAgo.one'].replace('{count}', '1');
          const usedToday = DE['scenes.hero.statUsedToday'];
          const fine = same && !!st.hero && st.hero.total === '11'
            && st.hero.lastUsed === `${DE['scenes.hero.lastUsed']} Cooking Mode Kitchen · ${hourAgo}`
            && st.hero.stats.length === 2 && /^\d+ /.test(st.hero.stats[0]) && st.hero.stats[0].replace(/^\d+ /, '') === usedToday
            && st.hero.stats[1] === `5 ${DE['scenes.hero.roomLabel.other']}`
            && st.feed.map((f) => f.split('|')[0]).join() === 'Cooking Mode,Movie Night,Focus Mode,Bright Mode,Welcome Home,Wake Up,Morning Coffee,Sleep'
            && st.feed[0] === `Cooking Mode|Kitchen|${hourAgo}`
            && st.rooms.join(' // ') === ['Bedroom / 2 / Sleep / Wake Up', 'Hallway / 2 / Away Mode / Welcome Home', 'Kitchen / 2 / Cooking Mode / Morning Coffee',
              'Living Room / 3 / Movie Night / Bright Mode / Relax Mode', 'Office / 2 / Focus Mode / Meeting'].join(' // ')
            && g.tap.sent.join() === 'scene.turn_on {"entity_id":"scene.living_room_relax"} {}' && lastUsed(g.tap, 'Relax Mode')
            && first(g.tap) === `Relax Mode|Living Room|${DE['scenes.time.justNow']}`
            && g.enter.sent.join() === 'scene.turn_on {"entity_id":"scene.office_meeting"} {}' && lastUsed(g.enter, 'Meeting')
            && first(g.enter).startsWith('Meeting|Office|')
            && g.space.sent.join() === 'scene.turn_on {"entity_id":"scene.hallway_away"} {}' && lastUsed(g.space, 'Away Mode')
            && first(g.space).startsWith('Away Mode|Hallway|')
            && st.subs.length === 11 && st.subs.every((x) => /^\d+ Geräte?$/.test(x));
          const phone = device === 'phone';
          const measured = !!look && !look.error && look.radius === '22px' && look.border === '0px' && look.bg
            && look.h >= 64 && look.circle === '36x36' && look.name === '600 15px/20px' && look.tones
            && look.cols === 2 && look.surface === 'none' && look.gridTop === 50
            && look.feedRows >= 56 && look.feedTextStart === 60 && look.sep === 'linear-gradient 60px 0px' && look.firstSep === 'none'
            && look.edges.join() === '0,0,0' && look.top && !look.feedScrolls && look.feedName
            && /^13px\/18px rgba\(0, 0, 0, 0\) true$/.test(look.feedRoom) && look.statsCut === 0
            && (phone || wide === 4);
          res[`${device}-scenes`] = { ok: fine && measured, same, glas: g, 
            errors: [got.glas && got.glas.error].filter(Boolean), look, wide };
        }

        // System (as in the native app), under fixed values: the tafel's state, its three rings with their bands (values
        // in `label`, the arc in the band's full colour) and the rows that lead to the batteries and to what does not
        // answer; the monitor without what the rings say; the batteries by need, each with its device's name, its room
        // where the name does not say it and its charge as a ring in the band's colour, low ones in their ink; one kind of
        // row on all cards, its hairline from the name on. Then the ways: a ring opens the value's detail, a note and a
        // title their page with a way back, a battery its window with the sensor's device.
        if (keepPart('system')) {
          const PATCHES = [
            ['sensor.front_door_lock_battery', { state: '5' }],
            ['sensor.hallway_motion_battery', { state: '18' }],
            ['sensor.bedroom_sensor_battery', { state: '40' }],
            ['sensor.garden_sensor_battery', { state: '80', attributes: { device_class: 'battery', unit_of_measurement: '%',
              state_class: 'measurement', friendly_name: 'Garden Sensor Battery' } }],
            ['sensor.gate_battery', { state: 'unavailable', attributes: { device_class: 'battery', friendly_name: 'Gate Battery' } }],
            ['sensor.processor_use', { state: '82' }],
            ['sensor.memory_use_percent', { state: '93' }],
            ['light.living_room_shelf', { state: 'unavailable' }],
          ];
          // the demo's hallway motion burst writes its snapshot back after 3 s and would undo a patch made meanwhile
          const prep = async (page) => {
            const HALL = 'binary_sensor.hallway_motion';
            await ev(page, (h) => window.__hapulseDemo.patch(h, null), HALL);
            await sleep(3200);
            await ev(page, ([h, list]) => {
              window.__hapulseDemo.patch(h, null);
              list.forEach(([i, x]) => window.__hapulseDemo.patch(i, x));
            }, [HALL, PATCHES]);
            await sleep(500);
            await settleAnimations(page);
          };
          const content = (page) => ev(page, () => {
            const txt = (e) => (e ? e.textContent.replace(/\s+/g, ' ').trim() : null);
            const rows = (card) => [...document.querySelectorAll(`.system-page .${card} .g-sys-row`)];
            return {
              status: txt(document.querySelector('.system-page .system-hero-card .g-tafel__title')),
              gauges: [...document.querySelectorAll('.system-page .system-hero-card .g-tafel__ring')].map((r) =>
                `${r.querySelector('.g-ring').dataset.tone}:${txt(r.querySelector('.g-tafel__ring-label'))}${txt(r.querySelector('.g-tafel__ring-value')).replace(/\s/g, '')}`),
              notes: [...document.querySelectorAll('.system-page .system-hero-card .g-tafel__note')].map((n) => txt(n.querySelector('.g-tafel__note-text'))),
              monitor: rows('sys-monitor-card').map((r) => `${txt(r.querySelector('.g-sys-row__name'))}|${txt(r.querySelector('.g-sys-row__value'))}`),
              batteries: rows('batteries-card').map((r) => [txt(r.querySelector('.g-sys-row__name')), txt(r.querySelector('.g-sys-row__value')) || '',
                r.querySelector('.g-ring') ? r.querySelector('.g-ring').dataset.tone : ''].join('|')),
              activity: rows('activity-card').length,
            };
          });
          const systemLook = (page) => ev(page, () => {
            const tok = (n, prop = 'color') => {
              const d = document.createElement('div');
              d.style[prop] = `var(${n})`;
              document.body.appendChild(d);
              const v = getComputedStyle(d)[prop];
              d.remove();
              return v;
            };
            const font = (el) => {
              const c = getComputedStyle(el);
              return `${c.fontWeight} ${c.fontSize}/${c.lineHeight}`;
            };
            const BAND = { green: '--g-green', yellow: '--g-yellow', orange: '--g-orange', red: '--g-red' };
            const arcs = [...document.querySelectorAll('.system-page .g-ring')];
            const card = (name) => {
              const c = document.querySelector(`.system-page .${name}`);
              const list = c.querySelector('.g-sys-list');
              const items = [...list.querySelectorAll('.g-sys-item')];
              const cb = c.getBoundingClientRect();
              const lb = list.getBoundingClientRect();
              return {
                // the list is the card's whole surface (inside its border)
                edges: [lb.left - cb.left, cb.right - lb.right, cb.bottom - lb.bottom].map(Math.round).join(),
                rows: items.every((i) => i.getBoundingClientRect().height >= 50),
                // the hairline above a row starts with its name; none above the first
                seps: getComputedStyle(items[0], '::before').content === 'none' && items.slice(1).every((i) =>
                  Math.abs(parseFloat(getComputedStyle(i, '::before').left)
                    - (i.querySelector('.g-sys-row__name').getBoundingClientRect().left - i.getBoundingClientRect().left)) < 1),
                name: font(items[0].querySelector('.g-sys-row__name')), cut: items.some((i) => i.scrollWidth > i.clientWidth),
              };
            };
            const value = (id) => {
              const v = getComputedStyle(document.querySelector(`.system-page .g-sys-row[data-id="${id}"] .g-sys-row__value`));
              return [['--g-red-ink', '--g-orange-ink', '--g-label-2'].find((n) => tok(n) === v.color), v.fontWeight].join(' ');
            };
            return {
              arcs: arcs.length, bands: arcs.every((a) => getComputedStyle(a.querySelector('.g-ring__arc') || a.querySelector('.g-ring__track')).stroke
                === tok(a.querySelector('.g-ring__arc') ? BAND[a.dataset.tone] : '--g-fill')),
              ringValues: [...document.querySelectorAll('.system-page .g-tafel__ring-value')].every((v) => getComputedStyle(v).color === tok('--g-label')),
              monitor: card('sys-monitor-card'), batteries: card('batteries-card'), activity: card('activity-card'),
              values: ['sensor.front_door_lock_battery', 'sensor.hallway_motion_battery', 'sensor.bedroom_sensor_battery'].map(value),
            };
          });
          const ways = async (page) => {
            const at = () => ev(page, () => location.pathname);
            const shown = (sel) => page.locator(sel).filter({ visible: true }).count();
            const wait = async () => { await sleep(700); await settleAnimations(page); };
            const back = async () => { await page.goBack(); await wait(); };
            const out = {};
            await page.locator('.system-page .g-tafel__ring').first().click();
            await wait();
            out.ring = await shown('[role="dialog"], .g-inspector');
            await page.keyboard.press('Escape');
            await wait();
            for (const [key, sel] of [['unavailable', '.g-tafel__note[data-tafel="unavailable"]'], ['batteries', '.batteries-card .g-sys-link'], ['activity', '.activity-card .g-sys-link']]) {
              await page.locator(`.system-page ${sel}`).click();
              await wait();
              out[key] = [await at(), await shown('.g-sys-page .g-sys-row') > 0].join(' ');
              await back();
              out[`${key}Back`] = await at();
            }
            await page.locator('.system-page .g-sys-row[data-id="sensor.hallway_motion_battery"]').click();
            await wait();
            out.battery = [await shown('.g-bat-window__value'), await shown('.g-bat-trend'), await shown('.g-bat-window__device')].join();
            await page.locator('.g-bat-window__device').click();
            await wait();
            out.device = await shown('.device-modal');
            await page.keyboard.press('Escape');
            await wait();
            out.again = [await shown('.device-modal'), await shown('.g-bat-window__value')].join();
            await page.keyboard.press('Escape');
            await wait();
            out.closed = await shown('.g-bat-window__value');
            return out;
          };
          let got = {};
          let look = {};
          let ways_ = {};
          {
            const { page, close } = await open(device, 'glas', '/system', { mode });
            try {
              await prep(page);
              got = await content(page);
              look = await systemLook(page);
              ways_ = await ways(page);
            } catch (e) {
              ways_.error = String(e.message).slice(0, 200);
            }
            await close();
          }
          const fine = got.status === DE['system.hero.status.critical']
            && got.gauges.join() === ['yellow:CPU82%', 'red:RAM93%', 'green:Speicher61%'].join()
            && got.notes.length === 2 && got.notes[0] === DE['system.hero.lowBatteryCount.other'].replace('{count}', '2')
            && got.notes[1].startsWith(DE['system.hero.unavailableCount.other'].replace('{count}', '2'))
            // sizes in decimal GB (formatDataSize); nothing the rings say already
            && got.monitor.includes('Memory free|3,8 GB') && got.monitor.includes('Disk free (/)|26,6 GB')
            && !got.monitor.some((x) => /Processor use|Memory use|Disk use/.test(x))
            && got.batteries.join(' // ') === ['Front Door Lock|5 %|red', 'Hallway Motion|18 %|orange', 'Bedroom Sensor|40 %|yellow', 'Garden Sensor|80 %|green',
              'Garden Gate Contact|82 %|green', // the demo's door contact (F122)
              `${DE['system.batteries.silentCount.one'].replace('{count}', '1')}||`].join(' // ')
            && got.activity >= 5;
          const cardOk = (c) => !!c && c.edges === '1,1,1' && c.rows && c.seps && !c.cut && c.name === '400 17px/22px';
          const measured = look.arcs === 8 && look.bands && look.ringValues && [look.monitor, look.batteries, look.activity].every(cardOk)
            && look.values.join() === ['--g-red-ink 600', '--g-orange-ink 600', '--g-label-2 400'].join();
          const led = !ways_.error && ways_.ring > 0 && ways_.battery === '1,1,1' && ways_.device === 1 && ways_.again === '0,1' && ways_.closed === 0
            && ['unavailable', 'batteries', 'activity'].every((k) => ways_[k] === `/system/${k} true` && ways_[`${k}Back`] === '/system');
          res[`${device}-system`] = { ok: fine && measured && led, ...(fine && measured && led ? {} : { fine, measured, led }), got, look, ways: ways_ };
        }
        // Settings (since 2026-12-22 a list with a page per row): the rows and their order, the search, every page does
        // what it should and leaves its setting behind — app name, app symbol, light/dark of this device, language,
        // accent, Geräte with search, rename, star and eye, rooms by keyboard and eye, the connections and a page of one,
        // the backup saved, refused, loaded and taken back, version, "Neuerungen" and the project link, and last the demo's way to the onboarding (with a
        // real connection "Abmelden" asks in a sheet, not reached here). Under the admin management (second document):
        // its page with who and when, the start of new users and the switch, which need a real connection and are off in the demo. A
        // user without admin rights (third) has no "Verwaltung". Then the list's measures: rows 52 (48 beside a page),
        // hairlines from the text (52), none above a list's first row, symbols 22 and values in `label2`, no chips.
        if (keepPart('settings')) {
          const state = (page) => ev(page, () => JSON.parse(localStorage.getItem('hapulse:settings') || '{}').state || {});
          const visible = (page, sel) => page.locator(sel).filter({ visible: true }).count();
          /** To a page: beside the list at once, on the phone back to the list first. */
          const to = async (page, id) => {
            const back = page.locator('.g-set-sub__back');
            if (await back.count()) {
              await back.click();
              await page.waitForSelector('.g-set-tafel');
              await settleAnimations(page);
            }
            await page.locator(id === 'account' ? '.g-set-tafel__head' : `:is(.g-set-row[data-page="${id}"], .g-set-tafel [data-tafel="${id}"])`).first().click();
            await page.waitForSelector(`[data-settings-page="${id === 'version' ? 'about' : id}"]`, { timeout: 5000 });
            await sleep(200);
            await settleAnimations(page);
          };
          const row = (page, key) => page.locator('[data-settings-page] .g-set-row', { hasText: DE[key] });
          const steps = async (page) => {
            const r = {};
            r.list = await ev(page, () => [...document.querySelectorAll('.g-set-row[data-page]')].map((e) => e.dataset.page).join());
            // the search: "Gong" is on the page "Klingel"; Escape gives the list back
            if (device === 'phone') await page.locator('.g-set-find').click();
            await page.locator('.g-set-search__field').fill(DE['doorbell.settings.chime'].slice(0, 4));
            await sleep(200);
            r.found = await ev(page, () => [...document.querySelectorAll('.g-set-row[data-page]')].map((e) => e.dataset.page));
            await page.locator('.g-set-search__field').press('Escape');
            await page.waitForSelector('.g-set-tafel');
            // the app name is the browser title
            await to(page, 'name');
            await page.locator(`input[aria-label="${DE['settings.appearance.appName.label']}"]`).fill('Testhaus');
            await sleep(200);
            r.name = [(await state(page)).appName, await ev(page, () => document.title)];
            // a symbol is the favicon; "Kein Symbol" hides it in the app
            await page.locator('.g-appicons__opt[data-icon="heart"]').click();
            await sleep(200);
            const icon = await state(page);
            r.icon = [icon.appIcon, icon.appIconHidden, await ev(page, () => document.querySelector('link[rel="icon"]')?.getAttribute('href'))];
            await page.locator('.g-appicons__opt[data-icon="none"]').click();
            await sleep(200);
            r.iconNone = [(await state(page)).appIconHidden, await page.locator('.g-appicons__opt[aria-checked="true"]').getAttribute('data-icon')];
            // the accent and back to the default; the small window on top shows the name and no symbol
            await page.locator('.g-dots__dot[data-accent="blue"]').click();
            await sleep(200);
            r.accent = typeof (await state(page)).accentHue;
            await page.locator('.g-dots__dot[data-accent="orange"]').click();
            await sleep(200);
            r.accentReset = (await state(page)).accentHue === undefined;
            r.look = await ev(page, () => [document.querySelector('.g-look__text').textContent, document.querySelectorAll('.g-look__icon').length]);
            // light/dark of this device (its keys: pagesSegments); no colour worlds
            await to(page, 'appearance');
            await page.locator('.g-modes__opt[data-mode="dark"]').click();
            await sleep(200);
            const st = await state(page);
            r.mode = [st.mode, st.modeOverride, st.theme];
            // the language changes the page's texts, and back
            const title = () => ev(page, () => document.querySelector('.g-set-sub__title, .g-set-split__title').textContent.trim());
            await to(page, 'language');
            await page.locator('[data-language="en"]').click();
            await sleep(300);
            r.language = [(await state(page)).language, await title()];
            await page.locator('[data-language="auto"]').click();
            await sleep(300);
            r.languageBack = [(await state(page)).language, await title()];
            // Geräte: a search, the found device's window (name, favourite, shown), then its room, where it stands below
            await to(page, 'devices');
            await page.locator('.g-devs .g-search__input').fill('lamp');
            await sleep(300);
            r.search = await ev(page, () => [...document.querySelectorAll('.g-devs__row .g-set-row__label')].map((s) => s.textContent.trim()));
            const id = await page.locator('.g-devs__row').first().getAttribute('data-device');
            await page.locator('.g-devs__open').first().click();
            await page.waitForSelector('[role="dialog"] .g-dev-tile');
            await settleAnimations(page);
            const rowOf = page.locator(`.g-devs__row[data-device="${id}"]`);
            const inWindow = page.locator('[role="dialog"]');
            const original = await inWindow.locator('.g-set-field').getAttribute('placeholder');
            await inWindow.locator('.g-set-clear').click();
            const emptied = await inWindow.locator('.g-device__name').textContent();
            await inWindow.locator('.g-set-field').fill('Testlampe');
            await inWindow.getByRole('switch', { name: DE['manage.device.favorite'] }).click();
            await inWindow.getByRole('switch', { name: DE['manage.device.show'] }).click();
            r.tile = [emptied === original, await inWindow.locator('.g-device__name').textContent(), await inWindow.locator('.g-dev-tile__star').count(),
              await inWindow.locator('.g-dev-tile[data-off]').count(), ((await state(page)).customization || {}).entityOverrides?.[id]?.name ?? null];
            await inWindow.locator('.g-sched-done').click();
            await page.waitForSelector('[role="dialog"]', { state: 'detached' });
            await settleAnimations(page);
            const c = (await state(page)).customization || {};
            r.entity = [id, c.entityOverrides?.[id]?.name ?? null, (c.favorites || []).includes(id), (c.hiddenEntities || []).includes(id),
              (await rowOf.locator('.g-set-row__label').evaluate((e) => e.firstChild.textContent)).trim()];
            // the hidden ones: a page of their own; its eye brings the device back and leaves the page empty; back to the list
            await page.locator('.g-search__clear').click();
            await page.locator('[data-scope="hidden"]').click();
            await page.waitForSelector('[data-settings-part="hidden"]');
            await settleAnimations(page);
            r.hidden = [await rowOf.getAttribute('data-hidden'), await rowOf.locator('.g-set-row__sub').textContent()];
            await rowOf.locator('.g-set-eye').click();
            await page.waitForSelector('.g-no-results');
            r.hidden.push(((await state(page)).customization.hiddenEntities || []).includes(id));
            await page.locator('.g-set-sub__back').click();
            await page.waitForSelector('[data-scope="hidden"]');
            await settleAnimations(page);
            // rooms: the first one down with the keyboard, then the first one's eye
            await to(page, 'rooms');
            const rooms = () => ev(page, () => [...document.querySelectorAll('.g-rooms__row:not(.g-rooms__row--hidden)')].map((e) => e.dataset.room));
            const rooms0 = await rooms();
            await page.locator('.g-rooms__grip').first().focus();
            for (const key of ['Space', 'ArrowDown', 'Space']) {
              await page.keyboard.press(key);
              await sleep(300);
            }
            const rooms1 = await rooms();
            await page.locator('.g-rooms__row .g-set-eye').first().click();
            await sleep(200);
            const rc = (await state(page)).customization || {};
            r.rooms = [rooms0.slice(0, 2), rooms1.slice(0, 2), (rc.roomOrder || []).slice(0, 2), rc.hiddenRooms || [],
              await page.locator('.g-rooms__row--hidden').count()];
            // connections: lines to what is connected, "Einrichten" for the cameras, a page per connection and back
            await to(page, 'connections');
            await sleep(1800);
            const chosen = () => ev(page, () => [location.pathname, document.querySelector('.g-set-sub__title, .g-set-split__title').textContent.trim()].join(' '));
            r.connections = await ev(page, () => [
              [...document.querySelectorAll('[data-connection]')].map((e) => e.dataset.connection).join(),
              document.querySelectorAll('.g-links__line[data-link="line"][data-drawn]').length,
              document.querySelectorAll('.g-links__line[data-link="dotted"]').length,
              document.querySelector('.g-set-head__title').textContent,
            ]);
            await page.locator('[data-connection="cameras"] .g-set-setup').click();
            await page.waitForSelector('[role="dialog"]');
            await page.keyboard.press('Escape');
            await sleep(500);
            await settleAnimations(page);
            await page.locator('[data-connection="music"]').click();
            await page.waitForSelector('[data-settings-part="music"]');
            await settleAnimations(page);
            r.connection = [await chosen(), await page.locator('.g-set-state__word').textContent()];
            await page.locator('.g-set-sub__back').click();
            await page.waitForSelector('[data-connection="home"]');
            await settleAnimations(page);
            r.connection.push(await chosen());
            // without the management: "für alle übernehmen" needs a real connection (off in the demo)
            await to(page, 'everyone');
            r.activate = await page.locator('.g-set-wide', { hasText: DE['manage.all.activate'] }).isDisabled();
            // the backup: saved as a file, a changed one asks with what changes, loads, and is taken back
            const [download] = await Promise.all([page.waitForEvent('download', { timeout: 5000 }), row(page, 'manage.backup.save').click()]);
            const file = JSON.parse(require('fs').readFileSync(await download.path(), 'utf8'));
            r.exported = [download.suggestedFilename(), file.appName, Object.keys(file.customization || {}).includes('roomOrder')];
            const choose = async (data) => {
              const [chooser] = await Promise.all([page.waitForEvent('filechooser', { timeout: 5000 }), row(page, 'manage.backup.load').click()]);
              await chooser.setFiles({ name: 'sicherung.json', mimeType: 'application/json', buffer: Buffer.from(data) });
              await sleep(600);
              return [chooser.isMultiple(), await chooser.element().getAttribute('accept')];
            };
            const note = () => ev(page, () => document.querySelector('.g-set-note')?.textContent ?? null);
            r.importDialog = await choose('no backup');
            r.badFile = await note();
            await choose(JSON.stringify(file));
            r.sameFile = await note();
            await choose(JSON.stringify({ ...file, appName: 'Ferienhaus', accentHue: 220 }));
            await settleAnimations(page);
            r.diff = await ev(page, () => [...document.querySelectorAll('[role="dialog"] [data-diff]')].map((e) => e.dataset.diff).join());
            await page.locator('[role="dialog"] .btn--primary').click();
            await sleep(700);
            await settleAnimations(page);
            r.loadedName = (await state(page)).appName;
            await page.locator('[data-backup="undo"]').click();
            await sleep(400);
            r.undone = [(await state(page)).appName, (await state(page)).accentHue === undefined, await note(), await visible(page, '[data-backup="undo"]')];
            // version, "Neuerungen" (the whole history), the project link
            await to(page, 'version');
            r.version = await ev(page, () => document.querySelector('[data-settings-page="about"] .g-set-row__value').textContent.trim());
            await row(page, 'settings.about.whatsNew').click();
            await sleep(500);
            await settleAnimations(page);
            r.whatsNew = await ev(page, () => ({ title: document.querySelector('[role="dialog"] .changelog-modal, [role="dialog"].changelog-modal') ? 1 : 0,
              releases: document.querySelectorAll('[role="dialog"] .changelog-release__version').length }));
            await page.keyboard.press('Escape');
            await sleep(500);
            await settleAnimations(page);
            r.whatsNewClosed = await visible(page, '[role="dialog"]');
            r.link = await ev(page, () => {
              const a = document.querySelector('[data-settings-page="about"] a.g-set-row');
              return [a.getAttribute('href'), a.getAttribute('target'), a.getAttribute('rel')];
            });
            // last: the demo's way to the onboarding
            await to(page, 'account');
            await row(page, 'settings.connection.connectHA').click();
            await sleep(500);
            r.connect = await ev(page, () => location.pathname);
            return r;
          };
          const managedSteps = async (page) => {
            const r = {};
            // who and when, the start of new users and the switch (off without a real connection), nothing locked for an admin
            await to(page, 'everyone');
            r.meta = await ev(page, () => document.querySelector('[data-settings-page="everyone"] .g-set-head')?.textContent.trim() ?? null);
            r.defaults = await row(page, 'manage.all.defaults').isDisabled();
            await to(page, 'connections');
            const share = page.locator(`button[role="switch"][aria-label="${DE['connections.share']}"]`);
            r.share = [await share.getAttribute('aria-checked'), await share.isDisabled()];
            await to(page, 'appearance');
            r.locked = await page.locator('.settings-page fieldset:disabled').count();
            // no admin: no "Verwaltung", the shared looks locked, light/dark still theirs; the page of a row that is gone shows the list
            await to(page, 'rooms');
            await ev(page, () => window.__hapulseDemo.admin(false));
            await sleep(300);
            r.user = [await ev(page, () => [...document.querySelectorAll('.g-set-row[data-page]')].map((e) => e.dataset.page).join()),
              await ev(page, () => document.querySelector('[data-settings-page]')?.dataset.settingsPage ?? 'list')];
            await to(page, 'appearance');
            r.userLocked = [await page.locator('.settings-page fieldset:disabled').count(), await page.locator('.g-modes__opt').first().isDisabled()];
            return r;
          };
          /** Glas: the list's look (before the steps). */
          const settingsLook = (page) => ev(page, () => {
            const tok = (n, prop = 'color') => {
              const d = document.createElement('div');
              d.style[prop] = `var(${n})`;
              document.body.appendChild(d);
              const v = getComputedStyle(d)[prop];
              d.remove();
              return v;
            };
            const font = (el) => {
              const c = getComputedStyle(el);
              return `${c.fontWeight} ${c.fontSize}/${c.lineHeight}`;
            };
            const page = document.querySelector('.settings-page');
            const lists = [...page.querySelectorAll('.settings-card')].filter((c) => c.querySelector('.g-set-row[data-page]')).map((card) => [...card.querySelectorAll('.g-set-row')].map((r) => {
              const b = getComputedStyle(r, '::before');
              return { h: Math.round(r.getBoundingClientRect().height),
                bare: !r.previousElementSibling || r.matches('[aria-current]') || r.previousElementSibling.matches('[aria-current]'), // no line around the row that is shown
                line: b.content === 'none' || b.content === 'normal' ? 'none'
                  : `${Math.round(parseFloat(b.left))} ${b.height} ${b.backgroundColor === tok('--g-sep', 'backgroundColor')}` };
            }));
            const each = (sel, read) => [...new Set([...page.querySelectorAll(sel)].map(read))];
            const color = (el, name) => getComputedStyle(el).color === tok(name);
            return {
              lists,
              radius: each('.settings-card', (c) => getComputedStyle(c).borderTopLeftRadius).join(),
              // the row beside the list that is shown carries the accent
              icons: each('.g-set-row[data-page]:not([aria-current]) .g-set-row__icon', (i) => `${Math.round(i.querySelector('svg').getBoundingClientRect().width)} ${color(i, '--g-label-2')}`).join(),
              labels: each('.g-set-row[data-page]:not([aria-current]) .g-set-row__label', (l) => `${font(l)} ${color(l, '--g-label')}`).join(),
              values: each('.g-set-row[data-page] .g-set-row__value', (v) => `${font(v)} ${color(v, '--g-label-2')}`).join(),
              titles: each('.g-set-title', (h) => `${font(h)} ${color(h, '--g-label')} ${getComputedStyle(h).textTransform}`).join(),
              chips: page.querySelectorAll('.settings-card__icon-chip').length,
            };
          });
          const got = {};
          let look = null;
          for (const style of ['glas']) {
            {
              const { page, close } = await open(device, style, '/settings', { mode });
              try {
                look = await settingsLook(page);
                got[style] = await steps(page);
              } catch (e) {
                got[style] = { error: String(e.message).slice(0, 200) };
              }
              await close();
            }
            {
              const { page, close } = await open(device, style, '/settings', { mode, storage: SETTINGS_MANAGED });
              try {
                got[`${style}Managed`] = await managedSteps(page);
              } catch (e) {
                got[`${style}Managed`] = { error: String(e.message).slice(0, 200) };
              }
              await close();
            }
          }
          const g = got.glas || {};
          const ran = !g.error && !!got.glasManaged && !got.glasManaged.error;
          const m = got.glasManaged || {};
          const fine = ran && g.list === 'notifications,appearance,language,device,rooms,devices,doorbell,connections,everyone,name' && g.found.join() === 'doorbell'
            && g.name.join() === 'Testhaus,Testhaus'
            && g.icon.join() === 'heart,false,/icons/heart.svg' && g.iconNone.join() === 'true,none'
            && g.mode.join() === `${mode},dark,aurora` && g.accent === 'number' && g.accentReset === true && g.look.join() === 'Testhaus,0'
            && g.language.join() === 'en,Language' && g.languageBack.join() === `auto,${DE['settings.language.label']}`
            && g.search.length > 0 && g.entity[1] === 'Testlampe' && g.entity[2] === true && g.entity[3] === true && g.entity[4] === 'Testlampe'
            && JSON.stringify(g.tile) === JSON.stringify([true, 'Testlampe', 1, 1, null])
            && g.hidden[0] === 'true' && / · Home Assistant: /.test(g.hidden[1]) && g.hidden[2] === false
            && g.rooms[1].join() === [...g.rooms[0]].reverse().join() && g.rooms[2].join() === g.rooms[1].join()
            && g.rooms[3].join() === g.rooms[1][0] && g.rooms[4] === 1
            && g.exported.join() === 'hapulse-settings.json,Testhaus,true' && g.importDialog[0] === false && /json/.test(g.importDialog[1])
            && g.connections.join() === `home,cameras,music,push,3,1,${DE['connections.missing.cameras']}`
            && g.connection.join() === [`/settings/connections/music ${DE['nav.music']}`, DE['connections.connected'],
              `/settings/connections ${DE['settings.page.connections']}`].join()
            && g.badFile === DE['manage.backup.bad'] && g.sameFile === DE['manage.backup.nothing'] && g.diff === 'color,homeName'
            && g.loadedName === 'Ferienhaus' && g.undone.join() === `Testhaus,true,${DE['manage.backup.undone']},0`
            && g.activate === true && /^\d+\.\d+\.\d+ · F\d+$/.test(g.version)
            && g.whatsNew.title === 1 && g.whatsNew.releases > 10 && g.whatsNewClosed === 0
            && g.link.join() === 'https://github.com/Muggedadscher/hapulse,_blank,noopener noreferrer' && g.connect === '/onboarding'
            && m.meta && m.meta.includes('Alice') && m.share.join() === 'true,true' && m.defaults === true && m.locked === 0
            && m.user[0] === 'notifications,appearance,language,device,backup' && m.user[1] === (device === 'phone' ? 'list' : 'appearance')
            && m.userLocked.join() === '1,false';
          const L = look || {};
          const rowH = device === 'phone' ? 52 : 48;
          const measured = !!look && L.lists.length === 3
            && L.lists.every((list) => list.every((r) => r.h === rowH && r.line === (r.bare ? 'none' : '52 0.5px true')))
            && L.radius === '26px' && L.icons === '22 true' && L.labels === '400 17px/22px true' && L.values === '400 17px/22px true'
            && L.titles === '600 20px/25px true none' && L.chips === 0;
          res[`${device}-settings`] = { ok: fine && measured, glas: g, glasManaged: m, ...(ran ? {} : { errors: [g.error, got.glasManaged && got.glasManaged.error] }),
            look: measured ? { ok: true } : look };
        }
        // Onboarding (T1–T6): logged out, without the demo: "/" leads to the onboarding (T6); logo, name and tagline
        // (T1); the sign-in without a URL, then on a page served over HTTPS (a test origin the context serves from the build) with an HTTP URL the mixed-content
        // warning and error, and with an HTTPS URL the way to Home Assistant's login page (T2, intercepted); the token
        // way opens and closes, refuses a missing token and the HTTP URL on HTTPS, and a refused connection shows the
        // loader, then the error (T3, T5); the demo starts (T4). Then the measures (K98): the card without a frame,
        // one prominent action as a capsule 50, the other buttons capsules 50 without a frame (grey, tinted), the
        // fields of K94, warning and error as tinted areas without a frame, "Erweitert" without a frame from the
        // fields' edge, hairlines around "Oder".
        if (keepPart('onboarding')) {
          const HTTPS = 'https://hapulse.test';
          const HA = 'https://192.0.2.10:8123'; // documentation address (RFC 5737), never reached
          const REFUSED = /^WebSocket connection to 'ws:\/\/127\.0\.0\.1:1\/api\/websocket' failed/;
          /** A logged-out document: the build at `origin` (the local server or the HTTPS test origin). */
          const openOut = async (style, origin) => {
            const ctx = await browser.newContext({ ...DEVICES[device], locale: 'de-DE', timezoneId: 'Europe/Berlin', colorScheme: mode,
              reducedMotion: 'no-preference' });
            await ctx.route((u) => !/^https?:\/\/(127\.0\.0\.1|localhost)(:\d+)?\//.test(u.href), (r) => r.abort());
            // later routes win: the test origin from the local server, Home Assistant's login page as a stub
            await ctx.route(`${HTTPS}/**`, async (r) => {
              const u = new URL(r.request().url());
              await r.fulfill({ response: await r.fetch({ url: url + u.pathname + u.search }) });
            });
            await ctx.route(`${HA}/**`, (r) => r.fulfill({ contentType: 'text/html', body: '<!doctype html><title>HA</title>' }));
            await ctx.addInitScript(seedScript({ demo: false, mode, style, strength: 'clear' }));
            const page = await ctx.newPage();
            const errors = [];
            page.on('pageerror', (e) => errors.push('exc: ' + String(e.message).slice(0, 200)));
            page.on('console', (m) => {
              if (m.type() === 'error' && !ABORTED.test(m.text()) && !REFUSED.test(m.text())) errors.push('console: ' + m.text().slice(0, 200));
            });
            await page.goto(origin === 'https' ? `${HTTPS}/onboarding` : `${url}/`, { waitUntil: 'load' });
            await page.waitForSelector('.onboarding__card', { timeout: 15000 });
            await sleep(600);
            await settleAnimations(page);
            const close = async () => {
              if (errors.length) pageErrors.push({ device, style, path: `onboarding (${origin})`, errors: errors.slice(0, 3) });
              await ctx.close();
            };
            return { page, close };
          };
          const alert = (page, sel) => ev(page, (s) => [...document.querySelectorAll(s)].map((e) => [e.textContent.trim(), e.getAttribute('role')].join('|')), sel);
          const submit = '.onboarding__connect-btn:not(.onboarding__connect-btn--secondary)';
          const toggle = '.onboarding__advanced-toggle';
          const steps = async (page) => {
            const r = {};
            // T6, T1
            r.guard = await ev(page, () => location.pathname);
            r.head = await ev(page, () => [!!document.querySelector('.onboarding__header svg'),
              document.querySelector('.onboarding__title').textContent.trim(), document.querySelector('.onboarding__tagline').textContent.trim()]);
            // T2: no URL, then an HTTP URL on an HTTP page (no warning), typing clears the error
            await page.locator(submit).click();
            await sleep(200);
            r.emptyUrl = await alert(page, '.onboarding__form:not(.onboarding__advanced-form) .onboarding__error');
            await page.locator('#ha-url-oauth').fill('http://192.0.2.10:8123');
            await sleep(200);
            r.httpPage = [await page.locator('.onboarding__warning').count(), await page.locator('.onboarding__error').count()];
            // T3: open, no token, a refused connection (T5: the loader while it connects), close
            await page.locator(toggle).click();
            await sleep(200);
            r.advanced = [await page.locator(toggle).getAttribute('aria-expanded'), await page.locator('.onboarding__advanced-form input').count()];
            await page.locator('#ha-url-token').fill('http://127.0.0.1:1');
            await page.locator('.onboarding__connect-btn--secondary').click();
            await sleep(200);
            r.noToken = await alert(page, '.onboarding__advanced-form .onboarding__error');
            await page.locator('#ha-token').fill('abc');
            await ev(page, () => {
              window.__onbLoader = [];
              new MutationObserver(() => {
                const l = document.querySelector('.dash-boot__label');
                if (l && !window.__onbLoader.includes(l.textContent.trim())) window.__onbLoader.push(l.textContent.trim());
              }).observe(document.body, { childList: true, subtree: true });
            });
            await page.locator('.onboarding__connect-btn--secondary').click();
            await page.waitForSelector('.onboarding__advanced-form .onboarding__error', { timeout: 10000 });
            await sleep(200);
            r.refused = [...await alert(page, '.onboarding__advanced-form .onboarding__error'), ...await ev(page, () => window.__onbLoader)];
            await page.locator(toggle).click();
            await sleep(200);
            r.collapsed = [await page.locator(toggle).getAttribute('aria-expanded'), await page.locator('.onboarding__advanced-form').count()];
            // T4
            await page.locator('.onboarding__demo-btn').click();
            await page.waitForFunction(() => window.__hapulseDemo && document.querySelector('.home-page'), null, { timeout: 15000 });
            r.demo = await ev(page, () => [location.pathname, JSON.parse(localStorage.getItem('hapulse:connection') || '{}').demo]);
            return r;
          };
          const httpsSteps = async (page, measure) => {
            const r = {};
            // T2 on HTTPS: the warning, the error
            await page.locator('#ha-url-oauth').fill('http://192.0.2.10:8123');
            await sleep(200);
            r.mixed = await alert(page, '.onboarding__warning');
            await page.locator(submit).click();
            await sleep(200);
            r.mixedError = await alert(page, '.onboarding__error');
            // T3 on HTTPS: the token form's warning and error
            await page.locator(toggle).click();
            await sleep(200);
            await page.locator('#ha-url-token').fill('http://192.0.2.10:8123');
            await page.locator('#ha-token').fill('abc');
            await page.locator('.onboarding__connect-btn--secondary').click();
            await sleep(200);
            r.tokenMixed = [await page.locator('.onboarding__warning').count(), ...await alert(page, '.onboarding__advanced-form .onboarding__error')];
            const look = measure ? await onboardingLook(page) : null;
            // T2: an HTTPS URL leads to Home Assistant's login page with this app as the client
            await page.locator('#ha-url-oauth').fill(HA + '/');
            await page.locator(submit).click();
            await page.waitForURL(`${HA}/auth/authorize**`, { timeout: 10000 });
            const u = new URL(page.url());
            r.oauth = [u.origin + u.pathname, u.searchParams.get('client_id'), u.searchParams.get('redirect_uri'), u.searchParams.get('response_type')];
            return { r, look };
          };
          /** Glas: the page's look with the token form open, warnings and errors on screen. */
          const onboardingLook = (page) => ev(page, () => {
            const tok = (n, prop = 'color') => {
              const d = document.createElement('div');
              d.style[prop] = `var(${n})`;
              document.body.appendChild(d);
              const v = getComputedStyle(d)[prop];
              d.remove();
              return v;
            };
            const font = (cs) => `${cs.fontWeight} ${cs.fontSize}/${cs.lineHeight}`;
            const h = (el) => Math.round(el.getBoundingClientRect().height);
            const card = getComputedStyle(document.querySelector('.onboarding__card'));
            const btn = (el) => {
              const cs = getComputedStyle(el);
              return `${h(el)} ${cs.borderTopLeftRadius} ${cs.borderTopWidth} ${font(cs)}`;
            };
            const prominent = [...document.querySelectorAll('button')].filter((b) => getComputedStyle(b).backgroundColor === tok('--g-prominent', 'backgroundColor'));
            const main = document.querySelector('.onboarding__connect-btn:not(.onboarding__connect-btn--secondary)');
            const second = document.querySelector('.onboarding__connect-btn--secondary');
            const demo = document.querySelector('.onboarding__demo-btn');
            const box = (el, soft, ink) => {
              const cs = getComputedStyle(el);
              return `${cs.borderTopWidth} ${cs.borderTopLeftRadius} ${cs.backgroundColor === tok(soft, 'backgroundColor')} ${cs.color === tok(ink)} ${font(cs)}`;
            };
            const field = document.querySelector('#ha-url-oauth');
            const tg = document.querySelector('.onboarding__advanced-toggle');
            const adv = getComputedStyle(document.querySelector('.onboarding__advanced'));
            const form = getComputedStyle(document.querySelector('.onboarding__advanced-form'));
            const line = getComputedStyle(document.querySelector('.onboarding__divider'), '::before');
            return {
              card: `${card.borderTopColor} ${card.borderTopLeftRadius}`,
              prominent: prominent.length === 1 && prominent[0] === main && getComputedStyle(main).color === tok('--g-on-prominent'),
              main: btn(main),
              second: `${btn(second)} ${getComputedStyle(second).backgroundColor === tok('--g-fill', 'backgroundColor')} ${getComputedStyle(second).color === tok('--g-label')}`,
              demo: `${btn(demo)} ${getComputedStyle(demo).backgroundColor === tok('--accent-soft', 'backgroundColor')} ${getComputedStyle(demo).color === tok('--accent')}`,
              fields: [...new Set([...document.querySelectorAll('.onboarding__input')].map((f) => {
                const cs = getComputedStyle(f);
                return `${h(f)} ${cs.borderTopWidth} ${cs.borderTopColor} ${cs.backgroundColor === tok('--g-fill', 'backgroundColor')} ${cs.fontSize}`;
              }))],
              warnings: [...new Set([...document.querySelectorAll('.onboarding__warning')].map((w) => box(w, '--warning-soft', '--warning')))],
              errors: [...new Set([...document.querySelectorAll('.onboarding__error')].map((e) => box(e, '--danger-soft', '--danger')))],
              advanced: `${adv.borderTopWidth} ${adv.overflow} ${form.borderTopWidth} ${form.backgroundColor}`,
              toggle: `${font(getComputedStyle(tg))} ${getComputedStyle(tg).color === tok('--g-label-2')} ${h(tg)} ${Math.round(tg.getBoundingClientRect().left - field.getBoundingClientRect().left)}`,
              line: `${line.height} ${line.backgroundColor === tok('--line', 'backgroundColor')}`,
            };
          });
          const got = {};
          let look = null;
          for (const style of ['glas']) {
            got[style] = {};
            for (const origin of ['http', 'https']) {
              const { page, close } = await openOut(style, origin);
              try {
                if (origin === 'http') Object.assign(got[style], await steps(page));
                else {
                  const o = await httpsSteps(page, true);
                  Object.assign(got[style], o.r);
                  if (o.look) look = o.look;
                }
              } catch (e) {
                got[style].error = `${origin}: ${String(e.message).slice(0, 200)}`;
              }
              await close();
            }
          }
          const g = got.glas;
          const ran = !g.error;
          const refused = DE['onboarding.connectionError'].replace('{message}', '');
          const fine = ran && g.guard === '/onboarding' && g.head.join('|') === `true|HAPulse|${DE['onboarding.tagline']}`
            && g.emptyUrl.join() === `${DE['onboarding.errorMissingUrl']}|alert` && g.httpPage.join() === '0,0'
            && g.advanced.join() === 'true,2' && g.noToken.join() === `${DE['onboarding.errorMissingToken']}|alert`
            && g.refused[0].startsWith(refused) && g.refused.slice(1).join() === DE['onboarding.connecting']
            && g.collapsed.join() === 'false,0' && g.demo.join() === '/,true'
            && g.mixed.join() === `${DE['onboarding.mixedContentWarning']}|alert` && g.mixedError.join() === `${DE['onboarding.oauthMixedContent']}|alert`
            && g.tokenMixed.join() === `2,${DE['onboarding.tokenMixedContent']}|alert`
            && g.oauth.join() === `${HA}/auth/authorize,${HTTPS}/,${HTTPS}/onboarding?auth_callback=1,code`;
          const L = look || {};
          const measured = !!look && L.card === 'rgba(0, 0, 0, 0) 26px' && L.prominent && L.main === '50 25px 0px 600 17px/22px'
            && L.second === '50 25px 0px 600 17px/22px true true' && L.demo === '50 25px 0px 600 17px/22px true true'
            && L.fields.join() === '44 4px rgba(0, 0, 0, 0) true 17px'
            && L.warnings.join() === '0px 12px true true 400 13px/18px' && L.errors.join() === '0px 12px true true 400 15px/20px'
            && L.advanced === '0px visible 0px rgba(0, 0, 0, 0)' && L.toggle === '400 15px/20px true 44 0' && L.line === '0.5px true';
          res[`${device}-onboarding`] = { ok: fine && measured, glas: g, look: measured ? { ok: true } : look };
        }
      }
      out.pagesKeep = res;
      out.pagesKeepOk = Object.values(res).every((r) => r.ok);
    });

    /** The look of a page's empty state (§7.31): circle 56 `fill` with the glyph in `label2`, title 17/22 600 `label`,
     *  text 15/20 `label2`. */
    const emptyLook = (page, sel) => ev(page, (s) => {
      const tok = (n, prop = 'color') => {
        const d = document.createElement('div');
        d.style[prop] = `var(${n})`;
        document.body.appendChild(d);
        const v = getComputedStyle(d)[prop];
        d.remove();
        return v;
      };
      const box = document.querySelector(s);
      if (!box) return null;
      const icon = box.querySelector('.empty-state__icon');
      const title = box.querySelector('.empty-state__title');
      const desc = box.querySelector('.empty-state__description');
      const ic = getComputedStyle(icon);
      const t = getComputedStyle(title);
      const dd = getComputedStyle(desc);
      const b = icon.getBoundingClientRect();
      return { text: title.textContent.trim(), circle: Math.round(b.width) === 56 && Math.round(b.height) === 56 && ic.borderRadius === '50%',
        fill: ic.backgroundColor === tok('--g-fill', 'backgroundColor'),
        glyph: ic.color === tok('--g-label-2'), title: `${t.fontWeight} ${t.fontSize}/${t.lineHeight}`, titleColor: t.color === tok('--g-label'),
        desc: `${dd.fontSize}/${dd.lineHeight}`, descColor: dd.color === tok('--g-label-2') };
    }, sel);
    const emptyOk = (got, key) => !!got && got.text === DE[key] && got.circle && got.fill && got.glyph && got.title === '600 17px/22px'
      && got.titleColor && got.desc === '15px/20px' && got.descColor;

    // ---- Empty states (pagesEmpty, §7.31): what the demo can show, page by page. Glas only. ----
    await block('pagesEmpty', async () => {
      const res = {};
      for (const [device, mode] of [['desktop', 'light'], ['phone', 'dark']]) {
        // room: "not found" and "no entities" (the garage door moves to the hallway), title label 600 17, the way back
        // in accentInk
        for (const [name, p, key] of [['room-notFound', '/room/nowhere', 'room.notFound.title'], ['room-empty', '/room/garage', 'room.empty.title']]) {
          const { page, close } = await open(device, 'glas', p, { mode });
          try {
            if (name === 'room-empty') {
              await ev(page, () => window.__hapulseDemo.placeEntity('cover.garage_door', 'hallway'));
              await sleep(400);
            }
            const got = await ev(page, () => {
              const tok = (n) => {
                const d = document.createElement('div');
                d.style.color = `var(${n})`;
                document.body.appendChild(d);
                const v = getComputedStyle(d).color;
                d.remove();
                return v;
              };
              const title = document.querySelector('.room-page__not-found-title');
              const link = document.querySelector('.room-page__not-found-link');
              if (!title || !link) return null;
              const t = getComputedStyle(title);
              const l = getComputedStyle(link);
              return { text: title.textContent.trim(), color: t.color === tok('--g-label'), font: `${t.fontWeight} ${t.fontSize}`,
                link: l.color === tok('--g-accent-ink'), linkH: link.getBoundingClientRect().height };
            });
            const ok = !!got && got.text === DE[key] && got.color && got.font === '600 17px' && got.link && got.linkH >= 44;
            res[`${device}-${name}`] = { ok, ...got };
          } catch (e) {
            res[`${device}-${name}`] = { ok: false, error: String(e.message).slice(0, 160) };
          }
          await close();
        }

        // security: without alarm, cameras, people, locks, garage doors and door, window and motion sensors the page's
        // empty state in the window's look (§7.31)
        {
          const { page, close } = await open(device, 'glas', '/security', { mode });
          try {
            const SENSOR = new Set(['door', 'garage_door', 'window', 'opening', 'motion', 'occupancy', 'presence']);
            const classes = await ev(page, () => window.__hapulseDemo.ids().map((id) => [id, window.__hapulseDemo.entity(id).attributes.device_class]));
            const ids = classes.filter(([id, dc]) => /^(camera|person|lock|alarm_control_panel)\./.test(id)
              || (id.startsWith('cover.') && ['garage', 'gate'].includes(dc))
              || (id.startsWith('binary_sensor.') && SENSOR.has(dc))).map(([id]) => id);
            const drop = () => ev(page, (list) => list.forEach((i) => window.__hapulseDemo.patch(i, null)), ids);
            // a motion burst of the demo writes its snapshot back after 3 s: drop, wait it out, drop again
            await drop();
            await sleep(3300);
            await drop();
            await sleep(400);
            await settleAnimations(page);
            const got = await emptyLook(page, '.security-page > .empty-state');
            const ok = emptyOk(got, 'security.empty.title');
            res[`${device}-security-empty`] = { ok, removed: ids.length, ...got };
          } catch (e) {
            res[`${device}-security-empty`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }

        // pool: without the mode and the pump the page shows "not set up" in the same look
        {
          const { page, close } = await open(device, 'glas', '/pool', { mode });
          try {
            await ev(page, () => ['input_select.modus_poolpumpe', 'switch.esppoolpumpe_poolpumpe'].forEach((i) => window.__hapulseDemo.patch(i, null)));
            await sleep(400);
            await settleAnimations(page);
            const got = await emptyLook(page, '.pool-page > .empty-state');
            res[`${device}-pool-empty`] = { ok: emptyOk(got, 'pool.notConfigured.title'), ...got };
          } catch (e) {
            res[`${device}-pool-empty`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }

        // energy: HA's energy not set up (a demo switch; the demo also gets an HA address, it has none): a card in the
        // empty state's look, its link opens HA's energy settings in a new tab, prominent 48. The overview shows the same
        // card under its title "Energie", with its short text and button and without "Details" (F124)
        for (const [name, path, desc, button] of [
          ['energy', '/energy', 'energy.notConfigured.description', 'energy.notConfigured.openSettings'],
          ['home-energy', '/', 'home.energy.promptText', 'home.energy.promptButton'],
        ]) {
          const { page, close } = await open(device, 'glas', '/settings', { mode });
          try {
            await ev(page, (to) => {
              window.__hapulseDemo.energyConfigured(false);
              window.__hapulseDemo.setUrl('http://192.0.2.10:8123/');
              history.pushState({}, '', to);
              dispatchEvent(new PopStateEvent('popstate'));
            }, path);
            await page.waitForSelector('.energy-empty-state', { timeout: 5000 });
            await sleep(400);
            await settleAnimations(page);
            const got = await ev(page, () => {
              const tok = (n, prop = 'color') => {
                const d = document.createElement('div');
                d.style[prop] = `var(${n})`;
                document.body.appendChild(d);
                const v = getComputedStyle(d)[prop];
                d.remove();
                return v;
              };
              const card = document.querySelector('.energy-empty-state');
              const icon = card.querySelector('.energy-empty-state__icon');
              const title = card.querySelector('.energy-empty-state__title');
              const desc = card.querySelector('.energy-empty-state__desc');
              const btn = card.querySelector('.energy-empty-state__btn');
              const [ic, t, dd, bc] = [icon, title, desc, btn].map((e) => getComputedStyle(e));
              const ib = icon.getBoundingClientRect();
              const bb = btn ? btn.getBoundingClientRect() : null;
              return {
                text: title.textContent.trim(), descText: desc.textContent.trim(),
                head: card.closest('.g-energy')?.querySelector('.g-card-head')?.textContent.trim() ?? null,
                card: getComputedStyle(card).backgroundColor === tok('--bg-card', 'backgroundColor') && getComputedStyle(card, '::before').content === 'none',
                circle: Math.round(ib.width) === 56 && Math.round(ib.height) === 56 && ic.borderRadius === '50%',
                fill: ic.backgroundColor === tok('--g-fill', 'backgroundColor'), glyph: ic.color === tok('--g-label-2'),
                title: `${t.fontWeight} ${t.fontSize}/${t.lineHeight}`, titleColor: t.color === tok('--g-label'),
                desc: `${dd.fontSize}/${dd.lineHeight}`, descColor: dd.color === tok('--g-label-2'),
                btn: bb && { href: btn.getAttribute('href'), target: btn.getAttribute('target'), rel: btn.getAttribute('rel'),
                  h: Math.round(bb.height), w: Math.round(bb.width), lines: (() => { const r = document.createRange(); r.selectNodeContents(btn.firstChild); return Math.max(1, Math.round(r.getBoundingClientRect().height / 22)); })(),
                  bg: bc.backgroundColor === tok('--g-prominent', 'backgroundColor'),
                  ink: bc.color === tok('--g-on-prominent'), text: btn.textContent.trim() },
              };
            });
            const ok = !!got && got.text === DE['energy.notConfigured.title'] && got.descText === DE[desc]
              && got.head === (path === '/' ? DE['home.energy.title'] : null) && got.card && got.circle && got.fill && got.glyph
              && got.title === '600 17px/22px' && got.titleColor && got.desc === '15px/20px' && got.descColor && !!got.btn
              && got.btn.href === 'http://192.0.2.10:8123/config/energy' && got.btn.target === '_blank' && /\bnoopener\b/.test(got.btn.rel)
              && got.btn.h === (got.btn.lines > 1 ? got.btn.lines * 22 + 14 : 48) && got.btn.w >= 44 && got.btn.bg && got.btn.ink && got.btn.text === DE[button];
            res[`${device}-${name}-empty`] = { ok, ...got };
          } catch (e) {
            res[`${device}-${name}-empty`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }

        // music: without media players the page's empty state in the same look
        {
          const { page, close } = await open(device, 'glas', '/music', { mode });
          try {
            const ids = await ev(page, () => ['media_player.living_room_tv', 'media_player.bedroom_speaker', 'media_player.kitchen_speaker']
              .filter((i) => window.__hapulseDemo.entity(i)));
            await ev(page, (list) => list.forEach((i) => window.__hapulseDemo.patch(i, null)), ids);
            await sleep(400);
            await settleAnimations(page);
            const got = await emptyLook(page, '.music-page > .empty-state');
            res[`${device}-music-empty`] = { ok: ids.length === 3 && emptyOk(got, 'music.empty.title'), removed: ids.length, ...got };
          } catch (e) {
            res[`${device}-music-empty`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }

        // devices: with every entity hidden no device is left, the page's empty state in the same look
        {
          const all = await open(device, 'glas', '/devices', { mode });
          const hiddenEntities = await ev(all.page, () => window.__hapulseDemo.ids());
          await all.close();
          const { page, close } = await open(device, 'glas', '/devices', { mode, customization: { hiddenEntities } });
          try {
            await sleep(500);
            await settleAnimations(page);
            const got = await emptyLook(page, '.devices-page > .empty-state');
            res[`${device}-devices-empty`] = { ok: emptyOk(got, 'devices.empty.title'), ...got };
          } catch (e) {
            res[`${device}-devices-empty`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }
        // automations: a search without a match, and no automation at all: the tafel counts 0 and says "Nie", no card is left
        for (const [name, sel, text, font, color] of [
          ['noMatch', '.g-no-results > span', DE['automations.emptyFilter'], '17px/22px', '--g-label-2'],
          ['none', '.auto-hero-card .g-tafel__title', DE['automations.time.never'], '22px/28px', '--g-label']]) {
          const { page, close } = await open(device, 'glas', '/automations', { mode });
          try {
            if (name === 'noMatch') await page.locator('.g-search__input').fill('zzzz');
            else {
              const ids = await ev(page, () => window.__hapulseDemo.ids().filter((i) => i.startsWith('automation.')));
              await ev(page, (list) => list.forEach((i) => window.__hapulseDemo.patch(i, null)), ids);
            }
            await sleep(400);
            await settleAnimations(page);
            const got = await ev(page, ([s, c]) => {
              const d = document.createElement('div');
              d.style.color = `var(${c})`;
              document.body.appendChild(d);
              const want = getComputedStyle(d).color;
              d.remove();
              const e = document.querySelector(s);
              const cs = getComputedStyle(e);
              return { text: e.textContent.trim(), font: `${cs.fontSize}/${cs.lineHeight}`, color: cs.color === want,
                cards: document.querySelectorAll('.auto-cat-card, .auto-feed-card').length,
                total: document.querySelector('.auto-hero-card .g-tafel__cell[data-tafel="total"] .g-tafel__value')?.textContent.trim() };
            }, [sel, color]);
            res[`${device}-automations-${name}`] = { ok: got.text === text && got.font === font && got.color && got.cards === 0
              && (name === 'noMatch' || got.total === '0'), ...got };
          } catch (e) {
            res[`${device}-automations-${name}`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }

        // scenes: none at all: the page's empty state instead of a tafel with zeros (as in the app); its text 15/20 `label2`
        {
          const { page, close } = await open(device, 'glas', '/scenes', { mode });
          try {
            const ids = await ev(page, () => window.__hapulseDemo.ids().filter((i) => i.startsWith('scene.')));
            await ev(page, (list) => list.forEach((i) => window.__hapulseDemo.patch(i, null)), ids);
            await sleep(400);
            await settleAnimations(page);
            const got = await ev(page, () => {
              const d = document.createElement('div');
              d.style.color = 'var(--g-label-2)';
              document.body.appendChild(d);
              const want = getComputedStyle(d).color;
              d.remove();
              const e = document.querySelector('.scenes-page .empty-state__description');
              const cs = getComputedStyle(e);
              return { text: e.textContent.trim(), font: `${cs.fontSize}/${cs.lineHeight}`, color: cs.color === want,
                cards: document.querySelectorAll('.scene-room-card').length, title: document.querySelector('.scenes-page .empty-state__title').textContent, tafel: !!document.querySelector('.scene-hero-card') };
            });
            res[`${device}-scenes-none`] = { ok: got.text === DE['scenes.empty.description'] && got.title === DE['scenes.empty.title'] && got.font === '15px/20px'
              && got.color && got.cards === 0 && !got.tafel, ...got };
          } catch (e) {
            res[`${device}-scenes-none`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }
      }
      out.pagesEmpty = res;
      out.pagesEmptyOk = Object.values(res).every((r) => r.ok);
    });

    // ---- K97 menus. chips: each chip's window has the chip's words as its subtitle (the same count, hidden entities
    //      left out, live while it is open, also when the hints card opens it); titles, subtitles and the lights' "Alle
    //      ausschalten" start with a capital in the text itself (no CSS case).
    //      more (phone): today's energy, the scenes and the system's state on the right of their rows (the others
    //      without a value), the foot "Version … · F…" under the list; today's energy is fetched only while the menu is
    //      open (the demo counts its statistics requests) and equals the overview's. rooms: the menu's symbol shows the
    //      room's state like the overview's room tiles (the same symbol; an open window or door a warning, an open gate
    //      an alarm, before lights on), its name says it for screen readers, live. all: "Klima
    //      alle" and "Rollläden alle" have the room's controls (capsule 40, pills 36, little blind 40 radius 12, position
    //      15/20 600, buttons 40). ----
    await block('pagesMenus', async () => {
      const res = {};
      const menuPart = (name) => !onlyParts('pagesMenus').length || onlyParts('pagesMenus').includes(name);
      const say = (key, count) => DE[key].replace('{count}', String(count));
      // the window on top: a closing window leaves its ghost copy behind for a moment
      const head = (page) => page.waitForFunction(() => [...document.querySelectorAll('[role="dialog"]')]
        .some((d) => !d.closest('.g-sheet-ghost') && d.querySelector('.g-sheet-header__title, .modal-header__title')), null, { timeout: 4000 })
        .then(() => ev(page, () => {
          const d = [...document.querySelectorAll('[role="dialog"]')].find((x) => !x.closest('.g-sheet-ghost'));
          const title = d.querySelector('.g-sheet-header__title, .modal-header__title');
          const sub = d.querySelector('.g-sheet-header__subtitle');
          const capital = (e) => (e ? !/^[^\p{L}\p{N}]*\p{Ll}/u.test(e.textContent.trim()) : null);
          const css = (e) => (e ? `${getComputedStyle(e).textTransform} ${getComputedStyle(e, '::first-letter').textTransform}` : null);
          return { title: title.textContent.trim(), subtitle: sub ? sub.textContent.trim() : null, titleCap: capital(title), subCap: capital(sub),
            titleCss: css(title), subCss: css(sub) };
        }));
      const subtitleIs = (page, want) => page.waitForFunction((w) => {
        const d = [...document.querySelectorAll('[role="dialog"]')].find((x) => !x.closest('.g-sheet-ghost'));
        return d?.querySelector('.g-sheet-header__subtitle')?.textContent.trim() === w;
      }, want, { timeout: 3000 }).then(() => true, () => false);
      const shut = async (page) => {
        await page.keyboard.press('Escape');
        await page.waitForFunction(() => ![...document.querySelectorAll('[role="dialog"]')].some((d) => !d.closest('.g-sheet-ghost'))
          && !document.querySelector('.g-sheet-ghost'), null, { timeout: 4000 }).catch(() => {});
        await sleep(80);
        await settleAnimations(page);
      };
      const chipSel = (id) => `.summary-chip[data-chip="${id}"]`;
      const chipLabel = (page, id) => ev(page, (s) => [...document.querySelectorAll(s)].find((e) => e.getClientRects().length)
        ?.querySelector('.summary-chip__value')?.textContent.trim() ?? null, chipSel(id));
      /** Bring a control to the middle of the screen (not under the floating tab bar), then click it. */
      const reachClick = async (page, sel, text) => {
        const el = (text ? page.locator(sel, { hasText: text }) : page.locator(sel)).filter({ visible: true }).first();
        if (!(await el.count())) throw new Error('not visible: ' + sel + (text ? ` "${text}"` : ''));
        await el.evaluate((e) => e.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' }));
        await settleAnimations(page);
        await el.click();
        await sleep(80);
        await settleAnimations(page);
      };
      const tokens = (page, names, prop = 'color') => ev(page, ([list, p]) => Object.fromEntries(list.map((name) => {
        const d = document.createElement('div');
        d.style[p] = `var(${name})`;
        document.body.appendChild(d);
        const v = getComputedStyle(d)[p === 'background' ? 'backgroundColor' : p];
        d.remove();
        return [name, v];
      })), [names, prop]);

      if (menuPart('chips')) {
        for (const [device, mode] of [['phone', 'light'], ['desktop', 'dark']]) {
          // every chip: its window's subtitle is the chip's value (the pool's and the alarm's window say it in their panel, as in the app),
          // both starting with a capital; where the chip says it shorter (who is home, all shut), the pair stands in SHORT
          const SHORT = { people: ['Alice', say('home.summaryChips.peopleCount.one', 1)], doors: [DE['glas.chips.doorsShut'], DE['home.summaryChips.allClosed']],
            garage: [DE['glas.tafel.garageClosed'], DE['home.summaryChips.allClosed']] };
          {
            const { page, close } = await open(device, 'glas', '/', { mode });
            try {
              const rows = {};
              for (const id of ['people', 'lights', 'doors', 'garage', 'locks', 'alarm', 'pool', 'media']) {
                const label = await chipLabel(page, id);
                if (label == null) {
                  rows[id] = { ok: false, error: 'no chip' };
                  continue;
                }
                await reachClick(page, chipSel(id));
                const h = await head(page);
                rows[id] = { ok: (SHORT[id] ? label === SHORT[id][0] && h.subtitle === SHORT[id][1] : h.subtitle === (id === 'pool' || id === 'alarm' ? null : label)) && h.titleCap && h.subCap !== false && h.titleCss === 'none none' && (h.subCss ?? 'none none') === 'none none', label, ...h };
                await shut(page);
              }
              const counts = rows.lights.label === say('home.summaryChips.lightsCount.other', 6)
                && rows.doors.label === DE['glas.chips.doorsShut'];

              // live: a light goes off while its window is open, then on again; the button "Alle ausschalten" as the
              // locales write it
              await reachClick(page, chipSel('lights'));
              await head(page);
              const action = await ev(page, () => {
                const d = [...document.querySelectorAll('[role="dialog"]')].find((x) => !x.closest('.g-sheet-ghost'));
                const b = d && d.querySelector('.lights-modal__header-action > .btn');
                return b && { text: b.textContent.trim(), css: `${getComputedStyle(b).textTransform} ${getComputedStyle(b, '::first-letter').textTransform}`,
                  h: Math.round(b.getBoundingClientRect().height * 10) / 10 };
              });
              await ev(page, () => window.__hapulseDemo.patch('light.kitchen_ceiling', { state: 'off' }));
              const live = await subtitleIs(page, say('home.summaryChips.lightsCount.other', 5));
              const liveChip = await chipLabel(page, 'lights');
              await ev(page, () => window.__hapulseDemo.patch('light.kitchen_ceiling', { state: 'on' }));
              const back = await subtitleIs(page, say('home.summaryChips.lightsCount.other', 6));
              await shut(page);

              // the hints card opens the doors window with the doors chip's words
              await ev(page, () => window.__hapulseDemo.patch('binary_sensor.bedroom_window', { state: 'on' }));
              await page.waitForFunction((w) => [...document.querySelectorAll('.hint-row__title')].some((e) => e.textContent.trim() === w),
                DE['hints.windowOpen.one'], { timeout: 3000 });
              const doorsChip = await chipLabel(page, 'doors');
              await reachClick(page, '.hint-row', DE['hints.windowOpen.one']);
              const hint = await head(page);
              await shut(page);
              await ev(page, () => window.__hapulseDemo.patch('binary_sensor.bedroom_window', { state: 'off' }));

              // another window keeps the spelling of a name people gave (a sheet on the phone; the desktop's inspector
              // is no dialog)
              let named = null;
              if (device === 'phone') {
                await ev(page, () => {
                  window.__hapulseDemo.patch('light.kitchen_counter', { attributes: { friendly_name: 'iPhone Lampe' } });
                  window.__hapulseDemo.openDetail('light.kitchen_counter');
                });
                named = await head(page);
                await shut(page);
              }

              const actionOk = !!action && action.text === DE['home.chipmodals.lights.turnAllOff'] && action.css === 'none none' && action.h >= 47.5;
              const namedOk = device !== 'phone' || (named.title === 'iPhone Lampe' && named.titleCss === 'none none' && [null, 'none none'].includes(named.subCss));
              const ok = Object.values(rows).every((r) => r.ok) && counts && actionOk && live && liveChip === say('home.summaryChips.lightsCount.other', 5)
                && back && doorsChip === say('home.summaryChips.openCount.one', 1) && hint.subtitle === doorsChip && hint.title === DE['home.chipmodals.doors.title']
                && namedOk;
              res[`${device}-chips`] = { ok, rows, counts, action, live, liveChip, back, doorsChip, hint, named };
            } catch (e) {
              res[`${device}-chips`] = { ok: false, error: String(e.message).slice(0, 200) };
            }
            await close();
          }

          // a hidden light counts neither on the chip nor in the subtitle
          {
            const { page, close } = await open(device, 'glas', '/', { mode, customization: { hiddenEntities: ['light.office_desk'] } });
            try {
              const label = await chipLabel(page, 'lights');
              await reachClick(page, chipSel('lights'));
              const h = await head(page);
              await shut(page);
              res[`${device}-chips-hidden`] = { ok: label === say('home.summaryChips.lightsCount.other', 5) && h.subtitle === label, label, subtitle: h.subtitle };
            } catch (e) {
              res[`${device}-chips-hidden`] = { ok: false, error: String(e.message).slice(0, 200) };
            }
            await close();
          }
        }
      }

      if (menuPart('more')) {
        const { ctx, page, close } = await open('phone', 'glas', '/devices', { fixedTime: ENERGY_AT });
        try {
          const loads = () => ev(page, () => window.__hapulseDemo.energyLoads());
          const moreTab = `.app-tabs__item[aria-label="${DE['nav.moreNavigation']}"]`;
          const read = () => ev(page, () => {
            const tok = (name) => {
              const d = document.createElement('div');
              d.style.color = `var(${name})`;
              document.body.appendChild(d);
              const v = getComputedStyle(d).color;
              d.remove();
              return v;
            };
            const label2 = tok('--g-glass-label-2');
            const all = [...document.querySelectorAll('.app-more-menu .app-more-menu__row')];
            const rows = all.map((r) => {
              const v = r.querySelector('.g-more-value');
              const name = r.querySelector('.app-more-menu__row-name').getBoundingClientRect();
              const chev = r.querySelector('.app-more-menu__row-chevron').getBoundingClientRect();
              const vr = v && v.getBoundingClientRect();
              const cs = v && getComputedStyle(v);
              return {
                href: r.getAttribute('href'), name: r.querySelector('.app-more-menu__row-name').textContent.trim(),
                value: v ? v.textContent.trim() : null,
                // name, value, chevron from left to right, the value on the name's line
                order: v ? name.right <= vr.left + 0.5 && vr.right <= chev.left + 0.5 : null,
                mid: v ? Math.abs((vr.top + vr.bottom) / 2 - (name.top + name.bottom) / 2) < 1.5 : null,
                color: cs ? cs.color === label2 : null, font: cs ? `${cs.fontSize}/${cs.lineHeight}` : null,
              };
            });
            const foot = document.querySelector('.app-more-menu .g-more-foot');
            const fcs = foot && getComputedStyle(foot);
            const last = all[all.length - 1];
            return {
              rows,
              foot: foot && {
                text: foot.textContent.trim(), hidden: foot.getAttribute('aria-hidden'), first: getComputedStyle(foot, '::first-letter').textTransform,
                color: fcs.color === label2, font: `${fcs.fontSize}/${fcs.lineHeight}`,
                below: !!last && foot.getBoundingClientRect().top >= last.getBoundingClientRect().bottom - 0.5,
              },
            };
          });
          const valueOf = (r, href) => r.rows.find((x) => x.href && x.href.endsWith(href))?.value ?? null;
          const VALUED = ['/energy', '/scenes', '/system'];

          // never opened: nothing fetched
          const l0 = await loads();
          await sleep(800);
          const l1 = await loads();
          await click(page, moreTab);
          await page.waitForFunction(() => document.querySelector('.app-more-menu--open .app-more-menu__row[href$="/energy"] .g-more-value'), null, { timeout: 5000 });
          const a = await read();
          const l2 = await loads();
          // the system's state follows the entities while the menu is open
          await ev(page, () => window.__hapulseDemo.patch('light.hallway', { state: 'unavailable' }));
          const sysLive = await page.waitForFunction((w) => document.querySelector('.app-more-menu__row[href$="/system"] .g-more-value')?.textContent.trim() === w,
            say('nav.systemStatus.unavailable.one', 1), { timeout: 3000 }).then(() => true, () => false);
          await ev(page, () => window.__hapulseDemo.patch('light.hallway', { state: 'off' }));
          await page.keyboard.press('Escape');
          await page.waitForFunction(() => !document.querySelector('.app-more-menu--open'), null, { timeout: 3000 });
          await sleep(300);
          await settleAnimations(page);
          const l3 = await loads();
          // two hours later, closed: the remembered figure is out of date, still nothing is fetched
          await ctx.clock.setFixedTime(ENERGY_AT + 2 * 3600_000);
          await sleep(1500);
          const l4 = await loads();
          // open again: fetched anew
          await click(page, moreTab);
          const refetch = await page.waitForFunction((was) => window.__hapulseDemo.energyLoads() > was, l4, { timeout: 5000 }).then(() => true, () => false);
          await sleep(300);
          const b = await read();
          // a row still leads to its page: the scenes page counts as many scenes as the menu
          await page.locator('.app-more-menu--open .app-more-menu__row[href$="/scenes"]').click();
          const TOTAL = '.scene-hero-card .g-tafel__cell[data-tafel="total"] .g-tafel__value';
          await page.waitForFunction((sel) => document.querySelector(sel), TOTAL, { timeout: 5000 });
          const scenesTotal = await ev(page, (sel) => document.querySelector(sel).textContent.trim(), TOTAL);
          // the overview's energy card says the same for today
          await page.goto(url + '/', { waitUntil: 'load' });
          await page.waitForFunction(() => document.querySelector('.g-energy__num'), null, { timeout: 8000 });
          const homeEnergy = await ev(page, () => `${document.querySelector('.g-energy__num').textContent.trim()} kWh`);

          const rowsOk = (r) => r.rows.length >= 4 && r.rows.every((x) => (VALUED.some((v) => x.href && x.href.endsWith(v))
            ? x.value != null && x.order && x.mid && x.color && x.font === '17px/22px' : x.value === null));
          const footOk = (f) => !!f && /^Version \d+\.\d+\.\d+ · F\d+$/.test(f.text) && f.hidden === 'true' && f.first === 'none'
            && f.color && f.font === '13px/18px' && f.below;
          const energyRe = /^\d+(,\d)? kWh$/;
          const ok = l0 === 0 && l1 === 0 && l2 > 0 && l3 === l2 && l4 === l3 && refetch
            && rowsOk(a) && rowsOk(b) && footOk(a.foot)
            && energyRe.test(valueOf(a, '/energy')) && valueOf(b, '/energy') === homeEnergy
            && valueOf(a, '/scenes') === scenesTotal && valueOf(a, '/system') === DE['glas.more.system.healthy'] && sysLive;
          res['phone-more'] = { ok, loads: [l0, l1, l2, l3, l4], refetch, rows: a.rows, foot: a.foot, energyLater: valueOf(b, '/energy'), homeEnergy,
            scenesTotal, sysLive };
        } catch (e) {
          res['phone-more'] = { ok: false, error: String(e.message).slice(0, 200) };
        }
        await close();
      }

      if (menuPart('rooms')) {
        const TONES = {
          phone: { on: ['--g-yellow', '--g-glyph-dark'], warn: ['--g-warn-soft', '--g-warn-ink'], alarm: ['--g-red-soft', '--g-red-ink'] },
          desktop: { on: [null, '--g-yellow-ink'], warn: [null, '--g-warn-ink'], alarm: [null, '--g-red-ink'] },
        };
        // the demo's lights: Living Room 2, Kitchen 1, Bedroom 1, Office 2, Bathroom and Hallway none
        const WANT = {
          Bedroom: ['warn', DE['hints.windowOpen.one']], Hallway: ['warn', DE['hints.doorOpen.one']], Garage: ['alarm', DE['hints.garageOpen.one']],
          Kitchen: ['on', say('glas.hero.lightsOn.one', 1)], 'Living Room': ['on', say('glas.hero.lightsOn.other', 2)],
          Office: ['on', say('glas.hero.lightsOn.other', 2)], Bathroom: [null, null],
        };
        for (const [device, style] of [['phone', 'glas'], ['desktop', 'glas']]) {
          const { page, close } = await open(device, style, '/');
          try {
            await ev(page, () => {
              const d = window.__hapulseDemo;
              d.patch('binary_sensor.bedroom_window', { state: 'on' });
              d.patch('binary_sensor.front_door', { state: 'on' });
              d.patch('cover.garage_door', { state: 'open' });
            });
            await sleep(300);
            await settleAnimations(page);
            await click(page, device === 'phone' ? `.app-tabs__item[aria-label="${DE['nav.rooms']}"]` : ".sidebar-nav__item[aria-haspopup='menu']");
            await page.waitForFunction(() => document.querySelector('.rooms-menu--open .rooms-menu__row'), null, { timeout: 3000 });
            await sleep(200);
            await settleAnimations(page);
            const read = () => ev(page, () => [...document.querySelectorAll('.rooms-menu--open .rooms-menu__row')].map((r) => {
              const icon = r.querySelector('.rooms-menu__row-icon');
              const cs = getComputedStyle(icon);
              const b = icon.getBoundingClientRect();
              return { name: r.querySelector('.rooms-menu__row-name').textContent.trim(), tone: r.getAttribute('data-tone'), aria: r.getAttribute('aria-label'),
                icon: icon.innerHTML, bg: cs.backgroundColor, color: cs.color, size: [Math.round(b.width), Math.round(b.height)] };
            }));
            const rows = await read();
            const byName = Object.fromEntries(rows.map((r) => [r.name, r]));
            let ok;
            const detail = {};
            const tok = { ...(await tokens(page, ['--g-yellow', '--g-warn-soft', '--g-red-soft'], 'background')),
              ...(await tokens(page, ['--g-glyph-dark', '--g-warn-ink', '--g-red-ink', '--g-yellow-ink'])) };
            const each = Object.entries(WANT).map(([name, [tone, said]]) => {
              const r = byName[name];
              if (!r) return { name, ok: false, error: 'no row' };
              const [bg, ink] = tone ? TONES[device][tone] : [null, null];
              const look = !tone || ((!bg || r.bg === tok[bg]) && r.color === tok[ink]);
              return { name, ok: r.tone === tone && r.aria === (said ? `${name}, ${said}` : null) && look, tone: r.tone, aria: r.aria, look };
            });
            const circle = device !== 'phone' || rows.every((r) => r.size[0] === 32 && r.size[1] === 32);
            // live: the window closes while the menu is open: the bedroom is back to its own symbol, yellow
            await ev(page, () => window.__hapulseDemo.patch('binary_sensor.bedroom_window', { state: 'off' }));
            const live = await page.waitForFunction(() => [...document.querySelectorAll('.rooms-menu--open .rooms-menu__row')]
              .find((r) => r.querySelector('.rooms-menu__row-name').textContent.trim() === 'Bedroom')?.getAttribute('data-tone') === 'on', null, { timeout: 3000 })
              .then(() => true, () => false);
            await sleep(400);
            await settleAnimations(page);
            const after = Object.fromEntries((await read()).map((r) => [r.name, r]));
            const liveOk = live && after.Bedroom.aria === `Bedroom, ${say('glas.hero.lightsOn.one', 1)}` && after.Bedroom.icon !== byName.Bedroom.icon;
            ok = each.every((x) => x.ok) && circle && liveOk;
            Object.assign(detail, { each, circle, live, liveOk });
            await page.keyboard.press('Escape');
            await sleep(200);
            res[`${device}-${style}-rooms`] = { ok, ...detail };
          } catch (e) {
            res[`${device}-${style}-rooms`] = { ok: false, error: String(e.message).slice(0, 200) };
          }
          await close();
        }
      }

      if (menuPart('all')) {
        for (const [device, mode] of [['phone', 'light'], ['desktop', 'dark']]) {
          for (const [kind, trigger, extra] of [['climate', '.climate-card .g-card-head__open', {}], ['blinds', '.blinds-card .g-card-head__open', { customization: { hiddenSections: [] } }]]) {
            const { page, close } = await open(device, 'glas', '/', { mode, ...extra });
            try {
              await reachClick(page, trigger);
              await page.waitForFunction(() => [...document.querySelectorAll('[role="dialog"]')]
                .some((d) => !d.closest('.g-sheet-ghost') && d.querySelector('.g-win-list')), null, { timeout: 4000 });
              await sleep(200);
              await settleAnimations(page);
              const tok = await tokens(page, ['--g-fill'], 'background');
              const got = await ev(page, (k) => {
                const d = [...document.querySelectorAll('[role="dialog"]')].find((x) => !x.closest('.g-sheet-ghost'));
                const grid = d.querySelector('.g-win-list');
                const round = (v) => Math.round(v * 10) / 10;
                const box = (e) => e && { w: round(e.getBoundingClientRect().width), h: round(e.getBoundingClientRect().height),
                  bg: getComputedStyle(e).backgroundColor, r: getComputedStyle(e).borderRadius };
                const btns = (sel) => [...grid.querySelectorAll(sel)].map(box);
                if (k === 'climate') {
                  return { cards: grid.querySelectorAll('.g-rtile').length, btns: btns('.g-rtile__step button'), plan: grid.querySelectorAll('.g-win-tile .heating-strip').length };
                }
                const name = grid.querySelector('.g-blind-row__name');
                return { cards: grid.querySelectorAll('.g-blind-row').length, window: box(grid.querySelector('.g-blind-row .g-blindw')),
                  name: name && `${getComputedStyle(name).fontSize}/${getComputedStyle(name).fontWeight}`, btns: btns('.g-blind-row .g-round'), all: btns('.g-win-all > button') };
              }, kind);
              await shut(page);
              const near = (v, w) => v != null && Math.abs(v - w) < 0.6;
              const ok = kind === 'climate'
                ? got.cards >= 2 && got.plan === 1 && got.btns.length >= 2 && got.btns.every((x) => near(x.w, 44) && near(x.h, 36))
                : got.cards >= 1 && !!got.window && near(got.window.w, 48) && near(got.window.h, 48) && got.name === '17px/600'
                  && got.btns.length >= 3 && got.btns.every((x) => near(x.w, 44) && near(x.h, 44) && x.bg === tok['--g-fill'] && x.r === '50%')
                  && got.all.length === 2 && got.all.every((x) => x.h >= 44);
              res[`${device}-all-${kind}`] = { ok, ...got };
            } catch (e) {
              res[`${device}-all-${kind}`] = { ok: false, error: String(e.message).slice(0, 200) };
            }
            await close();
          }
        }
      }

      out.pagesMenus = res;
      out.pagesMenusOk = Object.keys(res).length > 0 && Object.values(res).every((r) => r.ok);
    });

    // ---- pagesSettingsSplit: from 1100 px the settings' list fills the window from edge to edge wherever the page
    //      beside it is scrolled to, scrolls for itself to its last row, and its title lies over the scroll edge ----
    await block('pagesSettingsSplit', async () => {
      const res = {};
      for (const [width, height] of [[1510, 730], [1180, 820], [1100, 600]]) {
        const { page, close } = await open('desktop', 'glas', '/settings/devices/none', { viewport: { width, height } });
        try {
          // (a page that is longer than the window: the devices without a room)
          const look = (share) => ev(page, async (at) => {
            const doc = document.scrollingElement;
            doc.scrollTo({ top: (doc.scrollHeight - innerHeight) * at, behavior: 'instant' });
            await new Promise((r) => setTimeout(r, 100));
            const list = document.querySelector('.g-set-split__list');
            const { top, bottom } = list.getBoundingClientRect();
            return { y: Math.round(scrollY), top: Math.round(top), bottom: Math.round(bottom),
              over: Number(getComputedStyle(list).zIndex) > Number(getComputedStyle(document.querySelector('.g-edge')).zIndex) };
          }, share);
          const at = [await look(0), await look(0.5), await look(1)];
          const last = await ev(page, () => {
            const list = document.querySelector('.g-set-split__list');
            list.scrollTo({ top: list.scrollHeight, behavior: 'instant' });
            return Math.round([...list.querySelectorAll('.g-set-row')].at(-1).getBoundingClientRect().bottom);
          });
          res[`${width}x${height}`] = {
            ok: at[2].y > 0 && at.every((a) => a.top === 0 && a.bottom === height && a.over) && last > 0 && last <= height, at, last,
          };
        } catch (e) {
          res[`${width}x${height}`] = { ok: false, error: String(e.message).slice(0, 160) };
        }
        await close();
      }
      out.pagesSettingsSplit = res;
      out.pagesSettingsSplitOk = Object.values(res).every((r) => r.ok);
    });

    out.pagesPageErrors = pageErrors;
    return ran.every((k) => out[k + 'Ok']) && pageErrors.length === 0;
  }

  // ---- Scenes for `shoot` (its paused clock: only `run` moves time): a page in edit mode with its bars (as
  //      `home-edit` does on the overview). On a phone edit mode opens from the avatar menu. ----
  const editScene = (p) => ({ path: p, act: async (page) => {
    const press = async (sel, text) => {
      const done = await page.evaluate(([s, t]) => {
        const b = [...document.querySelectorAll(s)].find((e) => e.getClientRects().length && (!t || e.textContent.includes(t)));
        if (b) b.click();
        return !!b;
      }, [sel, text]);
      await run(page, 200);
      await settleAnimations(page);
      return done;
    };
    const done = page.viewportSize().width < 900
      ? (await press('.g-avatar__btn')) && (await press('.g-avatar-menu__item', DE['glas.avatar.edit']))
      : await press('.g-edit-capsule');
    await page.evaluate(() => window.scrollTo({ top: 0, behavior: 'instant' }));
    await run(page, 100);
    await settleAnimations(page);
    return done ? '' : 'no edit toggle';
  } });
  const scenes = {
    'security-edit': editScene('/security'),
    'energy-edit': editScene('/energy'),
    'music-edit': editScene('/music'),
    'automations-edit': editScene('/automations'),
    'scenes-edit': editScene('/scenes'),
    'system-edit': editScene('/system'),
  };

  return { pagesChecks, scenes };
};
