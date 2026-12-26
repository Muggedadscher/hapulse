/**
 * [fork] Appearance = the base theme (`applyTheme`) plus the style "Glas" (since 2026-12-17 the only style).
 *
 * `applyAppearance` calls `applyTheme` first, then writes `glasCssVars(…)` from @hapulse/core inline on :root — the
 * base token names (so every component shows the iOS palette without its own CSS) plus the Glas-own `--g-*`
 * variables — and sets `data-style="glas"`, which the Glas stylesheets (`styles/glas/`) key on. `prefers-contrast: more` and `prefers-reduced-transparency` are read here
 * and written as values (plan K9/K13), so `glasTokens.ts` stays the only source of numbers.
 *
 * Plan: docs/glas/PLAN-ETAPPE-0-1.md §3.3. Settings fields: `customization.uiStyle`, `.glassStrength`,
 * `.reduceTransparency` (GLOBAL).
 *
 * Dark subtree (GLAS-PLAN §1.2 point 5, plan docs/glas/PLAN-ETAPPE-6.md K103): in Glas a `<style id="glas-dark-scope">`
 * holds the same variables in dark mode for `[data-glas-scheme="dark"]` — while the camera page (always dark) is shown,
 * AppLayout puts that attribute on the content column, which then gets the dark palette whatever this device's mode;
 * windows, panels and toasts opened meanwhile get it too (`IMMERSIVE_FLOATING`, Etappe 7). Meanwhile the browser colour is the dark page's too (`setImmersiveThemeColor`, GlasRuntime).
 */

import { DAY_SKY, glasCssVars, GLAS_COLORS, GLAS_STRENGTHS } from '@hapulse/core';
import type { DayPart, GlasStrength, UiStyle } from '@hapulse/core';
import { applyTheme, resolveMode } from './themes';
import type { ResolvedMode, ThemeMode, ThemeName } from './themes';
import { effectiveMode } from '../stores/settingsStore';

export interface AppearanceInput {
  theme: ThemeName;
  /** Effective mode of this device (`modeOverride` already applied) */
  mode: ThemeMode;
  accentHue?: number | undefined;
  uiStyle: UiStyle;
  glassStrength: GlasStrength;
  reduceTransparency: boolean;
}

/** What this device asks for (system settings) and what its browser can do. */
export interface MediaEnv {
  contrastMore: boolean;
  reducedTransparency: boolean;
  supportsLinear: boolean;
}

export interface StyleFields {
  uiStyle: UiStyle;
  glassStrength: GlasStrength;
  reduceTransparency: boolean;
}

/** What a device without stored settings shows. Always Glas (since 2026-12-17). */
export const DEFAULT_STYLE: StyleFields = { uiStyle: 'glas', glassStrength: 'clear', reduceTransparency: false };

/**
 * Since 2026-12-17 always Glas, whatever is stored (Jannick: Klassisch is removed). A stored `'classic'` stays in the
 * settings untouched, so reverting this change brings the old choice back.
 */
export const normalizeUiStyle = (_v: unknown): UiStyle => 'glas';
export const normalizeGlassStrength = (v: unknown): GlasStrength =>
  (GLAS_STRENGTHS as readonly unknown[]).includes(v) ? (v as GlasStrength) : 'clear';

/** The style fields of a (possibly old or hand-edited) customization object, normalized. */
export function styleFields(c: { uiStyle?: unknown; glassStrength?: unknown; reduceTransparency?: unknown } | null | undefined): StyleFields {
  return {
    uiStyle: normalizeUiStyle(c?.uiStyle),
    glassStrength: normalizeGlassStrength(c?.glassStrength),
    reduceTransparency: c?.reduceTransparency === true,
  };
}

/** Pure: the settings-store slice → what `applyAppearance` needs. `modeOverride` (this device) wins over `mode`. */
export function resolveAppearance(s: {
  theme: ThemeName;
  mode: ThemeMode;
  modeOverride?: ThemeMode | null;
  accentHue?: number | undefined;
  customization: { uiStyle?: unknown; glassStrength?: unknown; reduceTransparency?: unknown };
}): AppearanceInput {
  return { theme: s.theme, mode: effectiveMode(s), accentHue: s.accentHue, ...styleFields(s.customization) };
}

/**
 * Pure, for the pre-paint in main.tsx (the persisted store has not hydrated yet): the style fields from the raw
 * `hapulse:settings` value. Missing, broken or old data → Glas.
 */
