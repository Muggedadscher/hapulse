#!/usr/bin/env node
/**
 * The app's icons on the Home Screen: one for every symbol and accent colour of "Name und Farbe"
 * (App/Resources/Assets.xcassets/Icon-<colour>-<symbol>.appiconset). `AppBrand.homeIcon` names them, `HomeIcon` sets them.
 * Orange with the house is the standard icon: `AppIcon` is a copy of it, and its own set stays for phones that chose it
 * before it was the standard one (`AppBrand.homeScreenShows`). The glyphs are those of the web's icons
 * (apps/dashboard/public/icons/*.svg, from gen-app-icons.mjs there), the colours those of the app (`glasAccent`); orange
 * keeps the gold of the web's icons.
 *
 * Run from the repo root after `npm run build -w @hapulse/core`: node apps/ios/tools/app-icons.mjs
 * Needs headless Chromium (`chromium` on PATH, or CHROMIUM=<path>). The pictures are checked in.
 */
import { execFile } from 'node:child_process';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { glasAccent } from '../../../packages/core/dist/glasTokens.js';

const ROOT = fileURLToPath(new URL('../../..', import.meta.url));
const CATALOG = join(ROOT, 'apps/ios/App/Resources/Assets.xcassets');
// HomeManagement.accents and .symbols
const COLOURS = { orange: undefined, red: 3, pink: 349, purple: 280, indigo: 241, blue: 211, teal: 189, green: 135 };
const SYMBOLS = ['home', 'pulse', 'sparkles', 'zap', 'star', 'heart', 'flame', 'leaf'];
const GOLD = '#e8a84b', DARK = '#1c1610';
const run = promisify(execFile);
const work = mkdtempSync(join(tmpdir(), 'hapulse-icons-'));

for (const old of readdirSync(CATALOG).filter((d) => /^Icon-.*\.appiconset$/.test(d))) rmSync(join(CATALOG, old), { recursive: true });
const jobs = Object.entries(COLOURS).flatMap(([colour, hue]) => SYMBOLS.map((symbol) => ({ colour, hue, symbol })));

async function draw({ colour, hue, symbol }) {
  const name = `Icon-${colour}-${symbol}`, dir = join(CATALOG, `${name}.appiconset`), page = join(work, `${name}.html`);
  const accent = glasAccent(hue, 'light');
  const [back, front] = hue === undefined ? [GOLD, DARK] : [accent.prominent, accent.onProminent];
  // iOS rounds the corners itself
  const svg = readFileSync(join(ROOT, `apps/dashboard/public/icons/${symbol}.svg`), 'utf8')
    .replace(' rx="128"', '').replaceAll(GOLD, back).replaceAll(DARK, front).replace('width="512" height="512"', 'width="1024" height="1024" style="display:block"');
  writeFileSync(page, `<html><body style="margin:0">${svg}</body></html>`);
  mkdirSync(dir);
  await run(process.env.CHROMIUM ?? 'chromium', ['--headless=new', '--no-sandbox', '--disable-gpu', '--hide-scrollbars', '--force-device-scale-factor=1',
    `--user-data-dir=${join(work, name)}`, '--window-size=1024,1024', `--screenshot=${join(dir, `${name}.png`)}`, `file://${page}`]);
  writeFileSync(join(dir, 'Contents.json'), `${JSON.stringify({
    images: [{ filename: `${name}.png`, idiom: 'universal', platform: 'ios', size: '1024x1024' }],
    info: { author: 'xcode', version: 1 },
  }, null, 2)}\n`);
}

try {
  await Promise.all(Array.from({ length: 4 }, async () => {
    for (let job = jobs.shift(); job; job = jobs.shift()) await draw(job);
  }));
} finally {
  rmSync(work, { recursive: true, force: true });
}
copyFileSync(join(CATALOG, 'Icon-orange-home.appiconset/Icon-orange-home.png'), join(CATALOG, 'AppIcon.appiconset/AppIcon-1024.png'));
console.log(`${readdirSync(CATALOG).filter((d) => d.startsWith('Icon-')).length} icons`);
