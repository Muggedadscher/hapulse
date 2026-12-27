/**
 * [fork] The accent colours the settings offer: eight dots instead of the hue slider (Jannick, 2026-12-22, settings
 * draft 2). The stored value stays `accentHue` — a hue, or `undefined` for the default orange —, so settings from
 * before keep working in both directions: a hue that is none of these stays as it is (`accentPresetOf` → null) and the
 * settings show it as one more dot. What a hue looks like comes from `glasAccent` in glasTokens.ts.
 */

export type AccentPresetId = 'orange' | 'red' | 'pink' | 'purple' | 'indigo' | 'blue' | 'teal' | 'green';

export interface AccentPreset {
  id: AccentPresetId;
  /** `accentHue` of this colour; `undefined` = the default orange. */
  hue: number | undefined;
}

export const ACCENT_PRESETS: readonly AccentPreset[] = [
  { id: 'orange', hue: undefined },
  { id: 'red', hue: 3 },
  { id: 'pink', hue: 349 },
  { id: 'purple', hue: 280 },
  { id: 'indigo', hue: 241 },
  { id: 'blue', hue: 211 },
  { id: 'teal', hue: 189 },
  { id: 'green', hue: 135 },
];

/** The preset a stored hue is; null = a colour of the user's own from the former slider. */
export function accentPresetOf(hue: number | undefined): AccentPresetId | null {
  return ACCENT_PRESETS.find((p) => p.hue === hue)?.id ?? null;
}

/** The preset closest to a hue, for what comes in these colours only (the icon of the web app and of the native app). */
export function nearestAccentPreset(hue: number | undefined): AccentPresetId {
  if (hue === undefined || !Number.isFinite(hue)) return 'orange';
  // orange has no hue of its own: #FF9500
  const way = (p: AccentPreset) => {
    const d = Math.abs(hue - (p.hue ?? 35)) % 360;
    return Math.min(d, 360 - d);
  };
  return ACCENT_PRESETS.reduce((best, p) => (way(p) < way(best) ? p : best)).id;
}
