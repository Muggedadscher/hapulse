/**
 * [fork] The settings as a file: which file is one, what loading it changes, the lines that say so before anything
 * happens, and the way back. The same rules as the iOS app's `SettingsBackup.swift`; what one writes the other reads.
 *
 * Loading breaks nothing with an old file: the addresses of Sentinel, Music Assistant and HAPulse stay as they are
 * (the file has no token for them), and a setting the file does not know yet stays, too, instead of going back to its
 * default.
 */

import { DEFAULT_CUSTOMIZATION, importedCustomization, isThemeMode, migrateTheme, parseLanguagePref } from './settingsModel.js';
import type { CustomizationSettings, ScopedState } from './settingsModel.js';
import { GLOBAL_TOP_KEYS, USER_CUSTOMIZATION_KEYS, USER_TOP_KEYS, extractGlobal, extractUser } from './settingsScope.js';

export const BACKUP_FILE_NAME = 'hapulse-settings.json';
/** Larger files are no settings. */
export const BACKUP_MAX_BYTES = 5_000_000;

type Fields = Record<string, unknown>;

const isObj = (v: unknown): v is Fields => typeof v === 'object' && v !== null && !Array.isArray(v);
const isIds = (v: unknown): v is string[] => Array.isArray(v) && v.every((x) => typeof x === 'string');

/** By value, whatever the order of an object's keys; `undefined` and `null` both mean "not set". */
function same(a: unknown, b: unknown): boolean {
  if (a == null || b == null) return a == null && b == null;
  if (Array.isArray(a)) return Array.isArray(b) && a.length === b.length && a.every((x, i) => same(x, b[i]));
  if (isObj(a)) return isObj(b) && [...new Set([...Object.keys(a), ...Object.keys(b)])].every((k) => same(a[k], b[k]));
  return a === b;
}

// ---- reading ----

/** The settings in a file, or null when it is none of ours. One without `customization` is none: it would reset everything. */
export function readBackup(text: string): Fields | null {
  let d: unknown;
  try {
    d = JSON.parse(text);
  } catch {
    return null;
  }
  if (!isObj(d) || !isObj(d['customization'])) return null;
  const c = d['customization'];
  if (d['theme'] !== undefined && !migrateTheme(d['theme'])) return null;
  if (d['mode'] !== undefined && !isThemeMode(d['mode'])) return null;
  if (d['accentHue'] !== undefined && !Number.isFinite(d['accentHue'])) return null;
  if (!isIds(c['roomOrder']) || !isIds(c['hiddenRooms']) || !isIds(c['hiddenEntities'])) return null;
  if (!isObj(c['entityOverrides']) || !Object.values(c['entityOverrides']).every(isObj)) return null;
  return d;
}

// ---- loading ----

/** Fields to set; `undefined` = the field goes. `own` is what belongs to the user alone. */
export interface BackupChange {
  top: Fields;
  custom: Fields;
  own: Fields;
}

/** The connections' addresses. */
const CONNECTIONS = new Set(['scryptedUrl', 'maServerUrl', 'hapulseUrl']);
/** A file leaves out what is not set: for these that is the standard one, the rest is just unknown. */
const UNSET_COUNTS = new Set<string>(['accentHue', 'appName', 'appIcon']);

export function isEmptyChange({ top, custom, own }: BackupChange): boolean {
  return [top, custom, own].every((x) => Object.keys(x).length === 0);
}

/** The change `file` (from `readBackup`) makes to `current`. */
export function backupChange(file: Fields, current: ScopedState): BackupChange {
  const given = file['customization'] as Fields;
  const theme = migrateTheme(file['theme']);
  const text = (v: unknown) => (typeof v === 'string' ? v : undefined);
  const next: ScopedState = {
    ...current,
    theme: theme?.theme ?? current.theme,
    mode: isThemeMode(file['mode']) ? file['mode'] : (theme?.mode ?? current.mode),
    accentHue: file['accentHue'] as number | undefined,
    appName: text(file['appName']),
    appIcon: text(file['appIcon']),
    appIconHidden: file['appIconHidden'] === true,
    language: parseLanguagePref(file['language'], 'auto'),
    userName: text(file['userName']),
    customization: importedCustomization(current.customization, given),
  };
  const out: BackupChange = { top: {}, custom: {}, own: {} };
  const from = extractGlobal(current);
  const to = extractGlobal(next);
  for (const k of GLOBAL_TOP_KEYS) {
    if (same(from[k], to[k]) || (file[k] === undefined && !UNSET_COUNTS.has(k))) continue;
    out.top[k] = to[k] ?? undefined;
  }
  const a = from.customization as Fields;
  const defaults = DEFAULT_CUSTOMIZATION as unknown as Fields;
  for (const [k, v] of Object.entries(to.customization)) {
    if (same(a[k], v) || CONNECTIONS.has(k)) continue;
    // not in the file: only what a migration made of the file's other fields, never a plain default
    if (given[k] === undefined && same(v, defaults[k])) continue;
    out.custom[k] = v;
  }
  const mine = extractUser(current);
  const theirs = extractUser(next);
  for (const k of USER_TOP_KEYS) if (file[k] !== undefined && !same(mine[k], theirs[k])) out.own[k] = theirs[k] ?? undefined;
  for (const k of USER_CUSTOMIZATION_KEYS) if (given[k] !== undefined && !same(mine[k], theirs[k])) out.own[k] = theirs[k];
  return out;
}

