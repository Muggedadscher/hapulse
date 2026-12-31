/** The web app's icon follows symbol and accent colour, by the same rule as the native app (HomeManagementTests.homeIcons). */
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { ACCENT_PRESETS, nearestAccentPreset } from '@hapulse/core';
import { afterEach, expect, test, vi } from 'vitest';
import { appIconSet, syncAppIcon } from '../src/app/appIcon';
import { APP_ICON_IDS } from '../src/components/ui/PulseLogo';

const icons = join(__dirname, '../public/icons');
afterEach(() => vi.unstubAllGlobals());

test('every colour with every symbol has its files, and nothing else is there', () => {
  const wanted = new Set<string>();
  for (const { hue } of ACCENT_PRESETS) for (const appIcon of APP_ICON_IDS) {
    const id = appIconSet({ appIcon, appIconHidden: false, accentHue: hue });
    for (const file of [`${id}.svg`, `${id}-180.png`, `${id}-192.png`, `${id}-512.png`, `${id}.webmanifest`]) wanted.add(file);
    const manifest = JSON.parse(readFileSync(join(icons, `${id}.webmanifest`), 'utf8')) as { icons: { src: string }[] };
    for (const { src } of manifest.icons) expect(existsSync(join(icons, '..', src)), src).toBe(true);
  }
  expect(wanted.size).toBe(8 * 8 * 5);
  expect(new Set(readdirSync(icons))).toEqual(wanted);
});

test('the nearest colour, as in the app', () => {
  for (const p of ACCENT_PRESETS) expect(nearestAccentPreset(p.hue)).toBe(p.id);
  expect([40, 359, 200, NaN].map(nearestAccentPreset)).toEqual(['orange', 'red', 'blue', 'orange']);
});

test('no symbol, a hidden and an unknown one show the house in the colour', () => {
  expect(appIconSet({ appIconHidden: false })).toBe('home');
  expect(appIconSet({ appIcon: 'pulse', appIconHidden: false })).toBe('pulse');
  expect(appIconSet({ appIcon: 'star', appIconHidden: true, accentHue: 211 })).toBe('blue-home');
  expect(appIconSet({ appIcon: 'nope', appIconHidden: false, accentHue: 211 })).toBe('blue-home');
});

test('a changed colour changes favicon, touch icon and manifest', () => {
  const links = new Map(['icon', 'apple-touch-icon', 'manifest'].map((rel) => [`link[rel="${rel}"]`, { href: '' }]));
  vi.stubGlobal('document', { querySelector: (q: string) => links.get(q) ?? null });
  const hrefs = () => [...links.values()].map((l) => l.href);
  syncAppIcon({ appIcon: 'home', appIconHidden: false });
  expect(hrefs()).toEqual(['/icons/home.svg', '/icons/home-180.png', '/icons/home.webmanifest']);
  syncAppIcon({ appIcon: 'home', appIconHidden: false, accentHue: 135 });
  expect(hrefs()).toEqual(['/icons/green-home.svg', '/icons/green-home-180.png', '/icons/green-home.webmanifest']);
});
