// [fork] Web and native app stay as equal as possible: every setting and every fork release says what the app does with
// it, and that statement matches the Swift code and docs/GLEICHSTAND.md.
import { readFileSync, readdirSync } from 'node:fs';
import { basename, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CUSTOMIZATION, DOORBELL_SETTING_DEFAULTS } from '@hapulse/core';
import { FORK_APP_SINCE, FORK_RELEASES } from '../../../packages/core/src/forkChangelog';
import { APP_CUSTOMIZATION, APP_DOORBELL, APP_TOP } from '../../../packages/core/src/settingsApp';
import type { AppUse } from '../../../packages/core/src/settingsApp';
import { DEVICE_TOP_KEYS, GLOBAL_TOP_KEYS, USER_TOP_KEYS } from '../src/stores/settingsScope';

const root = fileURLToPath(new URL('../../../', import.meta.url));

// ---- the app's Swift code ---------------------------------------------------------------------------------

/** Files that only store, sync or invent settings: a key in there says nothing about its effect in the app. */
const STORAGE = new Set(['SettingsRules.swift', 'SettingsWrite.swift', 'SettingsBackup.swift', 'SettingsState.swift', 'HomeSession.swift', 'DemoHA.swift']);

function swiftFiles(dir: string): { name: string; code: string }[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const p = join(dir, e.name);
    if (e.isDirectory()) return /Tests$|^\.build$/.test(e.name) ? [] : swiftFiles(p);
    // whole-line comments may name a key without reading it
    return e.name.endsWith('.swift') ? [{ name: basename(p), code: readFileSync(p, 'utf8').replace(/^\s*\/\/.*$/gm, '') }] : [];
  });
}

const swift = [join(root, 'apps/ios/App'), join(root, 'apps/ios/Packages')].flatMap(swiftFiles);
const using = swift.filter((f) => !STORAGE.has(f.name));

/** `SettingsState` gives some keys a typed accessor (`hapulseUrl` → `hapulseURL`): key → names of its accessors. */
const accessors = new Map<string, string[]>();
{
  let member = '';
  for (const line of swift.find((f) => f.name === 'SettingsState.swift')!.code.split('\n')) {
    member = /public (?:mutating )?(?:var|func) (\w+)/.exec(line)?.[1] ?? member;
    for (const [, key] of line.matchAll(/"(\w+)"/g)) accessors.set(key!, [...(accessors.get(key!) ?? []), member]);
  }
}

/** The Swift files in which a setting has an effect. */
function readers(key: string, files = using): string[] {
  const names = accessors.get(key) ?? [];
  const access = names.length ? new RegExp(`\\.(${names.join('|')})\\b`) : null;
  return files.filter((f) => f.code.includes(`"${key}"`) || access?.test(f.code)).map((f) => f.name);
}

const reads = (use: AppUse) => use === 'read' || (typeof use === 'object' && use.state === 'partial');

/** Lines like `weatherEntity: later, but read in Foo.swift`; empty = table and Swift code agree. */
function mismatches(table: Record<string, AppUse>, files = using): string[] {
  return Object.entries(table).flatMap(([key, use]) => {
    const found = readers(key, files);
    const state = typeof use === 'string' ? use : use.state;
    if (reads(use)) return found.length ? [] : [`${key}: ${state}, but no Swift file reads it`];
    return found.length ? [`${key}: ${state}, but read in ${found.join(', ')}`] : [];
  });
}

describe('settings in the app (packages/core/src/settingsApp.ts)', () => {
  it('every setting has an entry, and no entry is left over', () => {
    expect(Object.keys(APP_CUSTOMIZATION).sort()).toEqual(Object.keys(DEFAULT_CUSTOMIZATION).sort());
    expect(Object.keys(APP_DOORBELL).sort()).toEqual(['entityId', ...Object.keys(DOORBELL_SETTING_DEFAULTS)].sort());
    expect(Object.keys(APP_TOP).sort()).toEqual([...GLOBAL_TOP_KEYS, ...USER_TOP_KEYS, ...DEVICE_TOP_KEYS].sort());
  });

  it('every open or web-only setting says why', () => {
    for (const [key, use] of Object.entries({ ...APP_CUSTOMIZATION, ...APP_DOORBELL, ...APP_TOP })) {
      if (typeof use === 'object') expect(use.why.trim(), key).not.toBe('');
    }
  });

  it('the entries match what the Swift code reads', () => {
    expect(mismatches(APP_CUSTOMIZATION)).toEqual([]);
    // short names like "enabled" mean other things elsewhere
    expect(mismatches(APP_DOORBELL, using.filter((f) => f.name.startsWith('Doorbell')))).toEqual([]);
    // "mode", "language" and "theme" do too, so only the read ones are checked here
    expect(mismatches(Object.fromEntries(Object.entries(APP_TOP).filter(([, use]) => reads(use))))).toEqual([]);
  });
});

// ---- the list and the changelog ------------------------------------------------------------------------------

const STATUS = ['gleich', 'teils', 'fehlt', 'nur Web', 'nur App'] as const;

/** Table rows of docs/GLEICHSTAND.md: `| Funktion | Status | Unterschied und Grund | Fork | Verglichen |`. */
const rows = readFileSync(join(root, 'docs/GLEICHSTAND.md'), 'utf8')
  .split('\n')
  .filter((l) => l.startsWith('| ') && !l.startsWith('| Funktion |'))
  .map((l) => l.split('|').slice(1, -1).map((c) => c.trim()))
  .map(([name = '', status = '', why = '', fork = '', compared = ''], i) => ({ i, name, status, why, forks: [...fork.matchAll(/F(\d+)/g)].map((m) => Number(m[1])), compared }));

describe('docs/GLEICHSTAND.md', () => {
  it('every row has a function, a known status and what it was compared against; open rows say what is missing', () => {
    expect(rows.length).toBeGreaterThan(20);
    for (const r of rows) {
      expect(r.name, `row ${r.i}`).not.toBe('');
      expect(STATUS, r.name).toContain(r.status);
      expect(r.compared, r.name).toMatch(/^(F\d+|–)$/);
      if (r.status !== 'gleich') expect(r.why, r.name).not.toMatch(/^–?$/);
    }
    expect(new Set(rows.map((r) => r.name)).size).toBe(rows.length);
  });

  it(`every fork release since F${FORK_APP_SINCE} says what it means for the app, and the list agrees`, () => {
    const wanted = { same: ['gleich'], later: ['teils', 'fehlt'], web: ['nur Web'] };
    for (const r of FORK_RELEASES.filter((x) => x.version >= FORK_APP_SINCE)) {
      expect(r.app, `F${r.version} has no \`app\` (same | later | web)`).toBeDefined();
      const listed = rows.filter((row) => row.forks.includes(r.version)).map((row) => row.status);
      expect(listed.length, `F${r.version} is in no row of docs/GLEICHSTAND.md`).toBeGreaterThan(0);
      expect(listed.some((s) => wanted[r.app!].includes(s)), `F${r.version} is '${r.app}', its rows: ${listed.join(', ')}`).toBe(true);
      // nothing of a release may still be open while the release claims to be done
      if (r.app !== 'later') expect(listed.filter((s) => wanted.later.includes(s)), `F${r.version}`).toEqual([]);
    }
  });
});