const isUserTop = (k: string) => (USER_TOP_KEYS as readonly string[]).includes(k);

/** The state after a change. */
export function applyBackupChange(s: ScopedState, { top, custom, own }: BackupChange): Partial<ScopedState> {
  const entries = Object.entries(own);
  return {
    ...top,
    ...Object.fromEntries(entries.filter(([k]) => isUserTop(k))),
    customization: { ...s.customization, ...custom, ...Object.fromEntries(entries.filter(([k]) => !isUserTop(k))) } as CustomizationSettings,
  };
}

/** The way back from `loaded`: its fields as they are in `before`. */
export function backupUndo(loaded: BackupChange, before: ScopedState): BackupChange {
  const s = before as unknown as Fields;
  const c = before.customization as unknown as Fields;
  const pick = (keys: Fields, of: (k: string) => unknown) => Object.fromEntries(Object.keys(keys).map((k) => [k, of(k)]));
  return {
    top: pick(loaded.top, (k) => s[k]),
    custom: pick(loaded.custom, (k) => c[k]),
    own: pick(loaded.own, (k) => (isUserTop(k) ? s[k] : c[k])),
  };
}

/** `back` without the fields that no longer are what `loaded` wrote: another change came after it and stays. */
export function backupStillUndone(back: BackupChange, loaded: BackupChange, now: ScopedState): BackupChange {
  const is = backupUndo(loaded, now);
  const keep = (part: keyof BackupChange) =>
    Object.fromEntries(Object.entries(back[part]).filter(([k]) => same(is[part][k], loaded[part][k])));
  return { top: keep('top'), custom: keep('custom'), own: keep('own') };
}

// ---- what changes, for the question before loading ----

export const BACKUP_KINDS = ['rooms', 'hidden', 'names', 'color', 'homeName', 'symbol', 'layout', 'rest', 'favorites'] as const;
export type BackupKind = (typeof BACKUP_KINDS)[number];

export type BackupDifference = { kind: BackupKind } & (
  | { detail: 'count'; from: number; to: number }
  /** the accent's hue; undefined = the standard one */
  | { detail: 'hue'; from: number | undefined; to: number | undefined }
  | { detail: 'text'; from: string | undefined; to: string | undefined }
  /** changed, with nothing to count: another order, or as many as before but others */
  | { detail: 'changed' }
);

/** Migration marks and what Glas no longer shows: loaded, but nothing to tell about. */
const isSilent = (k: string) => k.endsWith('Migrated') || k === 'uiStyle';
const isLayout = (k: string) => /(Order|Spans|Heights|Sections)$/.test(k) || ['homeChips', 'hiddenNav', 'entityOrder'].includes(k);

/** The lines of the question, in `BACKUP_KINDS`' order. Empty = the file changes nothing anybody would see. */
export function backupDifferences(change: BackupChange, current: ScopedState): BackupDifference[] {
  const { top, custom, own } = change;
  const c = current.customization as unknown as Fields;
  const has = (k: string) => k in custom;
  const after = (k: string) => (has(k) ? custom[k] : c[k]);
  const length = (v: unknown) => (Array.isArray(v) ? v.length : 0);
  const names = (v: unknown) => (isObj(v) ? Object.values(v).filter((o) => isObj(o) && !!o['name']).length : 0);
  const out: BackupDifference[] = [];
  const changed = (kind: BackupKind) => out.push({ kind, detail: 'changed' });
  const count = (kind: BackupKind, from: number, to: number) => (from === to ? changed(kind) : out.push({ kind, detail: 'count', from, to }));

  if (has('roomOrder')) changed('rooms');
  const hidden = ['hiddenEntities', 'hiddenRooms'];
  if (hidden.some(has)) {
    count('hidden', hidden.reduce((n, k) => n + length(c[k]), 0), hidden.reduce((n, k) => n + length(after(k)), 0));
  }
  if (has('entityOverrides')) count('names', names(c['entityOverrides']), names(after('entityOverrides')));
  if ('accentHue' in top) out.push({ kind: 'color', detail: 'hue', from: current.accentHue, to: top['accentHue'] as number | undefined });
  if ('appName' in top) out.push({ kind: 'homeName', detail: 'text', from: current.appName, to: top['appName'] as string | undefined });
  if ('appIcon' in top || 'appIconHidden' in top) changed('symbol');
  const rest = Object.keys(custom).filter((k) => !['roomOrder', ...hidden, 'entityOverrides'].includes(k) && !isSilent(k));
  if (rest.some(isLayout)) changed('layout');
  // language, name, speaker and history range are only the user's own; `editingEnabled` does nothing any more
  if (Object.keys(own).some((k) => k !== 'favorites' && k !== 'editingEnabled') || rest.some((k) => !isLayout(k))) changed('rest');
  if ('favorites' in own) count('favorites', length(c['favorites']), length(own['favorites']));
  return out;
}