export function readPersistedStyle(raw: string | null): StyleFields {
  if (!raw) return { ...DEFAULT_STYLE };
  try {
    const parsed = JSON.parse(raw) as { state?: { customization?: Record<string, unknown> } } | null;
    const c = parsed?.state?.customization;
    return c && typeof c === 'object' ? styleFields(c) : { ...DEFAULT_STYLE };
  } catch {
    return { ...DEFAULT_STYLE };
  }
}

const media = (query: string): MediaQueryList | null =>
  typeof window !== 'undefined' && typeof window.matchMedia === 'function' ? window.matchMedia(query) : null;

const CONTRAST_MORE = '(prefers-contrast: more)';
const REDUCED_TRANSPARENCY = '(prefers-reduced-transparency: reduce)';

export function readMediaEnv(): MediaEnv {
  return {
    contrastMore: media(CONTRAST_MORE)?.matches ?? false,
    reducedTransparency: media(REDUCED_TRANSPARENCY)?.matches ?? false,
    supportsLinear:
      typeof CSS !== 'undefined' && typeof CSS.supports === 'function'
        ? CSS.supports('transition-timing-function', 'linear(0, 1)')
        : false,
  };
}

/** Glas strength in effect: "opaque" when the admin's switch, the system or more contrast asks for it. */
export function effectiveStrength(a: Pick<AppearanceInput, 'glassStrength' | 'reduceTransparency'>, env: MediaEnv): GlasStrength {
  return a.reduceTransparency || env.reducedTransparency || env.contrastMore ? 'opaque' : a.glassStrength;
}

/** Id of the style element with the dark subtree's variables. */
export const DARK_SCOPE_ID = 'glas-dark-scope';

/**
 * What floats over the page from `<body>` (windows, the header's panels, toasts): while the camera page is shown it lies
 * over that dark page, so it takes the dark scheme too (Etappe 7, K109 — the light date window over the black page fell
 * to 2.7:1).
 */
export const IMMERSIVE_FLOATING = ['.modal-backdrop', '.notifications-panel', '.user-avatar-menu__panel', '.g-avatar-menu', '.toaster'] as const;

/** [fork] Windows that are dark in light mode too: the doorbell's call screen (like an incoming FaceTime call). */
export const ALWAYS_DARK = ['.modal-backdrop:has(> .modal-panel.doorbell-call)'] as const;

/**
 * Pure: the rule for the dark subtree — the Glas variables of dark mode on `[data-glas-scheme='dark']` and, while the
 * camera page is shown (`data-g-immersive`), on the floating surfaces.
 */
export function darkScopeCss(vars: Readonly<Record<string, string>>): string {
  const decls = Object.entries(vars).map(([name, value]) => `${name}: ${value};`);
  const floating = IMMERSIVE_FLOATING.map((sel) => `:root[data-style='glas'][data-g-immersive] ${sel}`).join(', ');
  const always = ALWAYS_DARK.map((sel) => `:root[data-style='glas'] ${sel}`).join(', '); // [fork] doorbell
  return `:root[data-style='glas'] [data-glas-scheme='dark'], ${floating}, ${always} { color-scheme: dark; ${decls.join(' ')} }`;
}

/** What the last `applyAppearance` decided the browser colour from (null = not applied yet). */
let themeColorBase: { resolved: ResolvedMode } | null = null;
/** The camera page is shown (Glas, K103): its dark page sets the browser colour meanwhile. */
let immersiveColor = false;
/** The overview is shown: the browser colour continues its sky. */
let skyColor: DayPart | null = null;

function syncThemeColor(): void {
  const meta = document.querySelector<HTMLMetaElement>('meta[name="theme-color"]');
  if (!meta || !themeColorBase) return;
  const { resolved } = themeColorBase;
  const color = immersiveColor ? GLAS_COLORS.dark.bg : skyColor ? DAY_SKY[resolved][skyColor].top : GLAS_COLORS[resolved].bg;
  if (meta.getAttribute('content') !== color) meta.setAttribute('content', color);
}

/** While the camera page is shown, the browser colour is its dark page's (GlasRuntime). */
export function setImmersiveThemeColor(on: boolean): void {
  if (immersiveColor === on) return;
  immersiveColor = on;
  if (typeof document !== 'undefined') syncThemeColor();
}

/** While the overview is shown, the browser colour is the top of its sky (HomeSky). */
export function setSkyThemeColor(part: DayPart | null): void {
  if (skyColor === part) return;
  skyColor = part;
  if (typeof document !== 'undefined') syncThemeColor();
}

