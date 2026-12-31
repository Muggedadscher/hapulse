#!/usr/bin/env node
/**
 * [fork] Generate the home-screen / favicon set for every symbol and accent colour (Settings → Name und Farbe):
 * public/icons/<symbol>.svg + .webmanifest in the default orange, <colour>-<symbol>.… for the other seven, as in the
 * native app (apps/ios/tools/app-icons.mjs). The checked-in orange SVGs are the source of the glyphs, the app draws from
 * them too; only a symbol that has none yet is read from lucide-react.
 *
 * PNG sizes (180 apple-touch, 192, 512 maskable) are rendered from the SVGs with Playwright (as in glas-shots.cjs) where
 * they are missing, with `--all` every one. All outputs are committed.
 *
 *   npm run build -w @hapulse/core && NODE_PATH=$(npm root -g) node apps/dashboard/scripts/gen-app-icons.mjs [--all]
 */
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { ACCENT_PRESETS } from '../../../packages/core/dist/accentPresets.js';
import { glasAccent } from '../../../packages/core/dist/glasTokens.js';

const here = dirname(fileURLToPath(import.meta.url));
const pub = join(here, '..', 'public', 'icons');
const require = createRequire(import.meta.url);
const lucideIcons = join(dirname(require.resolve('lucide-react/package.json')), 'dist', 'esm', 'icons');

const BG = '#e8a84b', FG = '#1c1610';          // = public/icon.svg (aurora accent / on-accent)
const SYMBOLS = ['home', 'pulse', 'sparkles', 'zap', 'star', 'heart', 'flame', 'leaf']; // = PulseLogo.APP_ICON_IDS

/** The drawing of a symbol in FG, without its square. */
async function glyph(symbol) {
  const file = join(pub, `${symbol}.svg`);
  if (existsSync(file)) return /<rect [^>]*\/>([\s\S]*)<\/svg>/.exec(readFileSync(file, 'utf8'))[1];
  const { __iconData } = await import(pathToFileURL(join(lucideIcons, `${symbol}.mjs`)).href);
  if (!__iconData) throw new Error(`lucide-react has "${symbol}" only as another name of an icon`);
  // PulseLogo: glyph = 56 % of the square, stroke 2.25 in 24-unit space
  const size = 512 * 0.56, off = (512 - size) / 2, k = size / 24;
  const els = __iconData.node.map(([tag, attrs]) => `<${tag} ${Object.entries(attrs).filter(([a]) => a !== 'key').map(([a, v]) => `${a}="${v}"`).join(' ')}/>`).join('');
  return `<g transform="translate(${off} ${off}) scale(${k})" fill="none" stroke="${FG}" stroke-width="2.25" stroke-linecap="round" stroke-linejoin="round">${els}</g>`;
}

const png = [];
for (const symbol of SYMBOLS) {
  const drawing = await glyph(symbol);
  for (const { id: colour, hue } of ACCENT_PRESETS) {
    const accent = glasAccent(hue, 'light');
    // orange keeps the gold of public/icon.svg
    const [bg, fg] = hue === undefined ? [BG, FG] : [accent.prominent, accent.onProminent];
    const id = hue === undefined ? symbol : `${colour}-${symbol}`;
    const svg = `<svg width="512" height="512" viewBox="0 0 512 512" fill="none" xmlns="http://www.w3.org/2000/svg"><rect width="512" height="512" rx="128" fill="${bg}"/>${drawing.replaceAll(FG, fg)}</svg>\n`;
    writeFileSync(join(pub, `${id}.svg`), svg);
    const manifest = {
      name: 'HAPulse', short_name: 'HAPulse', description: 'Your Home Assistant, beautifully simplified.',
      id: '/', start_url: '/', scope: '/', display: 'standalone', background_color: '#161310', theme_color: '#161310',
      icons: [
        { src: `/icons/${id}-192.png`, sizes: '192x192', type: 'image/png', purpose: 'any' },
        { src: `/icons/${id}-512.png`, sizes: '512x512', type: 'image/png', purpose: 'any maskable' },
        { src: `/icons/${id}.svg`, sizes: 'any', type: 'image/svg+xml', purpose: 'any' },
      ],
    };
    writeFileSync(join(pub, `${id}.webmanifest`), JSON.stringify(manifest, null, 2) + '\n');
    for (const px of [180, 192, 512]) png.push({ svg, px, file: join(pub, `${id}-${px}.png`) });
  }
}

const todo = png.filter(({ file }) => process.argv.includes('--all') || !existsSync(file));
if (todo.length) {
  const browser = await require('playwright').chromium.launch();
  const page = await browser.newPage();
  for (const { svg, px, file } of todo) {
    await page.setViewportSize({ width: px, height: px });
    await page.setContent(`<body style="margin:0">${svg.replace('width="512" height="512"', `width="${px}" height="${px}" style="display:block"`)}</body>`);
    await page.screenshot({ path: file, omitBackground: true });
  }
  await browser.close();
}
console.log(`${png.length / 3} icons, ${todo.length} PNG drawn`);
