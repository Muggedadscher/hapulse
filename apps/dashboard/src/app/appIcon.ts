/**
 * [fork] Favicon / home-screen icon / web-app manifest follow symbol and accent colour of Settings → "Name und Farbe",
 * as the native app's icon does: every symbol has a generated set per colour under /icons
 * (apps/dashboard/scripts/gen-app-icons.mjs); a colour of the user's own from the former slider takes the nearest of the
 * eight. 'pulse' is the default and the fallback for a hidden or unknown symbol. iOS reads the touch icon only when the
 * app is added to the home screen; browsers pick the favicon change up live.
 */
import { nearestAccentPreset } from '@hapulse/core';
import { APP_ICON_IDS } from '../components/ui/PulseLogo';

let current = '';

export interface AppIconChoice {
  appIcon?: string | undefined;
  appIconHidden: boolean;
  accentHue?: number | undefined;
}

/** The icon set's name: `<symbol>` in the default orange, `<colour>-<symbol>` else. */
export function appIconSet({ appIcon, appIconHidden, accentHue }: AppIconChoice): string {
  const symbol = !appIconHidden && appIcon && (APP_ICON_IDS as readonly string[]).includes(appIcon) ? appIcon : 'pulse';
  const colour = nearestAccentPreset(accentHue);
  return colour === 'orange' ? symbol : `${colour}-${symbol}`;
}

export function syncAppIcon(choice: AppIconChoice): void {
  const id = appIconSet(choice);
  if (id === current || typeof document === 'undefined') return;
  current = id;
  const set = (selector: string, href: string) => { const el = document.querySelector<HTMLLinkElement>(selector); if (el) el.href = href; };
  set('link[rel="icon"]', `/icons/${id}.svg`);
  set('link[rel="apple-touch-icon"]', `/icons/${id}-180.png`);
  set('link[rel="manifest"]', `/icons/${id}.webmanifest`);
}