/** `--g-sky-<part>-top` and `-middle`: the overview's sky (core `DAY_SKY`). */
function skyVars(mode: ResolvedMode): Record<string, string> {
  return Object.fromEntries(Object.entries(DAY_SKY[mode]).flatMap(([part, sky]) => [
    [`--g-sky-${part}-top`, sky.top],
    [`--g-sky-${part}-middle`, sky.middle],
  ]));
}

function inlineGlasNames(style: CSSStyleDeclaration): string[] {
  const out: string[] = [];
  for (let i = 0; i < style.length; i++) {
    const name = style.item(i);
    if (name.startsWith('--g-')) out.push(name);
  }
  return out;
}

/**
 * The last applied state: the settings store calls `applyAppearance` on every change, and most changes are not about
 * the appearance — Glas would otherwise rewrite ~145 properties on :root each time.
 */
let last: { root: HTMLElement; key: string } | null = null;

/** Apply theme + style to <html>. Call wherever `applyTheme` was called. */
export function applyAppearance(a: AppearanceInput, env: MediaEnv = readMediaEnv()): void {
  if (typeof document === 'undefined') return;
  const root = document.documentElement;
  const resolved = resolveMode(a.mode);
  const key = JSON.stringify([a.theme, a.mode, resolved, a.accentHue ?? null, a.uiStyle, a.glassStrength, a.reduceTransparency,
    env.contrastMore, env.reducedTransparency, env.supportsLinear]);
  if (last && last.root === root && last.key === key) return;

  // 1. The base theme (Glas overwrites its names below).
  applyTheme(a.theme, a.mode, a.accentHue);

  const strength = effectiveStrength(a, env);
  const vars = glasCssVars({ mode: resolved, accentHue: a.accentHue, strength, contrastMore: env.contrastMore, supportsLinear: env.supportsLinear });
  const own = { ...vars, ...skyVars(resolved) };

  // 2. No stale Glas variable survives (a value Glas no longer sets).
  for (const name of inlineGlasNames(root.style)) {
    if (!(name in own)) root.style.removeProperty(name);
  }
  // 3. Glas values (base names + --g-*).
  for (const [name, value] of Object.entries(own)) root.style.setProperty(name, value);

  // 4. Attributes the Glas CSS keys on.
  root.setAttribute('data-style', 'glas');
  root.setAttribute('data-glass', strength);
  if (env.contrastMore) root.setAttribute('data-contrast', 'more');
  else root.removeAttribute('data-contrast');

  // 5. The dark subtree: the same input in dark mode (in dark mode the variables just written).
  let scope = document.getElementById(DARK_SCOPE_ID);
  const dark = resolved === 'dark'
    ? vars
    : glasCssVars({ mode: 'dark', accentHue: a.accentHue, strength, contrastMore: env.contrastMore, supportsLinear: env.supportsLinear });
  const css = darkScopeCss(dark);
  if (!scope) {
    scope = document.createElement('style');
    scope.id = DARK_SCOPE_ID;
    document.head.appendChild(scope);
  }
  if (scope.textContent !== css) scope.textContent = css;

  // 6. Browser/status-bar colour: the Glas page background (the dark one while the camera page is shown).
  themeColorBase = { resolved };
  syncThemeColor();
  last = { root, key };
}

let unwatch: (() => void) | null = null;

/**
 * Replaces `watchSystemMode`: re-applies on OS changes — colour scheme (only in "auto", as before), more contrast and
 * reduced transparency. Pass a getter so the latest settings are read. Returns a cleanup function.
 */
export function watchAppearance(get: () => AppearanceInput): () => void {
  unwatch?.();
  const subs: (() => void)[] = [];
  const on = (query: string, relevant: (a: AppearanceInput) => boolean) => {
    const mql = media(query);
    if (!mql) return;
    const listener = () => {
      const a = get();
      if (relevant(a)) applyAppearance(a);
    };
    mql.addEventListener('change', listener);
    subs.push(() => mql.removeEventListener('change', listener));
  };
  on('(prefers-color-scheme: dark)', (a) => a.mode === 'auto');
  on(CONTRAST_MORE, () => true);
  on(REDUCED_TRANSPARENCY, () => true);
  const stop = () => {
    subs.forEach((s) => s());
    subs.length = 0;
    if (unwatch === stop) unwatch = null;
  };
  unwatch = stop;
  return stop;
}
