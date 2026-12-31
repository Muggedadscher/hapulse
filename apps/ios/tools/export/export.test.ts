/**
 * [fork] iOS app generator. Writes everything the Swift code takes over from the web code, so texts, colours, icons and
 * rules are not maintained twice by hand:
 *
 *   Packages/HAPulseKit/Sources/HAPulseKit/Data/locales/*.json   texts (copy of packages/core/locales)
 *   Packages/HAPulseKit/Sources/HAPulseKit/Data/locales/case/*.json
 *   Packages/HAPulseKit/Sources/HAPulseKit/Data/demo.json        demo home at a fixed clock
 *   Packages/HAPulseKit/Sources/HAPulseKit/Generated/GlasColors.swift  colour table of the style Glas
 *   Packages/HAPulseKit/Sources/HAPulseKit/Data/icons.json       Lucide/MDI icons listed in apps/ios/icons.json
 *   Packages/HAPulseKit/Tests/HAPulseKitTests/Fixtures/*.json         golden cases computed by the TypeScript code
 *
 * Every output is deterministic (sorted keys, fixed clock), so `git diff` after a run shows real changes only.
 * Run: npx vitest run --config apps/ios/tools/export/vitest.config.mts (from the repo root). See apps/ios/README.md.
 */
import { afterAll, beforeAll, describe, expect, it, vi } from 'vitest';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const ROOT = fileURLToPath(new URL('../../../..', import.meta.url));
const IOS = join(ROOT, 'apps/ios');
const KIT = join(IOS, 'Packages/HAPulseKit');
const RES = join(KIT, 'Sources/HAPulseKit/Data');
const GEN = join(KIT, 'Sources/HAPulseKit/Generated');
const FIX = join(KIT, 'Tests/HAPulseKitTests/Fixtures');
const CORE = join(ROOT, 'packages/core');

/** The demo home and every golden case are computed at this instant (Berlin: Monday 15 June 2026, 11:41). */
export const FIXED_NOW = '2026-06-15T09:41:00.000Z';

// ---------------------------------------------------------------------------------------------------------------
// Deterministic JSON
// ---------------------------------------------------------------------------------------------------------------

function sortKeys(v: unknown): unknown {
  if (Array.isArray(v)) return v.map(sortKeys);
  if (v && typeof v === 'object') {
    const out: Record<string, unknown> = {};
    for (const k of Object.keys(v as Record<string, unknown>).sort()) out[k] = sortKeys((v as Record<string, unknown>)[k]);
    return out;
  }
  return v;
}

function writeJson(path: string, value: unknown, sort = true): void {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, JSON.stringify(sort ? sortKeys(value) : value, null, 2) + '\n');
}

function writeText(path: string, text: string): void {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, text);
}

/** Removes the files of a generated folder that this run did not write again (a dropped locale, icon list …). */
function resetDir(path: string): void {
  rmSync(path, { recursive: true, force: true });
  mkdirSync(path, { recursive: true });
}

/**
 * The TypeScript modules of the installed `@sentinel-nvr/web`, unpacked from its source maps into a temporary folder:
 * `await lib('ui/clip-logic')`. `ui/format-text` is `ui/format.tsx` as a plain module (it has no markup).
 */
async function sentinelSources(): Promise<<T = Record<string, any>>(module: string) => Promise<T>> {
  const dist = join(dirname(createRequire(join(ROOT, 'apps/dashboard/package.json')).resolve('@sentinel-nvr/web/ui/ui.css')), '..');
  const out = mkdtempSync(join(tmpdir(), 'hapulse-sentinel-'));
  process.on('exit', () => rmSync(out, { recursive: true, force: true }));
  for (const map of readdirSync(dist, { recursive: true, encoding: 'utf8' }).filter((f) => f.endsWith('.js.map'))) {
    const m = JSON.parse(readFileSync(join(dist, map), 'utf8')) as { sources: string[]; sourcesContent?: string[] };
    m.sources.forEach((src, i) => {
      const path = relative(join(dist, '../src'), join(dist, dirname(map), src));
      if (/^(api|player)\/|^ui\/[^/]+$/.test(path)) writeText(join(out, path.replace('ui/format.tsx', 'ui/format-text.ts')), m.sourcesContent![i]!);
    });
  }
  writeText(join(out, 'api/index.ts'), ['model', 'client', 'format'].map((f) => `export * from './${f}';\n`).join(''));
  return (module) => import(/* @vite-ignore */ join(out, `${module}.ts`));
}

// ---------------------------------------------------------------------------------------------------------------

type Core = typeof import('../../../../packages/core/src/index');
let core: Core;

beforeAll(async () => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(new Date(FIXED_NOW));
  // imported after the clock is fixed: demo.ts stamps its entities at module load
  core = await import('../../../../packages/core/src/index');
});

afterAll(() => {
  vi.useRealTimers();
});

describe('iOS export', () => {
  it('texts', () => {
    const out = join(RES, 'locales');
    resetDir(out);
    const src = join(CORE, 'locales');
    for (const f of readdirSync(src).filter((n) => n.endsWith('.json'))) {
      writeJson(join(out, f), JSON.parse(readFileSync(join(src, f), 'utf8')));
    }
    for (const f of readdirSync(join(src, 'case')).filter((n) => n.endsWith('.json'))) {
      writeJson(join(out, 'case', f), JSON.parse(readFileSync(join(src, 'case', f), 'utf8')));
    }
    // the names of the demo home per language (the app only; the web's demo is English)
    for (const loc of core.LOCALES) {
      writeJson(join(out, 'demo', `${loc}.json`), JSON.parse(readFileSync(join(src, 'demo', `${loc}.json`), 'utf8')));
    }
    expect(readdirSync(out).length).toBeGreaterThan(core.LOCALES.length);
  });

  it('demo home', () => {
    writeJson(join(RES, 'demo.json'), {
      now: FIXED_NOW,
      registries: core.DEMO_REGISTRIES,
      entities: core.DEMO_ENTITIES,
      notifications: core.DEMO_NOTIFICATIONS,
      energyPrefs: core.DEMO_ENERGY_PREFS,
      music: core.DEMO_MA_LIBRARY,
    });
  });

  it('glas colours', () => {
    const modes = ['light', 'dark'] as const;
    const keys = Object.keys(core.GLAS_COLORS.light).sort();
    const skipped: string[] = [];
    const rows: string[] = [];
    const table: Record<string, Record<string, [number, number, number, number]>> = { light: {}, dark: {} };
    for (const key of keys) {
      const vals = modes.map((m) => {
        const raw = core.GLAS_COLORS[m][key as keyof typeof core.GLAS_COLORS.light];
        const plain = raw.startsWith('color-mix(') ? core.resolveMix(raw) : raw;
        return core.parseColor(plain);
      });
      if (vals.some((v) => v === null)) { skipped.push(key); continue; }
      modes.forEach((m, i) => {
        const c = vals[i]!;
        table[m]![key] = [c.r, c.g, c.b, c.a];
      });
      rows.push(key);
    }
    const num = (n: number) => (Number.isInteger(n) ? `${n}` : `${n}`);
    const lit = (c: [number, number, number, number]) => `RGBA(${num(c[0])}, ${num(c[1])}, ${num(c[2])}, ${num(c[3])})`;
    const swift = [
      '// Generated by apps/ios/tools/export (glasTokens.ts → GLAS_COLORS). Do not edit.',
      '// Values that are not plain colours (shadows) are left out: ' + (skipped.join(', ') || 'none') + '.',
      '',
      '/// The colour names of the style Glas, as in `packages/core/src/glasTokens.ts`.',
      'public enum GlasColor: String, CaseIterable, Sendable {',
      ...rows.map((k) => `    case ${k}`),
      '}',
      '',
      'extension GlasColor {',
      '    /// Light and dark value, 0…255 per channel, alpha 0…1.',
      '    public var values: (light: RGBA, dark: RGBA) {',
      '        switch self {',
      ...rows.map((k) => `        case .${k}: return (${lit(table.light![k]!)}, ${lit(table.dark![k]!)})`),
      '        }',
      '    }',
      '}',
      '',
    ].join('\n');
    writeText(join(GEN, 'GlasColors.swift'), swift);
    expect(rows.length).toBeGreaterThan(80);
  });

  it('icons', async () => {
    const list = JSON.parse(readFileSync(join(IOS, 'icons.json'), 'utf8')) as { lucide: string[]; mdi: string[] };
    const require = createRequire(join(ROOT, 'apps/dashboard/package.json'));
    const lucideDir = join(dirname(require.resolve('lucide-react/package.json')), 'dist/esm/icons');
    const mdi = (await import(join(dirname(require.resolve('@mdi/js/package.json')), 'mdi.js'))) as Record<string, string>;
    const icons: Record<string, { kind: 'stroke' | 'fill'; paths: string[] }> = {};
    for (const name of [...new Set(list.lucide)].sort()) {
      // some names are aliases (`waves` → `waves-horizontal`): their module only re-exports the icon
      const file = join(lucideDir, `${name}.mjs`);
      const alias = /export \{ default \} from '\.\/([^']+)'/.exec(readFileSync(file, 'utf8'))?.[1];
      const mod = (await import(alias ? join(lucideDir, alias) : file)) as { __iconData: { node: [string, Record<string, string>][] } };
      icons[`lucide.${name}`] = { kind: 'stroke', paths: mod.__iconData.node.map(([tag, a]) => toPath(tag, a)) };
    }
    for (const name of [...new Set(list.mdi)].sort()) {
      const d = mdi[name];
      if (typeof d !== 'string') throw new Error(`unknown MDI icon ${name}`);
      icons[`mdi.${name}`] = { kind: 'fill', paths: [d] };
    }
    writeJson(join(RES, 'icons.json'), icons);
    expect(Object.keys(icons).length).toBe(new Set(list.lucide).size + new Set(list.mdi).size);
  });

  it('golden: number format', () => {
    const values = [0, 1, -1, 0.5, 1.5, -0.04, -0.05, 2.25, 2.35, 1.005, 12.345, 999.95, 1000, 1250, 1250.5, 9999, 10000,
      12345.678, 1234567.891, -1234.5, 0.125, 21, 21.04, 1e9];
    const opts = [{}, { maxDecimals: 0 }, { maxDecimals: 2 }, { minDecimals: 1 }, { minDecimals: 1, maxDecimals: 1 },
      { maxDecimals: 3 }, { minDecimals: 2, maxDecimals: 2 }];
    const cases = [];
    for (const locale of core.LOCALES) for (const value of values) for (const o of opts) {
      cases.push({ locale, value, opts: o, out: core.formatNumber(value, locale, o) });
    }
    writeJson(join(FIX, 'numberFormat.json'), cases, false);
  });

  it('golden: plural categories', () => {
    const values = [0, 1, 2, 3, 5, 11, 21, 100, 101, 1000, 1000000, 2000000, 1000001, 0.5, 1.5, 2.5];
    const cases = [];
    for (const locale of core.LOCALES) for (const value of values) {
      cases.push({ locale, value, category: new Intl.PluralRules(locale).select(value) });
    }
    writeJson(join(FIX, 'plural.json'), cases, false);
  });

  it('golden: translate', () => {
    const dicts: Record<string, Record<string, string>> = {};
    for (const l of core.LOCALES) {
      const base = JSON.parse(readFileSync(join(CORE, 'locales', `${l}.json`), 'utf8')) as Record<string, string>;
      const fix = JSON.parse(readFileSync(join(CORE, 'locales/case', `${l}.json`), 'utf8')) as Record<string, string>;
      dicts[l] = core.withCase(base, fix);
    }
    const en = dicts.en!;
    // keys with variables and plural forms, picked by shape so the list follows the locale files
    const all = Object.keys(en).sort();
    const pluralKeys = [...new Set(all.filter((k) => /\.(one|other)$/.test(k)).map((k) => k.replace(/\.(one|other)$/, '')))].slice(0, 25);
    const varKeys = all.filter((k) => /\{\w+\}/.test(en[k]!) && !/\.(one|other|few|many|zero|two)$/.test(k)).slice(0, 25);
    const plainKeys = all.filter((k) => !/\{\w+\}/.test(en[k]!)).filter((_, i) => i % 97 === 0);
    const varsOf = (k: string): Record<string, string | number> => {
      const out: Record<string, string | number> = {};
      for (const m of (en[k] ?? '').matchAll(/\{(\w+)\}/g)) out[m[1]!] = m[1] === 'count' ? 3 : 2.5;
      return out;
    };
    const cases = [];
    for (const l of core.LOCALES) {
      const dict = dicts[l]!;
      for (const key of plainKeys) cases.push({ locale: l, key, out: core.translate(dict, en, l, key) });
      for (const key of varKeys) cases.push({ locale: l, key, vars: varsOf(key), out: core.translate(dict, en, l, key, varsOf(key)) });
      for (const key of pluralKeys) for (const count of [0, 1, 2, 5, 1000000]) {
        cases.push({ locale: l, key, vars: { count }, out: core.translate(dict, en, l, key, { count }) });
      }
      cases.push({ locale: l, key: 'ios.does.not.exist', out: core.translate(dict, en, l, 'ios.does.not.exist') });
      cases.push({ locale: l, key: varKeys[0]!, vars: {}, out: core.translate(dict, en, l, varKeys[0]!, {}) });
    }
    writeJson(join(FIX, 'translate.json'), cases, false);
  });

  it('golden: language choice', () => {
    const prefs = ['auto', 'de', 'fr', 'en'] as const;
    const has = [null, 'de', 'de-AT', 'nl', 'fr-CA', ''];
    const navs = [[], ['de-DE'], ['nl-NL', 'sv-SE'], ['pt-BR', 'en']];
    const cases = [];
    for (const pref of prefs) for (const ha of has) for (const nav of navs) {
      cases.push({ pref, ha, nav, out: core.resolveLanguage(pref, ha, nav) });
    }
    writeJson(join(FIX, 'resolveLanguage.json'), cases, false);
  });

  it('golden: accent', () => {
    const hues: (number | null)[] = [null];
    for (let h = 0; h < 360; h += 1) hues.push(h);
    hues.push(-30, 400, 12.5, 359.6);
    const cases = [];
    for (const mode of ['light', 'dark'] as const) for (const hue of hues) {
      cases.push({ mode, hue, out: core.glasAccent(hue ?? undefined, mode) });
    }
    writeJson(join(FIX, 'glasAccent.json'), cases, false);
  });

  it('golden: rooms', () => {
    // the demo home, plus a small registry with every rule of buildRooms in it
    const demo = core.buildRooms(core.DEMO_REGISTRIES, core.DEMO_ENTITIES);
    const ent = (entity_id: string, extra: Record<string, unknown> = {}) => ({
      entity_id, area_id: null, device_id: null, entity_category: null, hidden_by: null, disabled_by: null,
      original_name: null, icon: null, ...extra,
    });
    const registries = {
      areas: [
        { area_id: 'kueche', name: 'Küche', icon: 'mdi:stove' },
        { area_id: 'bad', name: 'bad', picture: '/api/image/bad.png' },
        { area_id: 'arbeit', name: 'Arbeitszimmer' },
        { area_id: 'zebra', name: 'Zimmer 10' },
        { area_id: 'zebra2', name: 'Zimmer 9' },
        { area_id: 'leer', name: 'Ärger' },
        // same name twice: the sort is stable, registry order decides
        { area_id: 'dup2', name: 'Flur' },
        { area_id: 'dup1', name: 'Flur' },
      ],
      devices: [
        { id: 'd1', area_id: 'kueche', name: 'Hue' },
        { id: 'd2', area_id: null, name: 'Zone' },
      ],
      entities: [
        ent('light.a', { area_id: 'kueche' }),
        ent('light.b', { device_id: 'd1' }),
        ent('light.c', { device_id: 'd1', area_id: 'bad' }),
        ent('light.d', { device_id: 'd2' }),
        ent('light.hidden', { area_id: 'kueche', hidden_by: 'user' }),
        ent('light.disabled', { area_id: 'kueche', disabled_by: 'integration' }),
        ent('sensor.diag', { area_id: 'kueche', entity_category: 'diagnostic' }),
        ent('sensor.t', { area_id: 'kueche' }),
        ent('sensor.h', { area_id: 'kueche' }),
        ent('climate.k', { area_id: 'kueche' }),
        ent('automation.plan', { area_id: 'kueche', labels: ['heizplan'] }),
        ent('switch.plan', { area_id: 'kueche', labels: ['heizplan'] }),
        ent('media_player.m', { area_id: 'bad' }),
        ent('binary_sensor.motion', { area_id: 'bad' }),
        ent('sensor.nostate', { area_id: 'bad' }),
        ent('light.ghost', { area_id: 'gone' }),
        ent('switch.config', { area_id: 'dup2', entity_category: 'config' }),
        ent('light.lost', { device_id: 'd-missing' }), // its device is not in the registry
        ent('climate.nostate', { area_id: 'dup1' }), // first thermostat without a state: the next one counts
        ent('climate.f', { area_id: 'dup1' }),
        ent('light.f', { area_id: 'dup1' }),
      ],
    };
    const st = (state: string, attributes: Record<string, unknown> = {}) => ({ state, attributes });
    const states: Record<string, unknown> = {
      'light.a': st('on'), 'light.b': st('off'), 'light.c': st('on'), 'light.d': st('on'),
      'light.hidden': st('on'), 'light.disabled': st('on'), 'sensor.diag': st('1'),
      'sensor.t': st('21.5', { device_class: 'temperature' }), 'sensor.h': st('n/a', { device_class: 'humidity' }),
      'climate.k': st('heat', { current_temperature: 19, hvac_action: 'heating' }),
      'automation.plan': st('on'), 'switch.plan': st('on'),
      'media_player.m': st('playing'), 'binary_sensor.motion': st('on', { device_class: 'motion' }),
      'switch.config': st('on'), 'light.lost': st('on'), 'light.f': st('off'),
      'climate.f': st('off', { current_temperature: 17.5 }),
    };
    const rooms = core.buildRooms(registries, states);
    const summaries = (list: { id: string }[], map: Record<string, unknown>) =>
      Object.fromEntries(list.map((r) => [r.id, core.roomSummary(r, map)]));
    // the fixture's keys get sorted: keep the order the room page iterates the domains in
    const domainOrders = (list: { id: string; domains: Record<string, string[]> }[]) =>
      Object.fromEntries(list.map((r) => [r.id, Object.keys(r.domains)]));
    writeJson(join(FIX, 'rooms.json'), {
      cases: { registries, states, rooms, summaries: summaries(rooms, states), domainOrders: domainOrders(rooms) },
      demo: { rooms: demo, summaries: summaries(demo, core.DEMO_ENTITIES), domainOrders: domainOrders(demo) },
    });
  });

  it('golden: parseFloat', () => {
    const inputs = [
      '21.5', '  -3e2x', '.5', '5.', '1e', '1e+', '1e-2', '-.5', '+7', '--1', '.', '-', '', 'n/a', 'unavailable',
      'Infinity', '-Infinity', '+Infinity', 'Infinityx', 'infinity', '0x1A', '1,5', '12abc', '\u00a0 42', '\u3000 8',
      '\ufeff3', '\u200b5', '\n\t9.25', '1.2.3', '00012', '1e400', '-0', '5e-400', '٣', '１２', '3.14159265358979323846',
      '.e1', '1.e2', '1_000', '5\u0301', '5\u200d', '1.5\ufe0f', '\u20282',
    ];
    writeJson(join(FIX, 'parseFloat.json'), inputs.map((s) => {
      const v = parseFloat(s);
      return [s, Number.isNaN(v) ? null : Number.isFinite(v) ? v : v > 0 ? 'Infinity' : '-Infinity', Object.is(v, -0)];
    }));
  });

  it('golden: room sections', () => {
    // random rooms with every domain the page groups, hidden/stored/edit variants, garage covers
    let seed = 7;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return seed % n;
    };
    const DOM = ['scene', 'light', 'climate', 'humidifier', 'media_player', 'cover', 'switch', 'fan', 'input_boolean',
      'button', 'vacuum', 'sensor', 'binary_sensor', 'camera', 'lock', 'weather', 'number'];
    const KEYS = [...core.ROOM_SECTION_ORDER, 'bogus'];
    const sections = [];
    for (let t = 0; t < 300; t++) {
      const domains: Record<string, string[]> = {};
      const entities: Record<string, unknown> = {};
      const all: string[] = [];
      const nd = r(8);
      for (let d = 0; d < nd; d++) {
        const dom = DOM[r(DOM.length)]!;
        const ids: string[] = [];
        for (let k = 0; k < 1 + r(4); k++) {
          const id = `${dom}.e${r(6)}`;
          if (ids.includes(id)) continue;
          ids.push(id);
          all.push(id);
          const attributes = dom === 'cover' && r(2) ? { device_class: ['garage', 'gate', 'blind'][r(3)] } : {};
          if (r(5)) entities[id] = { entity_id: id, state: 'on', attributes };
        }
        domains[dom] = ids;
      }
      const pick = () => all.filter(() => r(3) === 0).sort(() => r(3) - 1);
      const input = {
        domains, entities, hiddenEntities: pick(), editMode: !!r(2), sentinel: !!r(2),
        cameraIds: r(2) ? ['cam1', 'cam2'].slice(0, r(3)) : [],
        storedEntityOrder: r(3) ? pick() : undefined,
        storedSectionOrder: r(3) ? KEYS.filter(() => r(2)).sort(() => r(3) - 1) : undefined,
        heatingPlan: !!r(2),
      };
      const out = core.roomSections(input as Parameters<typeof core.roomSections>[0]);
      // the fixture's keys get sorted: keep the order the page iterates the domains in
      Object.assign(input, { domainOrder: Object.keys(domains) });
      const key = KEYS[r(KEYS.length)]!;
      const moved = pick();
      sections.push({ input, out, combined: { key, ids: moved, result: core.combinedEntityOrder(key, moved, out.snapshot) } });
    }
    const names: [string, string][] = [
      ['Küche Decke', 'Küche'], ['Küche', 'Küche'], ['Deckenlicht Küche links', 'küche'], ['Bad Spiegel (bad)', 'bad'],
      ['Ärger Lampe', 'Ärger'], ['Lampe Ärger', 'Ärger'], ['Badezimmer Licht', 'Bad'], ['Licht', ''],
      ['Zimmer 9 Licht', 'Zimmer 9'], ['A.B Licht', 'A.B'], ['AxB Licht', 'A.B'], ['Wohnzimmer  Stehlampe  Wohnzimmer', 'Wohnzimmer'],
      ['Tür (Flur)', 'Flur'], ['Flur-Licht', 'Flur'], ['Flur_Licht', 'Flur'], ['Café Licht', 'Café'], ['Licht Café', 'Café'],
      ['STUDIO lamp', 'studio'], ['Kinderzimmer Nachtlicht', 'Kinder'], ['Licht (x)', '(x)'], ['Licht x)', 'x)'],
    ];
    const strip = names.map(([name, room]) => ({ name, room, result: core.stripRoomName(name, room) }));
    writeJson(join(FIX, 'roomSections.json'), { sections, strip });
  });

  it('room look: tables and golden cases', () => {
    // the tables the app reads (keyword order matters: first match wins)
    writeJson(join(RES, 'roomIcons.json'), {
      keywords: core.ROOM_KEYWORDS, mdi: core.MDI_TO_LUCIDE, iconByKind: core.ICON_BY_KIND,
      canonical: core.CANONICAL_ROOM_ICONS,
    });
    const variants = (k: string) => [k, k.toUpperCase(), `Mein ${k}-Raum`, k.replace(/ /g, '-'), k.replace(/ /g, '’')];
    const names = [
      ...core.ROOM_KEYWORDS.flatMap((k) => variants(k.keyword)),
      'Küche', 'Wohnzimmer', 'Schlafzimmer', 'Bad', 'Gäste-WC', 'Salle d’Eau', 'Séjour', 'Entrée', 'Chambre d’enfant',
      'Sous-sol', 'Garde-manger', 'Dépendance', 'Living Room', 'STUDY', 'Kid’s room', 'Hallway 2', 'Büro', '', '   ',
      'Ærøskøbing', 'ﬁtness', 'İstanbul', 'Straße', 'cafe\u0301', 'Wcfoo', 'Ötztal',
    ];
    const icons = [
      undefined, null, '', ...Object.keys(core.MDI_TO_LUCIDE).flatMap((k) => [k, `mdi:${k}`]),
      ...core.CANONICAL_ROOM_ICONS.flatMap((k) => [k, `mdi:${k}`]), 'mdi:unknown-thing', 'hass:sofa', 'MDI:sofa',
    ];
    const kinds = names.map((name) => ({ name, kind: core.roomKind(name) }));
    const iconCases = [
      ...icons.map((icon) => ({ name: 'Küche', icon, result: core.roomIconName({ name: 'Küche', icon }) })),
      ...icons.slice(0, 8).map((icon) => ({ name: 'Kitchen', icon, result: core.roomIconName({ name: 'Kitchen', icon }) })),
      ...names.map((name) => ({ name, icon: null, result: core.roomIconName({ name, icon: null }) })),
    ];

    // rooms with temperature/humidity sensors, thermostats, openings and garage doors
    const st = (state: string, attributes: Record<string, unknown> = {}) => ({ state, attributes });
    const entities: Record<string, unknown> = {
      'sensor.oven': st('180', { device_class: 'temperature', unit_of_measurement: '°C' }),
      'sensor.t': st('21.5', { device_class: 'temperature', unit_of_measurement: '°C' }),
      'sensor.t_bad': st('unavailable', { device_class: 'temperature', unit_of_measurement: '°C' }),
      'sensor.t_nounit': st('19.25abc', { device_class: 'temperature', unit_of_measurement: '' }),
      'sensor.h': st('48', { device_class: 'humidity', unit_of_measurement: '%' }),
      'sensor.h2': st('n/a', { device_class: 'humidity' }),
      'sensor.h3': st('55.5', { device_class: 'humidity', unit_of_measurement: '%' }),
      'sensor.power': st('12', { device_class: 'power' }),
      'climate.a': st('heat', { current_temperature: 20.5, hvac_action: 'heating' }),
      'climate.b': st('off', { current_temperature: null }),
      'climate.c': st('auto', {}),
      'climate.d': st('heat_cool', { hvac_action: 'cooling', current_temperature: 23 }),
      'climate.e': st('unavailable', { hvac_action: 'idle' }),
      'binary_sensor.door': st('on', { device_class: 'door' }),
      'binary_sensor.door_off': st('off', { device_class: 'door' }),
      'binary_sensor.gd': st('on', { device_class: 'garage_door' }),
      'binary_sensor.win': st('on', { device_class: 'window' }),
      'binary_sensor.opening': st('on', { device_class: 'opening' }),
      'binary_sensor.wet': st('on', { device_class: 'moisture' }),
      'binary_sensor.smoke': st('on', { device_class: 'smoke' }),
      'cover.garage': st('opening', { device_class: 'garage' }),
      'cover.gate': st('closed', { device_class: 'gate' }),
      'cover.gate_unknown': st('unknown', { device_class: 'gate' }),
      'cover.blind': st('open', { device_class: 'blind' }),
      'light.dim': st('on', { brightness: 128 }),
      'light.min': st('on', { brightness: 1 }),
      'light.max': st('on', { brightness: 255 }),
      'light.over': st('on', { brightness: 300 }),
      'light.nob': st('on', {}),
      'light.off': st('off', { brightness: 200 }),
      'light.str': st('on', { brightness: '128' }),
      'light.half': st('on', { brightness: 1.275 }),
    };
    for (const [id, e] of Object.entries(entities)) Object.assign(e as object, { entity_id: id });
    const room = (id: string, domains: Record<string, string[]>, extra: string[] = []) => ({
      id, name: id, icon: null, picture: null, entityIds: [...Object.values(domains).flat(), ...extra], domains,
    });
    const rooms = [
      room('kitchen', { sensor: ['sensor.oven', 'sensor.t', 'sensor.h'], climate: ['climate.a'] }),
      room('bad', { sensor: ['sensor.t_bad', 'sensor.h2', 'sensor.h3'], climate: ['climate.b', 'climate.a'] }),
      room('nounit', { sensor: ['sensor.t_nounit', 'sensor.power'] }),
      room('missing', { sensor: ['sensor.gone', 'sensor.t'], climate: ['climate.gone', 'climate.d'] }),
      room('empty', {}),
      room('open', { binary_sensor: ['binary_sensor.win', 'binary_sensor.wet', 'binary_sensor.door'] }),
      room('garage', { binary_sensor: ['binary_sensor.smoke'], cover: ['cover.gate', 'cover.garage'] }),
      room('quiet', { binary_sensor: ['binary_sensor.door_off', 'binary_sensor.opening', 'binary_sensor.smoke'],
        cover: ['cover.blind', 'cover.gate_unknown'] }),
      room('gd', { binary_sensor: ['binary_sensor.wet', 'binary_sensor.gd'] }),
      room('diag', {}, ['binary_sensor.door', 'sensor.t']),
    ];
    const sources: unknown[] = [undefined, null, 42, 'sensor.oven', 'sensor.t', 'sensor.t_bad', 'sensor.h', 'sensor.power',
      'climate.a', 'climate.b', 'climate.d', 'sensor.gone', 'climate.gone', 'sensor.elsewhere'];
    const temps = rooms.map((r) => {
      const summary = core.roomSummary(r, entities as never);
      return {
        room: r,
        sources: core.roomTemperatureSources(r, entities as never),
        status: core.roomStatusIconName(r, entities as never),
        bySource: sources.map((source) => ({
          source: source === undefined ? '__undefined__' : source,
          temperature: core.roomTemperature(r, entities as never, source),
          glances: core.roomGlances(r, entities as never, source),
          summary: core.withRoomTemperature(summary, r, entities as never, source),
        })),
      };
    });
    const ids = Object.keys(entities);
    const lights = ids.filter((id) => id.startsWith('light.')).map((id) => ({ id, percent: core.lightPercent(entities[id] as never) }));
    const tones = ids.filter((id) => id.startsWith('climate.')).map((id) => ({ id, tone: core.climateTone(entities[id] as never) }));
    writeJson(join(FIX, 'roomLook.json'), { kinds, icons: iconCases, entities, temps, lights, tones });
  });

  it('golden: weather forecast', () => {
    // what a weather entity offers, and lists as `weather/subscribe_forecast` sends them (decimals, gaps, nonsense)
    const features = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, '3', null, undefined, 1.5].map((f) => {
      const attributes = f === undefined ? {} : { supported_features: f };
      const e = { entity_id: 'weather.x', state: 'sunny', attributes } as never;
      const types = ['daily', 'hourly', 'twice_daily'] as const;
      return { attributes, offers: types.filter((t) => core.supportsForecast(e, t)).sort(), preferred: core.preferredForecastType(e) };
    }).filter((c) => c.attributes.supported_features !== 1.5); // JavaScript cuts it to 1; Home Assistant sends integers
    let seed = 5;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n;
    };
    const pick = <T,>(list: readonly T[]): T => list[r(list.length)]!;
    const now = new Date(FIXED_NOW);
    const lists = Array.from({ length: 150 }, (_, i) => {
      const type = (['daily', 'hourly', 'twice_daily'] as const)[i % 3]!;
      const step = type === 'hourly' ? 1 : type === 'daily' ? 24 : 12;
      const start = Math.floor(now.getTime() / 3_600_000) * 3_600_000 - r(3) * step * 3_600_000 - (type === 'hourly' ? 0 : 9 * 3_600_000);
      const raw = i < 3 ? pick([null, 'x', {}]) : Array.from({ length: r(8) }, (_, k) => {
        const iso = new Date(start + k * step * 3_600_000).toISOString();
        return r(15) === 0 ? pick([null, 'x', {}]) : {
          datetime: r(12) === 0 ? pick(['', 'kaputt', null]) : pick([iso, iso.replace('.000Z', '+00:00'), iso.replace('.000Z', 'Z')]),
          condition: r(9) === 0 ? null : pick(['sunny', 'rainy', 'cloudy']),
          temperature: r(9) === 0 ? pick([null, '7']) : r(300) / 10 - 5,
          ...(r(3) > 0 ? { templow: pick([null, r(100) / 10 - 5]) } : {}),
          ...(r(3) > 0 ? { precipitation: pick([null, 0, 0.5, 12.3]) } : {}),
          ...(type === 'twice_daily' ? { is_daytime: pick([k % 2 === 0, k % 2 === 0, null]) } : {}),
        };
      });
      const stamped = (list: ReturnType<typeof core.parseForecast>) => list.map((e) => ({ ...e, ms: Date.parse(e.datetime) }));
      const parsed = core.parseForecast(raw, type);
      return { type, raw, parsed: stamped(parsed), upcoming: stamped(core.upcomingForecast(parsed, type === 'hourly', now)) };
    });
    expect(lists.some((l) => l.upcoming.length < l.parsed.length)).toBe(true);
    writeJson(join(FIX, 'weatherForecast.json'), { now: FIXED_NOW, features, lists });
  });

  it('golden: entity display', () => {
    const st = (entity_id: string, state: string, attributes: Record<string, unknown> = {}) =>
      ({ entity_id, state, attributes, last_changed: FIXED_NOW, last_updated: FIXED_NOW, context: { id: 'x', parent_id: null, user_id: null } });
    const classes: Record<string, (string | undefined)[]> = {
      binary_sensor: [undefined, 'door', 'window', 'motion', 'smoke', 'moisture', 'lock', 'presence', 'opening', 'garage_door', 'foo'],
      sensor: [undefined, 'temperature', 'humidity', 'power', 'energy', 'illuminance', 'battery', 'pressure', 'timestamp',
        'voltage', 'current', 'co2', 'carbon_dioxide', 'gas', 'foo'],
      cover: [undefined, 'blind', 'curtain', 'garage', 'gate', 'shutter'],
    };
    const domains = ['light', 'switch', 'fan', 'climate', 'humidifier', 'cover', 'media_player', 'camera', 'lock',
      'alarm_control_panel', 'weather', 'person', 'sun', 'input_boolean', 'script', 'automation', 'scene', 'binary_sensor',
      'sensor', 'number', 'input_number', 'counter', 'siren', 'vacuum', 'select', 'update', 'xyz'];
    const states = ['on', 'off', 'unavailable', 'unknown', 'open', 'closed', 'unlocked', 'locked', 'playing', 'paused',
      'idle', 'standby', 'disarmed', 'armed_home', 'cleaning', 'returning', 'heat', 'fan_only', 'clear-night', '',
      '21.5', '-3.5', ' 7 ', '1e3', '12abc', '-0.004', '1234567.891', '.5', '5.', '__x__', 'élan', 'ßtraße', '😀 smile',
      '2026-06-15T09:41:00+00:00', '2026-06-15', 'not a date'];
    const units: unknown[] = [undefined, null, '°C', '', 0, 'kWh'];
    const entities = [];
    let n = 0;
    for (const d of domains) for (const dc of classes[d] ?? [undefined]) for (const s of states) {
      const unit = units[n++ % units.length];
      const attributes: Record<string, unknown> = {};
      if (dc !== undefined) attributes['device_class'] = dc;
      if (unit !== undefined) attributes['unit_of_measurement'] = unit;
      entities.push(st(`${d}.e${n}`, s, attributes));
    }
    // a few of Home Assistant's own state words, and the web's fallback chain (`useStateLabel`)
    const res: Record<string, string> = {
      'component.light.entity_component._.state.on': 'An',
      'component.binary_sensor.entity_component._.state.on': 'Ein',
      'component.binary_sensor.entity_component.door.state.on': 'Offen',
      'component.climate.entity_component._.state.fan_only': 'Nur Lüfter',
      'component.climate.entity_component._.state_attributes.hvac_action.state.heating': 'Heizt',
      'component.weather.entity_component._.state.clear-night': 'Klare Nacht',
    };
    const out: Record<string, unknown> = {};
    for (const locale of core.LOCALES) {
      const dict = JSON.parse(readFileSync(join(ROOT, 'packages/core/locales', `${locale}.json`), 'utf8')) as Record<string, string>;
      const fallback = JSON.parse(readFileSync(join(ROOT, 'packages/core/locales', 'en.json'), 'utf8')) as Record<string, string>;
      const label = (domain: string, state: string, opts?: { deviceClass?: string | undefined; attribute?: string | undefined }) => {
        if (!state) return '';
        const ha = core.lookupEntityState(res, domain, state, opts);
        if (ha !== undefined) return ha;
        return dict[`entityState.${state}`] ?? fallback[`entityState.${state}`] ?? core.humanizeState(state);
      };
      out[locale] = entities.map((e) => [core.formatEntityState(e as never, locale, label), core.formatEntityState(e as never, locale)]);
    }
    const meta = entities.map((e) => ({ icon: core.domainIcon(e as never), favorite: core.isFavoriteRelevant(e as never) }));
    const humanize = states.map((s) => [s, core.humanizeState(s)]);
    const attr = [['climate', 'heating', 'hvac_action'], ['climate', 'cooling', 'hvac_action'], ['light', 'on', undefined]]
      .map(([d, s, a]) => [d, s, a ?? null, core.lookupEntityState(res, d!, s!, { attribute: a })]);
    writeJson(join(FIX, 'entityDisplay.json'), { entities, res, formatted: out, meta, humanize, attr });
  });

  it('golden: localeCompare', () => {
    // String.prototype.localeCompare as the web sorts names and entity ids with it
    let seed = 11;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return seed % n;
    };
    const alphabet = [...' _-,;:!?.\'"()[]{}@*/\\&#%`^+<=>|~$0123456789aAbBzZäÄöÖüÜßéÉèçñŁłØøÆæåÅ🙂🏠', 'ss', 'ae'];
    const word = () => Array.from({ length: 1 + r(6) }, () => alphabet[r(alphabet.length)]).join('');
    // [a, b, sign in the default language (en), sign in Swedish (Ä/Ö/Å after Z)]
    const pairs: [string, string, number, number][] = [];
    const sign = (a: string, b: string) => [Math.sign(a.localeCompare(b, 'en')), Math.sign(a.localeCompare(b, 'sv'))] as const;
    for (let i = 0; i < 3000; i++) {
      const a = word();
      const b = r(4) === 0 ? a.toUpperCase() : r(3) === 0 ? a + word() : word();
      pairs.push([a, b, ...sign(a, b)]);
    }
    for (const [a, b] of [['sensor.temp_1', 'sensor.temp1'], ['Straße', 'Strasse'], ['a', 'A'], ['ä', 'a'], ['', 'a'], ['Zimmer', 'Äpfel'], ['Øl', 'Ol'], ['Łódź', 'Lodz']]) {
      pairs.push([a!, b!, ...sign(a!, b!)]);
    }
    writeJson(join(FIX, 'localeCompare.json'), pairs, false);
  });

  it('golden: security, chips, hints and scenes', () => {
    // garages, locks, alarm panels, the summary chips, the home hints and the "active" scene heuristic
    let seed = 7;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n; // the low bits of this generator repeat quickly
    };
    const pick = <T,>(list: readonly T[]): T => list[r(list.length)]!;
    const now = Date.parse(FIXED_NOW);
    const iso = (ms: number) => new Date(ms).toISOString();
    const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}, changedAgo = 0, updatedAgo = changedAgo) =>
      ({ entity_id, state, attributes, last_changed: iso(now - changedAgo), last_updated: iso(now - updatedAgo), context: { id: 'x', parent_id: null, user_id: null } });

    const coverStates = ['closed', 'open', 'opening', 'closing', 'stopped', 'unavailable', 'unknown', 'xyz'];
    const features = [undefined, 0, 1, 2, 3, 8, 11, 15, '3', -1, 1.9, 2147483649, 4294967297, -9, 1e300, -1e300];
    const garages = [];
    let n = 0;
    for (const dc of ['garage', 'gate', 'blind', undefined]) for (const st of coverStates) for (const f of features) {
      const a: Record<string, unknown> = {};
      if (dc !== undefined) a['device_class'] = dc;
      if (f !== undefined) a['supported_features'] = f;
      const e = ent(`cover.g${n++}`, st, a);
      garages.push({
        entity: e, isGarageDoor: core.isGarageDoor(e), status: core.garageStatus(st), isOpen: core.garageIsOpen(st),
        canOpen: core.garageCanAct(e, 'open'), canClose: core.garageCanAct(e, 'close'), canStop: core.garageCanStop(e),
        icon: core.garageMdiIcon(e),
      });
    }
    const lockStates = ['locked', 'unlocked', 'open', 'opening', 'locking', 'unlocking', 'jammed', 'unavailable', 'unknown'];
    const alarmStates = ['disarmed', 'armed_home', 'armed_away', 'armed_night', 'arming', 'pending', 'triggered', 'unavailable', 'unknown', 'weird'];
    const sets = [];
    for (let i = 0; i < 150; i++) {
      const locks = Array.from({ length: r(5) }, (_, k) => ent(`lock.l${k}`, pick(lockStates)));
      const doors = Array.from({ length: r(4) }, (_, k) => ent(`cover.d${k}`, pick(coverStates), { device_class: pick(['garage', 'gate']) }));
      const alarms = Array.from({ length: r(4) }, (_, k) => ent(`alarm_control_panel.${pick(['a', 'b', 'c', 'master'])}${k}`, pick(alarmStates)));
      const ls = core.lockSummary(locks);
      sets.push({
        locks, lockSummary: ls, lockTone: core.lockTone(ls), doors, garageSummary: core.garageSummary(doors),
        alarms, alarmOrder: core.sortAlarmPanels(alarms).map((e: { entity_id: string }) => e.entity_id),
        openTargets: core.garageTargets(doors, 'open').map((e: { entity_id: string }) => e.entity_id),
        closeTargets: core.garageTargets(doors, 'close').map((e: { entity_id: string }) => e.entity_id),
      });
    }

    // whole homes for the chips and the hints
    const makers: (() => ReturnType<typeof ent>)[] = [
      () => ent(`person.p${r(5)}`, pick(['home', 'not_home', 'work', 'unknown'])),
      () => ent(`light.l${r(9)}`, pick(['on', 'off', 'unavailable'])),
      () => ent(`binary_sensor.o${r(20)}`, pick(['on', 'off', 'unavailable']), { device_class: pick(['door', 'window', 'opening', 'garage_door', 'motion', 'moisture', 'smoke', 'gas', 'carbon_monoxide', 'lock']) }, pick([0, 60_000, 9 * 60_000 + 59_000, 10 * 60_000, 3_600_000])),
      () => ent(`binary_sensor.n${r(5)}`, 'on'),
      () => ent(`media_player.m${r(4)}`, pick(['playing', 'paused', 'idle', 'off'])),
      () => ent(`cover.c${r(6)}`, pick(coverStates), { device_class: pick(['garage', 'gate', 'blind']) }),
      () => ent(`lock.k${r(4)}`, pick(lockStates)),
      () => ent(`alarm_control_panel.a${r(3)}`, pick(alarmStates)),
      () => ent(`switch.pool_pump`, pick(['on', 'off'])),
      () => ent(`sensor.pool_temp`, '24'),
    ];
    const homes = [];
    for (let i = 0; i < 200; i++) {
      const list: ReturnType<typeof ent>[] = [];
      for (let k = r(14); k > 0; k--) {
        const e = pick(makers)();
        if (!list.some((x) => x.entity_id === e.entity_id)) list.push(e);
      }
      const map = Object.fromEntries(list.map((e) => [e.entity_id, e]));
      const hidden = list.filter(() => r(8) === 0).map((e) => e.entity_id);
      const waste = Array.from({ length: r(3) }, (_, k) => ({ entityId: `sensor.waste_${k}`, daysTo: pick([null, -1, 0, 1, 2]) }));
      const heatingMissing = Array.from({ length: r(3) }, (_, k) => ({
        areaId: `area${k}`, name: pick(['Küche', 'bad', 'Arbeitszimmer', 'Zimmer 2']),
        thermostats: [`climate.t${k}`, `climate.u${k}`].filter(() => r(3) > 0),
      }));
      const opts = { now, hidden, doorOpenMinutes: pick([undefined, 0, 5, 10]), waste, camerasNotRecording: pick([0, 0, 1, 3]), heatingMissing };
      // missed doorbell rings without drawing from r, so the other homes stay as they were
      const doorbellMissed = i % 4 === 0 ? { rings: i % 8 === 0 ? [] : [now - 60_000 * i, now - 3_600_000, now - 60_000 * (i + 1)].slice(0, 1 + (i % 3)),
        entityIds: ['event.klingel_b', 'binary_sensor.klingel_a'].slice(0, 1 + (i % 2)) } : undefined;
      if (doorbellMissed) Object.assign(opts, { doorbellMissed });
      // a front-door controller and expired guests, again without drawing from r
      const lock = i % 3 === 0 ? list.find((e) => e.entity_id.startsWith('lock.')) : undefined;
      const doorControllers = lock ? [{ lock: lock.entity_id, lockout: i % 2 ? undefined : `binary_sensor.n${i % 5}` }] : [];
      const doorGuestsExpired = i % 7 === 0 ? ['Handwerker Müller', 'Oma Ruth'].slice(0, 1 + (i % 2)) : [];
      const twoFactorMissing = i % 5 === 0;
      Object.assign(opts, { doorControllers, doorGuestsExpired, twoFactorMissing });
      const chips = core.chipCounts(map, { poolPump: 'switch.pool_pump', poolRequired: ['switch.pool_pump', 'sensor.pool_temp'] });
      const result = core.collectHints(list, opts as never);
      homes.push({
        entities: list, hidden, doorOpenMinutes: opts.doorOpenMinutes ?? null, waste, camerasNotRecording: opts.camerasNotRecording, heatingMissing,
        doorbellMissed: doorbellMissed ?? null, doorControllers, doorGuestsExpired, twoFactorMissing,
        chips: {
          // the app has no insertion order of the entity map: people sorted by entity id
          peopleHome: chips.peopleHome.map((e: { entity_id: string }) => e.entity_id).sort(),
          lightsOn: chips.lightsOn, openDoorWindow: chips.openDoorWindow, unreachableDoorWindow: chips.unreachableDoorWindow, alarm: chips.alarm?.entity_id ?? null,
          mediaPlaying: chips.mediaPlaying, pool: chips.pool, garages: chips.garages, locks: chips.locks,
        },
        hints: result.hints.map((h: { id: string; kind: string; severity: string; count: number; entityIds: string[]; room?: unknown; lastAt?: number; names?: string[] }) =>
          ({ id: h.id, kind: h.kind, severity: h.severity, count: h.count, entityIds: h.entityIds, room: h.room ?? null, lastAt: h.lastAt ?? null, names: h.names ?? null })),
        recheckAt: result.recheckAt === null ? null : iso(result.recheckAt),
      });
    }

    // scenes: activation times, members changed or not, covers, overruled, too old
    const scenesCases = [];
    for (let i = 0; i < 200; i++) {
      const members = ['light.a', 'light.b', 'cover.c', 'switch.d', 'light.gone'];
      const states: Record<string, ReturnType<typeof ent>> = {};
      for (const m of members.slice(0, 4)) {
        states[m] = ent(m, pick(['on', 'off', 'unavailable', 'open']), {}, 0, pick([0, 5_000, 30_000, 100_000, 200_000, 3_600_000, 20 * 3_600_000]));
      }
      const scenes = Array.from({ length: 1 + r(3) }, (_, k) => {
        const at = pick([null, 'garbage', 10_000, 60_000, 150_000, 3_600_000, 13 * 3_600_000]);
        // Home Assistant writes six fraction digits and +00:00; toISOString three and Z
        const state = at === null ? 'unknown' : at === 'garbage' ? 'not a time'
          : r(2) ? iso(now - (at as number)) : iso(now - (at as number)).replace(/\.(\d{3})Z$/, `.$1${pick(['000', '456', '999'])}+00:00`);
        const mem = members.filter(() => r(2) === 0);
        const attrs: Record<string, unknown> = r(6) === 0 ? {} : { entity_id: r(9) === 0 ? [...mem, 5, ''] : mem };
        return ent(`scene.s${k}`, state, attrs);
      });
      scenesCases.push({ scenes, states, active: [...core.activeSceneIds(scenes, states, now)].sort() });
    }
    writeJson(join(FIX, 'security.json'), { now: FIXED_NOW, garages, sets, homes, scenes: scenesCases });
  });

  it('golden: scenes page', () => {
    // the head's numbers, the activity list and the rooms of `pages/Scenes.tsx` (core `scenesPage.ts`)
    let seed = 11;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n;
    };
    const pick = <T,>(list: readonly T[]): T => list[r(list.length)]!;
    const now = Date.parse(FIXED_NOW);
    const midnight = Date.parse(`${FIXED_NOW.slice(0, 10)}T00:00:00Z`);
    const names: Record<string, string> = { k: 'Küche', b: 'bad', a: 'Büro', z: 'Zimmer 2', o: 'Öl', w: 'Wohnzimmer' };
    const cases = Array.from({ length: 150 }, () => {
      const scenes = Array.from({ length: r(14) }, (_, i) => {
        const at = pick([null, 'unavailable', '', now - 10_000, now - 3_600_000, midnight, midnight - 1, now - 26 * 3_600_000, now - 531 * 86_400_000, now + 5_000]);
        const state = at === null ? 'unknown' : typeof at === 'string' ? at
          : r(2) ? new Date(at).toISOString() : new Date(at).toISOString().replace(/\.(\d{3})Z$/, '.$1000+00:00');
        return { entity_id: `scene.s${String(i).padStart(2, '0')}`, state, attributes: {}, last_changed: FIXED_NOW, last_updated: FIXED_NOW, context: { id: 'x', parent_id: null, user_id: null } };
      });
      const areas = scenes.map(() => pick([core.SCENE_GENERAL, 'gone', ...Object.keys(names)]));
      const usage = core.sceneUsage(scenes, now);
      return { scenes, areas, activated: usage.activated.map((e) => e.entity_id), today: usage.today, areaIds: core.sceneAreaIds(areas, (id) => names[id]) };
    });
    writeJson(join(FIX, 'scenesPage.json'), { now: FIXED_NOW, names, activityMax: core.SCENE_ACTIVITY_MAX, cases });
  });

  it('golden: scene look', () => {
    // every keyword alone, inside a word and as its start, then real names in several languages (core `sceneLook.ts`)
    const words = [
      'coffee', 'kaffee', 'breakfast', 'frühstück', 'movie', 'cinema', 'kino', 'film', 'fernseh', 'tv', 'kochen', 'cooking', 'abendessen', 'mittagessen',
      'dinner', 'cook', 'essen', 'abwesend', 'verlassen', 'leaving', 'away', 'leave', 'urlaub', 'vacation', 'homeoffice', 'study', 'focus', 'fokus', 'lesen',
      'konzentr', 'read', 'lern', 'arbeit', 'heimkomm', 'nachhause', 'nach hause', 'welcome', 'willkommen', 'ankommen', 'arriv', 'zuhause', 'home',
      'besprechung', 'meeting', 'konferenz', 'party', 'music', 'musik', 'feier', 'morning', 'sunrise', 'wake', 'aufwachen', 'aufstehen', 'morgen',
      'sonnenaufgang', 'hell', 'bright', 'tag', 'night', 'sleep', 'schlaf', 'nacht', 'bed', 'bett', 'relax', 'chill', 'calm', 'entspann', 'gemütlich',
      'sunset', 'sonnenuntergang', 'abend', 'concert', 'konzert', 'audio', 'sound', 'schlafzimmer', 'bedroom', 'arbeitszimmer', 'weihnacht', 'hello', 'feierabend',
    ];
    const names = [
      ...words, ...words.map((w) => `Mein${w}`), ...words.map((w) => `Küche ${w.toUpperCase()}en`), ...words.map((w) => `Öl-${w}2`),
      '', ' ', '_', 'living_room_movie', 'Schlafen Zimmer Jannick', 'Schlafzimmer hell', 'Schlafzimmer Nacht', 'Guten Morgen', 'Gute Nacht', 'Montag', 'Office focus',
      'Bedroom wake', 'Good Morning', 'Weihnachten', 'Ébène', 'Fête', 'Ужин', '夜', 'Überall hell', 'TV2', 'ATV', 'STRASSE', 'İyi geceler',
    ];
    writeJson(join(FIX, 'sceneLook.json'), names.map((name) => ({ name, icon: core.sceneIconName(name), tones: [0, 1, 2, 3, 4].map((i) => core.sceneTone(name, i)) })));
  });

  it('golden: security and activity card of the overview', async () => {
    // the rules of both cards live in the web's components: rendered in Glas, the rows read back from the HTML
    const en = JSON.parse(readFileSync(join(CORE, 'locales/en.json'), 'utf8')) as Record<string, string>;
    const states = {
      'component.alarm_control_panel.entity_component._.state.armed_away': 'Armed away',
      'component.cover.entity_component.blind.state.open': 'Blind open',
      'component.binary_sensor.entity_component.smoke.state.on': 'Smoke detected',
      'component.climate.entity_component._.state.heat': 'Heat mode',
    };
    vi.doMock('../../../dashboard/src/app/glas/useUiStyle', () => ({ useIsGlas: () => true }));
    vi.doMock('../../../dashboard/src/i18n/useT', () => ({
      useT: () => (key: string, vars?: Record<string, string | number>) => core.translate(en, en, 'en', key, vars),
      useLocale: () => 'en',
      useStateLabel: () => (domain: string, state: string, opts?: never) =>
        !state ? '' : (core.lookupEntityState(states, domain, state, opts) ?? en[`entityState.${state}`] ?? core.humanizeState(state)),
    }));
    const { createElement } = await import('react');
    const { renderToStaticMarkup } = await import('react-dom/server');
    const { MemoryRouter } = await import('react-router');
    const { SecurityCard } = await import('../../../dashboard/src/components/home/SecurityCard');
    const { ActivityCard } = await import('../../../dashboard/src/components/home/ActivityCard');
    const html = (card: unknown, entities: unknown) =>
      renderToStaticMarkup(createElement(MemoryRouter, null, createElement(card as never, { entities } as never)));
    const plain = (x: string) => x.replace(/<[^>]*>/g, '').replace(/&#x27;/g, "'").replace(/&amp;/g, '&');
    const span = (row: string, cls: string) => plain(new RegExp(`class="${cls}[^"]*"[^>]*>([^<]*)<`).exec(row)?.[1] ?? '');
    const icon = (row: string) => /class="lucide lucide-([a-z0-9-]+)/.exec(row)?.[1] ?? null;

    let seed = 23;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n;
    };
    const pick = <T,>(list: readonly T[]): T => list[r(list.length)]!;
    const now = Date.parse(FIXED_NOW);
    let tick = 0;
    const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}) => {
      // every entity changed at another time: the web keeps Home Assistant's order for equal times, the app has none
      const at = new Date(now - ((tick++ * 7919) % 100_003) * 1000).toISOString();
      const name = pick([undefined, 'Front_Door', "Anna's thing", 'Keller']);
      return { entity_id, state, attributes: { ...attributes, ...(name ? { friendly_name: name } : {}) }, last_changed: at, last_updated: at, context: { id: 'x', parent_id: null, user_id: null } };
    };
    const coverStates = ['closed', 'closed', 'open', 'opening', 'unavailable', 'unknown'];
    const onOff = ['on', 'off', 'off', 'off', 'unavailable', 'unknown'];
    const makers = [
      () => ent(`alarm_control_panel.a${r(2)}`, pick(['disarmed', 'armed_home', 'armed_away', 'armed_night', 'arming', 'pending', 'triggered', 'unavailable'])),
      () => ent(`lock.l${r(3)}`, pick(['locked', 'locked', 'unlocked', 'locking', 'jammed', 'unavailable'])),
      () => ent(`cover.g_${r(3)}`, pick(coverStates), { device_class: pick(['garage', 'gate', 'blind', 'blind']) }),
      () => ent(`binary_sensor.x${r(12)}`, pick(onOff), { device_class: pick(['motion', 'window', 'opening', 'door', 'garage_door', 'smoke', 'connectivity']), ...(r(6) === 0 ? { entity_category: 'diagnostic' } : {}) }),
      () => ent(`camera.c${r(3)}`, pick(['idle', 'unavailable'])),
      () => ent(`light.l${r(4)}`, pick(onOff)), () => ent(`switch.s${r(4)}`, pick(onOff)), () => ent(`fan.f${r(2)}`, pick(onOff)),
      () => ent(`media_player.m${r(3)}`, pick(['playing', 'paused', 'idle', 'off'])),
      () => ent(`climate.c${r(2)}`, pick(['heat', 'off', 'auto']), pick([{}, { temperature: 21.5 }, { temperature: 22.4 }, { temperature: null }, { temperature: 19 }])),
      () => ent(`vacuum.v${r(2)}`, pick(['docked', 'cleaning'])), () => ent(`sensor.t${r(3)}`, '21'),
    ];
    const homes = [];
    for (let i = 0; i < 250; i++) {
      const list: ReturnType<typeof ent>[] = [];
      for (let k = r(16); k > 0; k--) {
        const e = pick(makers)();
        if (!list.some((x) => x.entity_id === e.entity_id)) list.push(e);
      }
      const map = Object.fromEntries(list.map((e) => [e.entity_id, e]));
      const security = html(SecurityCard, map);
      const activity = html(ActivityCard, map);
      homes.push({
        entities: list,
        security: security === '' ? null : {
          rows: security.split('<div class="security-row"').slice(1).map((row) => ({
            tone: /^ data-g-tone="([a-z]+)"/.exec(row)?.[1] ?? null, icon: icon(row),
            label: span(row, 'security-row__label'), value: span(row, 'security-row__value'),
          })),
          allNormal: security.includes('security-card__summary"'),
        },
        activity: activity.split('<li class="g-sys-item"').slice(1).map((row) => ({
          symbol: icon(row), name: span(row, 'g-sys-row__name'), text: span(row, 'g-sys-row__sub'), time: span(row, 'g-sys-row__value'),
        })),
      });
    }
    expect(homes.filter((h) => h.security?.allNormal).length).toBeGreaterThan(5);
    writeJson(join(FIX, 'overviewCards.json'), { states, homes });
    vi.doUnmock('../../../dashboard/src/app/glas/useUiStyle');
    vi.doUnmock('../../../dashboard/src/i18n/useT');
    vi.resetModules();
  });

  it('golden: ring of the period editor', async () => {
    const ring = await import('../../../dashboard/src/components/schedule/scheduleRingMath');
    const days = [
      [{ from: '00:00', to: '24:00' }],
      [{ from: '12:00', to: '12:05' }],
      [{ from: '06:00', to: '12:00' }, { from: '12:00', to: '12:05' }, { from: '12:05', to: '18:00' }],
      [{ from: '00:00', to: '00:05' }, { from: '23:55', to: '24:00' }],
      [{ from: '09:30', to: '13:15' }, { from: '16:00', to: '22:00' }],
    ];
    const angles = [0, 1.5, 45, 90, 179.5, 180, 180.5, 270, 359];
    writeJson(join(FIX, 'period-ring.json'), {
      angle: [[0, -1], [1, 0], [0, 1], [-1, 0], [3, -4], [-3, -4], [-5, 2], [0.1, 7]].map(([x, y]) => ({ x: x! + 145, y: y! + 145, angle: ring.ringPointerAngle(x! + 145, y! + 145, 145, 145) })),
      turn: angles.flatMap((from) => angles.map((to) => ({ from, to, turn: ring.ringTurn(from, to) }))),
      overlap: days.flatMap((periods) => periods.flatMap((_, index) => [true, false].map((clockwise) => ({ periods, index, clockwise, edge: ring.ringOverlapEdge(periods, index, clockwise) })))),
    });
  });

  it('golden: security page tafel', async () => {
    // the tafel's rules live in the web's component: rendered in Glas, the head, faces and figures read back from the HTML
    const en = JSON.parse(readFileSync(join(CORE, 'locales/en.json'), 'utf8')) as Record<string, string>;
    const states = { 'component.alarm_control_panel.entity_component._.state.armed_away': 'Armed away' };
    vi.doMock('../../../dashboard/src/app/glas/useUiStyle', () => ({ useIsGlas: () => true }));
    vi.doMock('../../../dashboard/src/i18n/useT', () => ({
      useT: () => (key: string, vars?: Record<string, string | number>) => core.translate(en, en, 'en', key, vars),
      useLocale: () => 'en',
      useStateLabel: () => (domain: string, state: string, opts?: never) =>
        !state ? '' : (core.lookupEntityState(states, domain, state, opts) ?? en[`entityState.${state}`] ?? core.humanizeState(state)),
    }));
    // Sentinel's count is the app's own (DoorbellModel); here Home Assistant's
    vi.doMock('../../../dashboard/src/nvr/cameraSource', () => ({
      useCameraCount: (n: number) => ({ total: n, active: n, source: 'ha' }),
    }));
    const { createElement } = await import('react');
    const { renderToStaticMarkup } = await import('react-dom/server');
    const { SecurityTafel } = await import('../../../dashboard/src/components/glas/tafel/SecurityTafel');
    const plain = (x: string) => x.replace(/<[^>]*>/g, '').replace(/&#x27;/g, "'").replace(/&amp;/g, '&').replace(/&quot;/g, '"');
    const text = (html: string, cls: string) => {
      const m = new RegExp(`class="${cls}"[^>]*>(.*?)</p>`).exec(html);
      return m ? plain(m[1]!) : null;
    };
    const lucide = (html: string) => /class="lucide lucide-([a-z0-9-]+)/.exec(html)?.[1] ?? null;

    let seed = 31;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n;
    };
    const pick = <T,>(list: readonly T[]): T => list[r(list.length)]!;
    const now = Date.parse(FIXED_NOW);
    const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}) => {
      const name = pick([undefined, '', 'Front_Door', "Anna's", 'Élise', 'Keller']);
      const at = new Date(now).toISOString();
      return { entity_id, state, attributes: { ...attributes, ...(name !== undefined ? { friendly_name: name } : {}) }, last_changed: at, last_updated: at, context: { id: 'x', parent_id: null, user_id: null } };
    };
    const many = <T,>(max: number, make: (k: number) => T): T[] => Array.from({ length: r(max + 1) }, (_, k) => make(k));
    const onOff = ['on', 'off', 'off', 'unavailable'];
    const homes = [];
    for (let i = 0; i < 300; i++) {
      const alarm = r(4) === 0 ? undefined
        : ent(`alarm_control_panel.a${i}`, pick(['disarmed', 'armed_home', 'armed_away', 'armed_night', 'armed_vacation', 'arming', 'pending', 'triggered', 'unavailable', 'unknown']));
      const props = {
        alarm,
        people: many(4, (k) => ent(`person.p${k}`, pick(['home', 'home', 'not_home', 'work', 'unknown']))),
        locks: many(3, (k) => ent(`lock.l${k}`, pick(['locked', 'locked', 'unlocked', 'open', 'locking', 'jammed', 'unavailable', 'unknown']))),
        garages: many(2, (k) => ent(`cover.g${k}`, pick(['closed', 'closed', 'open', 'opening', 'closing', 'unavailable', 'unknown']), { device_class: pick(['garage', 'gate']) })),
        doorSensors: many(3, (k) => ent(`binary_sensor.d${k}`, pick(onOff), { device_class: pick(['door', 'garage_door']) })),
        windowSensors: many(3, (k) => ent(`binary_sensor.w${k}`, pick(onOff), { device_class: pick(['window', 'opening']) })),
        motionSensors: many(3, (k) => ent(`binary_sensor.m${k}`, pick(onOff), { device_class: pick(['motion', 'occupancy', 'presence']) })),
        cameras: many(3, (k) => ent(`camera.c${k}`, 'idle')),
      };
      const html = renderToStaticMarkup(createElement(SecurityTafel as never, props as never));
      const head = /<div class="g-tafel__head">(.*?)<\/div><\/div>/.exec(html)?.[0] ?? '';
      const people = /<div class="g-tafel__people">(.*?)<\/span><\/div>/.exec(html)?.[0] ?? null;
      homes.push({
        ...props, alarm: alarm ?? null,
        head: {
          tone: /class="g-tafel__badge" data-tone="([a-z]+)"/.exec(head)?.[1] ?? null, icon: lucide(head),
          kicker: text(head, 'g-tafel__kicker'), title: text(head, 'g-tafel__title'),
        },
        faces: people === null ? [] : people.split('class="g-tafel__face"').slice(1).map((f) => ({
          home: f.startsWith(' data-home=""'),
          label: plain(/aria-label="([^"]*)"/.exec(f)?.[1] ?? ''),
          initial: plain(/<span aria-hidden="true">([^<]*)<\/span>/.exec(f)?.[1] ?? ''),
        })),
        peopleText: people === null ? null : ((m) => m ? plain(m[1]!) : null)(/class="g-tafel__people-label">([^<]*)</.exec(people)),
        figures: html.split('<div class="g-tafel__cell"').slice(1).map((c) => ({
          id: /data-tafel="([a-z]+)"/.exec(c)?.[1] ?? null, tone: /^ data-tone="([a-z]+)"/.exec(c)?.[1] ?? null, icon: lucide(c),
          label: plain(/class="g-tafel__label-text">([^<]*)</.exec(c)?.[1] ?? ''),
          value: plain(/class="g-tafel__value">([^<]*)</.exec(c)?.[1] ?? ''),
        })),
      });
    }
    expect(homes.filter((h) => h.figures.length >= 4).length).toBeGreaterThan(20);
    writeJson(join(FIX, 'securityTafel.json'), { states, homes });
    vi.doUnmock('../../../dashboard/src/app/glas/useUiStyle');
    vi.doUnmock('../../../dashboard/src/i18n/useT');
    vi.doUnmock('../../../dashboard/src/nvr/cameraSource');
    vi.resetModules();
  });

  it('golden: heating plan, setpoints and room climate', async () => {
    const climate = await import('../../../dashboard/src/components/home/climateLogic');
    const heatingSave = await import('../../../dashboard/src/components/heating/heatingSave');
    let seed = 11;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n;
    };
    const pick = <T,>(list: readonly T[]): T => list[r(list.length)]!;
    const times = ['00:00', '05:30', '06:00', '08:30', '12:00', '16:30', '22:00', '23:55', '24:00'];
    type Week = ReturnType<typeof core.emptyHeatingWeek>;
    const randomBlocks = () => {
      // sorted cut points make valid days; touching periods happen too
      const cuts = [...new Set(Array.from({ length: r(6) }, () => pick(times)))].sort();
      const blocks = [];
      for (let i = 0; i + 1 < cuts.length; i += r(3) === 0 ? 1 : 2) blocks.push({ from: cuts[i]!, to: cuts[i + 1]! });
      return blocks;
    };
    const randomWeek = (): Week => {
      const week = core.emptyHeatingWeek();
      const a = randomBlocks();
      for (const d of core.HEATING_WEEKDAYS) week[d] = r(3) === 0 ? randomBlocks() : a.map((b) => ({ ...b }));
      return week;
    };
    const full = [{ from: '00:00', to: '24:00' }];
    const always = Object.fromEntries(core.HEATING_WEEKDAYS.map((d) => [d, full])) as Week;
    const weeks = [core.emptyHeatingWeek(), always, { ...always, sunday: [] }, ...Array.from({ length: 60 }, randomWeek)];

    // the status line at many instants (the generator runs in UTC)
    const status = [];
    for (let i = 0; i < 600; i++) {
      const now = new Date(Date.parse(FIXED_NOW) + r(7 * 24 * 60) * 60_000 + r(60) * 1000);
      const input = {
        automationOn: r(12) > 0, scheduleOn: pick([true, false, null]), windowOpen: r(12) === 0,
        week: r(6) === 0 ? null : pick(weeks),
        nextEvent: pick([null, 'kaputt', new Date(now.getTime() + r(3 * 24 * 60) * 60_000).toISOString(), '2026-06-17T00:00:00+00:00', '2026-06-01T00:00:00+00:00']),
      };
      status.push({ ...input, now: now.toISOString(), result: core.heatingPlanStatus({ ...input, now }) });
    }

    const raw = (from: unknown, to: unknown) => ({ 'schedule.x': { monday: [{ from, to }] } });
    const responses: unknown[] = [
      null, 'x', {}, { 'schedule.x': null }, { 'schedule.y': {} }, { 'schedule.x': {} }, { 'schedule.x': { monday: 'x' } }, { 'schedule.x': { monday: [null] } },
      { 'schedule.x': { monday: [{ from: '16:30:00', to: '22:00:00', data: {} }, { from: '06:00:00', to: '08:30:00' }], sunday: [] } },
      raw('06:00:00', '23:59:59.999999'), raw('00:00', '24:00:00'), raw('24:00', '24:00'), raw('6:5', '7:00'), raw('6:05', '7:00'), raw('06:00:10', '06:00:50'),
      raw(' 06:00 ', '07:00'), raw('25:00', '26:00'), raw('06:60', '07:00'), raw('06:00', null), raw('06:00:61', '07:00'), raw('08:00', '07:00'), raw('', ''),
    ];
    const blockLists = [
      [], [{ from: '06:00', to: '08:00' }, { from: '08:00', to: '24:00' }], [{ from: '08:00', to: '10:00' }, { from: '06:00', to: '08:01' }],
      [{ from: '06:00', to: '06:00' }], [{ from: '24:00', to: '24:00' }], [{ from: '6:00', to: '08:00' }], [{ from: '06:00', to: '24:01' }], [{ from: '06:00', to: '24:00' }],
      Array.from({ length: 10 }, (_, i) => ({ from: core.periodTimeOf(i * 60), to: core.periodTimeOf(i * 60 + 30) })),
      Array.from({ length: 11 }, (_, i) => ({ from: core.periodTimeOf(i * 60), to: core.periodTimeOf(i * 60 + 30) })),
      [{ from: '06:00', to: '06:03' }, { from: '06:05', to: '07:00' }], [{ from: '00:05', to: '23:55' }], full,
      ...weeks.map((w) => w.monday),
    ];
    const edits = [];
    for (const blocks of blockLists.filter((b) => core.validHeatingBlocks(b))) {
      const sorted = core.sortHeatingBlocks(blocks);
      const moves = sorted.flatMap((_, index) => (['from', 'to'] as const).flatMap((edge) =>
        [0, 3, 361, 602.5, 1439, 1440].map((minutes) => ({ index, edge, minutes, range: core.periodEdgeRange(sorted, index, edge), result: core.movePeriodEdge(sorted, index, edge, minutes) }))));
      edits.push({ blocks: sorted, moves, added: core.addHeatingBlock(sorted), lengths: sorted.map(core.periodLength) });
    }
    const plansReg = {
      areas: [], devices: [{ id: 'd1', area_id: 'bad', name: 'x' }],
      entities: [
        ['automation.b', 'kueche', ['heizplan']], ['automation.a', 'kueche', ['heizplan']], ['schedule.k', 'kueche', ['heizplan']],
        ['input_number.k_komfort', 'kueche', ['heizplan']], ['input_number.k_eco', 'kueche', ['heizplan']], ['climate.k2', 'kueche', []], ['climate.k1', 'kueche', []],
        ['automation.heizplan_speichern', 'flur', ['heizplan']], ['automation.ohne', 'flur', []], ['input_number.bad_comfort', null, ['heizplan']],
        ['automation.aus', 'bad', ['heizplan']], ['automation.lose', null, ['heizplan']], ['schedule.nur', 'buero', ['heizplan']],
      ].map(([entity_id, area_id, labels]) => ({
        entity_id, area_id, labels, device_id: entity_id === 'input_number.bad_comfort' ? 'd1' : null, entity_category: null, hidden_by: entity_id === 'schedule.k' ? 'user' : null,
        disabled_by: entity_id === 'automation.a' ? 'user' : null, original_name: null, icon: null, platform: 'x',
      })),
    } as never;

    const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}) =>
      ({ entity_id, state, attributes, last_changed: FIXED_NOW, last_updated: FIXED_NOW, context: { id: 'x', parent_id: null, user_id: null } });
    const follow = [];
    for (let i = 0; i < 200; i++) {
      const input = {
        phase: pick(['comfort', 'eco', 'off', 'window', 'unknown'] as const), expected: pick([null, 18, 20.5, 21]), changedAt: 0, now: pick([0, 179_999, 180_000, 900_000]),
        thermostats: Array.from({ length: r(3) }, (_, k) => ent(`climate.t${k}`, pick(['heat', 'off', 'unavailable', 'unknown']), {
          ...(r(5) ? { temperature: pick([18, 20.5, 20.7, 20.8, 21, 'x']) } : {}), ...(r(2) ? { target_temp_step: pick([0.1, 0.5, 1]) } : {}),
        })),
      };
      follow.push({ ...input, result: core.heatingThermostatDeviates(input as never) });
    }

    const climateCases = [];
    for (let i = 0; i < 250; i++) {
      const attrs: Record<string, unknown> = {};
      if (r(5)) attrs['temperature'] = pick([18, 20.5, 21.3, 7, 35, null, 'x']);
      if (r(2)) attrs['target_temp_step'] = pick([0.1, 0.5, 1, 2]);
      if (r(2)) attrs['min_temp'] = pick([5, 7, 15]);
      if (r(2)) attrs['max_temp'] = pick([25, 30, 90]);
      const unit = pick([null, '°C', '°F'] as const);
      const sp = climate.climateSetpoint(attrs, unit);
      const e = ent('climate.x', pick(['off', 'heat', 'cool', 'auto', 'heat_cool', 'unavailable']), { hvac_action: pick([undefined, 'heating', 'cooling', 'idle', 'drying']) });
      const h: Record<string, unknown> = {};
      if (r(5)) h['humidity'] = pick([45, 52.5, 60, null]);
      if (r(2)) h['target_humidity_step'] = pick([0, 1, 5, -1]);
      if (r(2)) h['min_humidity'] = pick([30, 80]);
      if (r(2)) h['max_humidity'] = pick([70, 100]);
      const hs = core.humiditySetpoint(h);
      const he = ent('humidifier.x', pick(['on', 'off', 'unavailable']), { action: pick([undefined, 'drying', 'humidifying', 'idle', 'off']) });
      climateCases.push({
        attributes: attrs, unit, setpoint: sp, up: sp.value === null ? null : climate.stepSetpoint(sp.value, 1, sp), down: sp.value === null ? null : climate.stepSetpoint(sp.value, -1, sp),
        entity: e, tone: core.climateTone(e),
        humidity: h, humiditySetpoint: hs, humidityUp: hs.value === null ? null : core.stepHumidity(hs.value, 1, hs), humidityDown: hs.value === null ? null : core.stepHumidity(hs.value, -1, hs),
        humidifier: he, humidifierTone: core.humidifierTone(he),
      });
    }
    const helpers = [];
    for (let i = 0; i < 60; i++) {
      const h = { id: 'input_number.x', value: 20, min: 5, max: 30, step: pick([0.1, 0.5, 1]), unit: '°C' };
      const value = pick([5, 18, 20.5, 21.3, 30]);
      helpers.push({ step: h.step, value, up: heatingSave.stepHeatingValue(value, 1, h), down: heatingSave.stepHeatingValue(value, -1, h) });
    }

    const glances = [];
    for (let i = 0; i < 200; i++) {
      const map: Record<string, ReturnType<typeof ent>> = {};
      const sensors = ['sensor.a', 'sensor.b', 'sensor.c', 'sensor.d'].filter(() => r(4) > 0);
      for (const id of sensors) if (r(8)) map[id] = ent(id, pick(['21.5', '48', 'unavailable', '22 °C']), { device_class: pick(['temperature', 'humidity', 'power', undefined]), ...(r(3) ? { unit_of_measurement: pick(['°C', '%', '']) } : {}) });
      const climates = ['climate.a', 'climate.b'].filter(() => r(3) > 0);
      for (const id of climates) if (r(5)) map[id] = ent(id, 'heat', { current_temperature: pick([19, 21.4, null, 'x']) });
      const room = { id: 'a', name: 'A', entityIds: [...sensors, ...climates], domains: { sensor: sensors, climate: climates } };
      const source = pick([undefined, undefined, 'sensor.a', 'sensor.b', 'climate.a', 'climate.b', 'sensor.fremd']);
      glances.push({ sensors, climates, entities: Object.values(map), source: source ?? null, result: core.roomGlances(room as never, map, source) });
    }

    const weekCases = weeks.map((w) => ({
      week: w, groups: core.heatingDayGroups(w).map((g) => ({ ...g, kind: core.heatingDayGroupKind(g.days) })),
      save: core.heatingSaveDays(w, ['sunday', 'monday', 'wednesday']), changed: core.heatingChangedDays(w, ['sunday', 'monday', 'tuesday'], weeks[5]!.monday),
    }));
    writeJson(join(FIX, 'heating.json'), {
      status, responses: responses.map((response) => ({ response, week: core.parseHeatingWeek(response, 'schedule.x') })),
      valid: blockLists.map((blocks) => ({ blocks, valid: core.validHeatingBlocks(blocks) })), edits, weeks: weekCases, compare: weeks[5]!.monday,
      plans: { registries: plansReg, result: core.findHeatingPlans(plansReg) }, demoPlans: core.findHeatingPlans(core.DEMO_REGISTRIES), follow, climate: climateCases, helpers, glances,
    });
  });

  it('golden: heating setup', () => {
    // core heatingSetup.ts: names and ids, rooms without a plan over random registries, start values, the automation
    let seed = 23;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n;
    };
    const pick = <T,>(list: readonly T[]): T => list[r(list.length)]!;
    const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}) =>
      ({ entity_id, state, attributes, context: { id: 'x', parent_id: null, user_id: null }, last_changed: FIXED_NOW, last_updated: FIXED_NOW });

    const names = ['Küche', 'Ku\u0308che', 'Zimmer Jannick', 'Bad/WC  Süd', 'Großes Café', '  ✨  ', 'ÄÖÜ', 'Straße 7', 'Ångström', 'ﬁlm', '２階', 'İstanbul', '_a_', 'Œuvre', '1. OG', '']
      .map((name) => ({ name, slug: core.heatingRoomSlug(name) }));
    const areaIds = ['0f3a9c2e-1b', 'küche', 'a b', 'wohnzimmer_2', '🏠x', 'A.B'].map((id) => ({ id, automation: core.heatingSetupAutomationId(id) }));

    const rooms = [];
    for (let i = 0; i < 150; i++) {
      const areas = ['bad', 'kueche', 'a-1', 'gast'].filter(() => r(5) > 0).map((area_id) => ({ area_id, name: pick(['Bad', 'Küche', 'Ärmel', 'Gast', 'bad']) }));
      const devices = ['d1', 'd2'].map((id) => ({ id, area_id: pick([null, 'bad', 'kueche', 'a-1']), name: id }));
      const entry = (entity_id: string, extra: Record<string, unknown> = {}) => ({
        entity_id, area_id: pick([null, null, 'bad', 'kueche', 'a-1', 'gast', 'gone']), device_id: pick([null, 'd1', 'd2']), entity_category: null,
        hidden_by: r(8) ? null : 'user', disabled_by: r(8) ? null : 'user', original_name: null, icon: null,
        labels: pick([undefined, [], ['x'], [core.HEATING_SKIP_LABEL], [core.HEATING_SKIP_LABEL]]), ...extra,
      });
      const climates = ['climate.a', 'climate.b', 'climate.c', 'climate.d_1'].filter(() => r(4) > 0);
      const autos = ['automation.x', 'automation.y', 'automation.z'];
      const entities = [
        ...climates.map((id) => entry(id)),
        ...autos.map((id) => entry(id, { platform: pick(['automation', 'automation', 'other']), unique_id: pick(['1700', 'heizplan_bad', 'heizplan_kueche', 'heizplan_a_1']), labels: r(3) ? [] : [core.HEATING_PLAN_LABEL] })),
      ];
      const registries = { areas, devices, entities } as unknown as Parameters<typeof core.findHeatingPlans>[0];
      const states = Object.fromEntries(climates.filter(() => r(8) > 0).map((id) => [id, ent(id, pick(['off', 'heat', 'heat', 'unavailable', 'unknown']), { hvac_modes: pick([['off', 'heat'], ['off', 'heat'], ['off', 'cool'], ['heat_cool', 'heat'], undefined]) })]));
      const automations = autos.filter(() => r(2) > 0);
      const related = automations.map(() => pick([null, {}, { entity: 'climate.a' }, { entity: ['climate.a', 'schedule.s'] }, { entity: ['climate.b', 3, 'climate.c'] }]));
      const covered = core.heatingCoveredThermostats(automations, related, registries);
      rooms.push({
        registries, entities: Object.values(states), automations, related, covered: [...covered].sort(),
        result: core.findHeatingSetupRooms({ registries, entities: states, plans: core.findHeatingPlans(registries), covered }),
      });
    }

    const temps = [];
    for (let i = 0; i < 120; i++) {
      const list = Array.from({ length: r(4) }, (_, k) => ent(`climate.${k}`, pick(['off', 'heat', 'auto']), {
        ...(r(3) ? { min_temp: pick([4.5, 5, 7, 25, null]) } : {}), ...(r(3) ? { max_temp: pick([20, 28, 30, 35]) } : {}),
        ...(r(3) ? { target_temp_step: pick([0.1, 0.5, 1, 0, 10, -1]) } : {}), ...(r(4) ? { temperature: pick([5, 18, 20.4, 21.25, 22.5, null, 'x']) } : {}),
      }));
      temps.push({ thermostats: list, result: core.heatingSetupTemps(list), prior: core.heatingPriorStates(list) });
    }

    const ids = [];
    for (let i = 0; i < 120; i++) {
      const items = (all: string[]) => all.filter(() => r(3) === 0).map((id) => ({ id, areaId: pick([null, 'k1', 'k2']), ...(r(4) ? {} : { yaml: true }) }));
      const numbers = items(['heizplan_kueche_komfort', 'heizplan_kueche_eco', 'heizplan_kueche_2_komfort', 'heizplan_kueche_2_eco', 'heizplan_kueche_3_eco']);
      const schedules = items(['zeitplan_heizung_kueche', 'zeitplan_heizung_kueche_2']);
      ids.push({ numbers, schedules, result: core.heatingSetupIds('kueche', 'k1', numbers, schedules) });
    }

    const taken = ['input_number.heizplan_kueche_2_komfort', 'input_number.heizplan_kueche_2_eco'];
    const suffixed = ['heizplan_kueche_komfort', 'heizplan_kueche_komfort_2', 'heizplan_kueche_komfort_13', 'heizplan_bad_komfort_2', 'heizplan_bad', 'x_eco_2'].flatMap((stem) =>
      (['_komfort', '_eco'] as const).map((suffix) => ({ id: `input_number.${stem}`, suffix, result: core.heatingSuffixedEntityId(`input_number.${stem}`, suffix, new Set(taken)) })));

    const contactStates = Object.fromEntries(['door', 'window', 'opening', 'garage_door', 'motion', 'window', undefined].map((device_class, i) => [`binary_sensor.c${i}`, ent(`binary_sensor.c${i}`, 'off', { device_class })]));
    const contactIds = ['binary_sensor.c6', 'binary_sensor.c5', 'light.x', ...Object.keys(contactStates).slice(0, 5), 'binary_sensor.gone'];

    const base = { roomName: 'Küche', description: 'd', thermostats: ['climate.a', 'climate.b'], schedule: 'schedule.s', comfort: 'input_number.k', eco: 'input_number.e', comfortValue: 20.5, ecoValue: 17 };
    writeJson(join(FIX, 'heatingSetup.json'), {
      names, areaIds, rooms, temps, ids, taken, suffixed,
      contacts: { entities: Object.values(contactStates), ids: contactIds, result: core.heatingSetupContacts(contactIds, contactStates) },
      automations: [[], ['binary_sensor.f']].map((contacts) => ({ contacts, result: core.heatingAutomationConfig({ ...base, contacts }) })),
    });
  });

  it('golden: entity history', () => {
    let seed = 5;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n;
    };
    const pick = <T,>(list: readonly T[]): T => list[r(list.length)]!;
    const now = Date.parse(FIXED_NOW);
    const states = ['on', 'off', 'unavailable', 'unknown', '21.4', '-3', '1e3', '', ' 7 ', '.5', '5.', 'inf', 'nan', '+2', '1.2.3'];
    const rows = (): unknown[] => Array.from({ length: r(7) }, () => pick<unknown>([
      { s: pick(states), lu: now / 1000 - r(90000) + 0.25 }, { s: pick(states), lu: now / 1000 - r(90000) },
      { state: pick(states), last_updated: new Date(now - r(90000) * 1000).toISOString() },
      { state: pick(states), last_changed: new Date(now - r(90000) * 1000).toISOString() },
      { s: 5, lu: 1 }, { s: 'on' }, null, 'x', { state: 'on', last_updated: 'nie' },
    ]));
    const series = Array.from({ length: 200 }, rows).map((input) => {
      const points = core.parseHistoryStates(input);
      return { input, points, numeric: core.isNumericHistory(points) };
    });
    const logbook = Array.from({ length: 60 }, () => Array.from({ length: r(7) }, () => pick<unknown>([
      { when: now / 1000 - r(90000), state: pick(states) }, { when: now / 1000 - r(5), state: 'on', context_user_id: 'u' },
      { when: now / 1000, name: 'Automation', message: 'triggered' }, { when: 'x', state: 'on' }, null,
    ]))).map((input) => ({ input, entries: core.parseLogbookEntries(input) }));
    const ent = (id: string, state: string) => ({ entity_id: id, state, attributes: {}, context: { id: 'x' }, last_changed: FIXED_NOW, last_updated: FIXED_NOW });
    const demo = [['light.a', 'on'], ['light.b', 'off'], ['lock.a', 'locked'], ['cover.a', 'open'], ['media_player.tv', 'playing'],
      ['climate.x', 'heat'], ['person.a', 'home'], ['vacuum.a', 'docked'], ['sensor.temp', '21.4'], ['sensor.power', '730'], ['sensor.neg', '-0.2']]
      .flatMap(([id, state]) => [24, 168].map((hours) => ({
        id, state, hours, points: core.generateDemoHistory(ent(id!, state!) as never, now - hours * 3_600_000, now),
      })));
    writeJson(join(FIX, 'history.json'), { now: FIXED_NOW, series, logbook, demo });
  });

  it('golden: waste', () => {
    // detectWasteBins over random sensors of the waste_collection_schedule integration (generator runs in UTC)
    let seed = 3;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n;
    };
    const pick = <T,>(list: readonly T[]): T => list[r(list.length)]!;
    const now = Date.parse(FIXED_NOW);
    const dates = ['2026-06-14', '2026-06-15', '2026-06-16', '2026-06-20', '2026-07-01', '2026-06-15T05:00:00+02:00',
      ' 2026-06-18 ', '2026-13-01', '2026-06-32', 'morgen', '2026-6-1', '2026-02-30'];
    const typeNames = ['Graue Tonne', 'Graue Tonne (verlegt)', 'Gelber Sack', 'gelber  sack', 'Bio (x) (y)', 'Papier (a(b)',
      'Glas ( )', ' (nur) ', 'Restmüll\t(moved) ', 'Christbaum'];
    const daysVals: unknown[] = [undefined, null, 0, 1, 2, -1, 7, 7.5, '3', ' 4 ', '', 'x', '0x10', 'Infinity', false, [], '1e1'];
    const homes = [];
    for (let i = 0; i < 150; i++) {
      const list = [];
      for (let k = r(7); k > 0; k--) {
        const id = `sensor.${pick(['grauetonne', 'gelber_sack', 'bio', 'papier', 'temp'])}${pick(['', '_komplett', '_verlegt'])}${r(3)}`;
        if (list.some((e) => e.entity_id === id)) continue;
        const attributes: Record<string, unknown> = {};
        if (r(4) > 0) attributes['upcoming'] = Array.from({ length: r(4) }, () => (r(8) === 0 ? 'x' : r(8) === 0 ? { type: 'Bio' } : { date: pick(dates), ...(r(2) ? { type: pick(typeNames) } : {}) }));
        if (r(3) > 0) attributes['types'] = Array.from({ length: r(3) }, () => (r(9) === 0 ? 5 : pick(typeNames)));
        const d = pick(daysVals);
        if (d !== undefined) attributes['daysTo'] = d;
        if (r(2)) attributes['friendly_name'] = pick(['Waste Collection Schedule Graue_Tonne', 'waste collection schedule  bio', 'Papier', 'Waste Collection Schedule']);
        if (r(2)) attributes['icon'] = pick(['mdi:trash-can', 'mdi:recycle']);
        list.push({ entity_id: id, state: 'x', attributes, last_changed: FIXED_NOW, last_updated: FIXED_NOW, context: { id: 'x', parent_id: null, user_id: null } });
      }
      const map = Object.fromEntries(list.map((e) => [e.entity_id, e]));
      const hidden = list.filter(() => r(9) === 0).map((e) => e.entity_id);
      const withNow = r(3) > 0;
      homes.push({ entities: list, hidden, withNow, bins: core.detectWasteBins(map, { hidden, nowMs: withNow ? now : undefined }) });
    }
    const numbers = ['7', ' 7 ', '+7', '-7', '.5', '5.', '1e3', '1e', '0x1A', '0X1a', '0o17', '0b101', '-0x10', 'Infinity', '-Infinity', 'inf',
      'nan', '1_0', '1,5', '١', ' 7　', '00', '0x', '.e1', '1.e2', '+.5', '--1'];
    writeJson(join(FIX, 'waste.json'), {
      now: FIXED_NOW, homes,
      typeNames: typeNames.map((t) => [t, core.wasteTypeName(t)]),
      dates: dates.map((d) => [d, core.parseWasteDate(d)]),
      numbers: numbers.map((n) => [n, Number.isNaN(Number(n)) ? null : Number.isFinite(Number(n)) ? Number(n) : String(Number(n))]),
    });
  });

  it('golden: sentinel', async () => {
    const api = await import('@sentinel-nvr/web/api');
    const inputs = ['', '   ', 'nvr.example.com', 'https://NVR.Example.com:443/', 'http://192.0.2.10:10443',
      'https://192.0.2.10:10443/endpoint/@local/sentinel-nvr/public/?token=abc&embed=1',
      'https://proxy.example/scrypted/endpoint/@local/sentinel-nvr/', 'https://h/a//endpoint/x?token=%20t%2Fx%20',
      'https://h/?token=a+b', 'https://h/?token=', 'not a url', 'ftp://x.example'];
    const setup = inputs.map((input) => ({ input, out: api.parseSentinelSetup(input) }));
    const urls = [
      { origin: 'https://h:10443', prefix: '', token: 'tok', path: 'api/cameras' },
      { origin: 'https://h:10443/', prefix: '/scrypted/', token: 'a b/ü+&', path: 'api/snapshot?camera=33' },
      { origin: 'https://h', prefix: '', token: '', path: 'api/stats' },
    ].map((c) => ({
      ...c,
      publicBase: api.sentinelPublicBase(c.origin, c.prefix),
      loginBase: api.sentinelLoginBase(c.origin, c.prefix),
      url: api.sentinelUrl(api.sentinelPublicBase(c.origin, c.prefix), c.token, c.path),
      timeline: api.sentinelTimelineLink(c.origin, 'cam 3/ä', 1781516460123.6, c.prefix),
      timelineNow: api.sentinelTimelineLink(c.origin, '33', undefined, c.prefix),
    }));
    const client = new api.SentinelClient('https://h:10443', 't/k n', { prefix: '/p' });
    const clientUrls = {
      base: client.base, entry: client.entryUrl,
      snapshot: client.snapshotUrl('33'), snapshotW: client.snapshotUrl('a b', 1781516460123, 640.4),
      evthumb: client.eventThumbUrl('33', 1781516460123.5), evframe: client.eventFrameUrl('33', 17), thumb: client.segmentThumbUrl('x/y'),
      exportFile: client.exportFileUrl('a/b'),
      signaling: client.signalingUrl('33'), signalingParams: client.signalingUrl('3 3', { compat: '1', noaudio: 'a&b' }),
    };
    const states = [
      { recording: false, online: true }, { recording: true, online: false, stalled: true },
      { recording: true, online: false }, { recording: true, online: true }, { recording: true, online: true, stalled: false },
    ].map((cam) => ({ cam, out: api.sentinelRecordingState(cam) }));
    writeJson(join(FIX, 'sentinel.json'), { setup, urls, client: clientUrls, states });
  });

  it('golden: sentinel rules', async () => {
    // the camera page's rules without a DOM. The package exports only a part of them (and its player and ui entries need
    // a browser), so the modules are taken from the source maps of the installed version.
    const lib = await sentinelSources();
    const api = await lib<typeof import('@sentinel-nvr/web/api')>('api/index');
    const groupsMod = await lib('ui/timeline-groups');
    const cam = await lib('ui/camera-logic');
    const clip = await lib('ui/clip-logic');
    const relay = await lib('player/relaystate');
    const settle = await lib('player/settle');
    const skip = await lib('player/skip');
    const stills = await lib('player/stills');
    const clipList = await lib('player/clips');
    const { suggestArea, camerasForArea } = await import('../../../dashboard/src/nvr/cameraSource');
    const ui = await lib('ui/format-text');
    let seed = 77;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor((seed / 2147483648) * n);
    };
    const pick = <T,>(a: readonly T[]): T => a[r(a.length)]!;
    const times = (n: number, f: (i: number) => unknown) => Array.from({ length: n }, (_, i) => f(i));
    const T0 = Date.parse(FIXED_NOW);
    const before = process.env.TZ;
    try {
      const NAMES = ['ring', 'person', 'car', 'bike', 'animal', 'package', 'motion', 'truck'];
      const event = (i: number, base = T0) => {
        const timestamp = base - i * 97_000 - r(60_000);
        return {
          id: `e${i}`, timestamp, classes: NAMES.filter(() => r(4) === 0), score: 0.5,
          ...(r(3) ? { startTs: timestamp - pick([0, 1000, 6000, 10_000, 3_600_000, -500]) } : {}),
          ...(r(3) ? { endTs: timestamp + pick([0, 1500, 2999, 18_000, 240_000, -4000]) } : {}),
          ...(r(5) ? {} : { open: true }),
        };
      };

      const events = times(150, (i) => {
        const ev = event(i);
        const off = NAMES.filter(() => r(2));
        return {
          ev, off, now: T0, classes: api.sentinelClassesOf(ev), main: api.sentinelClassOf(ev),
          hidden: api.sentinelEventHidden(ev, Object.fromEntries(off.map((k) => [k, true]))),
          span: api.sentinelEventSpan(ev, T0) ?? null, play: api.sentinelEventPlayTs(ev), clip: clip.clipRangeForEvent(ev, T0),
        };
      });
      const durations = [0, -5, 499, 500, 1499, 59_499, 59_500, 61_000, 3_599_499, 3_599_500, 3_661_000, 90_000_000]
        .map((ms) => ({ ms, out: api.sentinelDuration(ms) }));

      const storage = times(120, () => {
        const total = pick([0, 1e12, 3.84e12]);
        const st = {
          cameras: 1, recording: 1, eventsToday: 0, segments: 1, bytes: pick([0, 5e9, 912e9, 3.6e12]),
          retentionDays: pick([7, 14, 30]), diskTotal: total, diskFree: Math.round((total * r(100)) / 100),
          minFreeBytes: pick([0, 100e9, 5e12]),
          ...(r(8) ? { earliest: T0 - pick([0, 1_800_000, 3_600_000, 86_400_000 * 3, 86_400_000 * 14, 86_400_000 * 40, -5]) } : {}),
        };
        return { st, now: T0, out: api.sentinelStorageForecast(st, T0) };
      });
      const bytes = core.LOCALES.flatMap((locale) => [0, -1, 1, 512, 1023, 1024, 1025, 1536, 1024 ** 2 - 1, 1024 ** 2, 849.4 * 1024 ** 3,
        1024 ** 3, 1024 ** 4 * 2.25, 1024 ** 5 * 3].map((b) => ({ b, locale, out: api.sentinelHumanBytes(b, locale) })));
      // the words of "vor 4 min" and "12 Tage"
      const words = core.LOCALES.flatMap((locale) => {
        const dict = JSON.parse(readFileSync(join(CORE, 'locales', `${locale}.json`), 'utf8')) as Record<string, string>;
        const en = JSON.parse(readFileSync(join(CORE, 'locales', 'en.json'), 'utf8')) as Record<string, string>;
        const t = (key: string, vars?: Record<string, string | number>) => core.translate(dict, en, locale, key, vars);
        return [-5000, 0, 59_999, 60_000, 89_999, 90_000, 3_599_000, 3_600_000, 5_400_000, 86_399_000, 86_400_000, 4e8].map((ago) => ({
          locale, ago, now: T0, relative: ui.fmtRelative(T0 - ago, t, T0), days: ui.fmtDays(ago / 86_400_000, t),
        }));
      });

      // calendar days around clock changes: Berlin and New York (1 h at night), Santiago (at midnight), Lord Howe (30 min)
      const ZONES = ['Europe/Berlin', 'America/New_York', 'UTC', 'America/Santiago', 'Australia/Lord_Howe', 'Asia/Kathmandu'];
      const changes = ['2026-03-29T01:00:00Z', '2026-10-25T01:00:00Z', '2026-03-08T07:00:00Z', '2026-11-01T06:00:00Z',
        '2026-04-05T03:00:00Z', '2026-09-06T04:00:00Z', '2026-04-04T15:00:00Z', '2026-10-03T15:30:00Z', FIXED_NOW].map((x) => Date.parse(x));
      const clock = ZONES.flatMap((tz) => {
        process.env.TZ = tz;
        return changes.flatMap((c) => times(5, () => {
          const ts = c + (r(192) - 96) * 900_000 + r(900_000);
          const n = r(9) - 4, h = r(24), m = r(60), s = r(60);
          const step = pick([15_000, 60_000, 300_000, 900_000, 1_800_000, 3_600_000, 10_800_000, 21_600_000]);
          const from = ts - r(16) * step, to = ts + r(16) * step;
          return {
            tz, ts, n, h, m, s, step, from, to, day: api.sentinelDayOf(ts), add: api.sentinelAddDays(ts, n), end: api.sentinelDayEnd(ts),
            at: api.sentinelAtTime(ts, h, m, s), wall: api.sentinelWallSeconds(ts), marks: api.sentinelWallMarks(from, to, step),
            ambiguous: clip.clipTimeAmbiguous(ts),
            nav: cam.dateChipNav(api.sentinelDayOf(ts), api.sentinelDayOf(c), api.sentinelDayOf(c + 86_400_000)),
            oldest: api.sentinelDayOf(c), today: api.sentinelDayOf(c + 86_400_000),
          };
        }));
      });

      process.env.TZ = 'Europe/Berlin';
      // recordings with small, larger and long gaps, some without a length
      const clipsOf = (start: number, n: number) => {
        let t = start;
        return times(n, () => {
          t += pick([0, 0, 0, 30, 1350, 1999, 2000, 2001, 45_000]);
          const duration = pick([60_000, 60_000, 60_000, 12_345, 0]);
          const c = { id: `s${t}`, startTime: t, ...(r(9) ? { duration } : {}) };
          t += duration || 60_000;
          return c;
        }) as { id: string; startTime: number; duration?: number }[];
      };
      const clipCases = times(40, () => {
        const clips = clipsOf(T0 - 1_500_000, 20);
        const next = clips.filter(() => r(6)).concat(clipsOf(T0 + 4_000_000, r(3)));
        const idx = r(clips.length + 2) - 1;
        const ts = T0 - 1_520_000 + r(1_600_000);
        const from = T0 - 1_600_000 + r(1_700_000), to = from + pick([0, 900, 30_000, 600_000, 1_800_000, 1_800_001, -20]);
        const now = T0 + pick([0, 5000, 600_000]);
        return {
          clips, next, idx, ts, from, to, now, runs: api.sentinelClipRuns(clips).map((x) => [x.s, x.e]), at: clipList.clipAt(clips, ts),
          carry: clipList.carryClipIndex(clips, next, idx), coverage: clip.clipCoverage(clips, { from, to }),
          hints: clip.clipHints({ from, to }, clips, now),
        };
      });
      const midnight = api.sentinelDayOf(T0);
      const merge = times(25, () => {
        const days = Object.fromEntries(times(r(4), (i) => {
          const day = api.sentinelAddDays(midnight, -i * pick([1, 1, 2]));
          const span = (x: number) => [day + x, day + x + r(7_200_000)];
          return [day, {
            clips: clipsOf(day - 30_000, 5), events: times(4, (k) => ({ ...event(k + i * 10, day + 40_000_000), id: r(5) ? `d${day}-${k}` : '' })),
            motion: times(6, (k) => span(k * 3_600_000 - 60_000)), ...(r(3) ? { codecs: `avc1.${i}` } : {}),
          }];
        }) as [number, never][]);
        const m = api.sentinelMergeDays(days);
        return { days, clips: m.clips.map((c) => c.id), events: m.events.map((e) => e.timestamp), motion: m.motion, codecs: m.codecs, oldestDay: m.oldestDay,
          today: cam.eventsOnDay(m.events, midnight), midnight };
      });
      const ranges = times(80, () => {
        const oldest = r(2) ? T0 - r(900_000) : undefined;
        const from = T0 - r(4_000_000), to = from + r(4_000_000), cap = !!r(3);
        const edge = pick(['from', 'to'] as const), ts = from + r(6_000_000) - 1_000_000;
        return { now: T0, oldest, from, to, cap, edge, ts,
          clamped: clip.clampClipRange({ from, to }, { now: T0, oldest, cap }), moved: clip.clipSetEdge({ from, to }, edge, ts) };
      });
      const errors = [0, 400, 404, 409, 413, 429, 500, 503, 507].flatMap((status) =>
        [undefined, '', 'busy', 'no space', 'no recording', 'too long', 'stream change', 'unknown export', 'bad range']
          .map((code) => ({ status, code, out: clip.clipErrorKind(status, code) })));
      const groups = times(60, () => {
        const list = (times(12, (i) => event(i)) as ReturnType<typeof event>[]).sort((a, b) => b.timestamp - a.timestamp);
        const vh = pick([400, 687]);
        const px = pick([0, vh / 259_200_000, vh / 7_200_000, vh / 1_000_000, vh / 120_000]);
        const bars = px > 0 ? groupsMod.groupBars(groupsMod.groupEvents(list, px, groupsMod.CAPSULE_PX), px, T0, T0 - 600_000).map((b: { top: number; height: number }) => [b.top, b.top + b.height]) : [];
        return { now: T0, events: list, px, vh, bars, out: groupsMod.groupEvents(list, px).map((g: never) => {
          const x = g as { events: { id: string }[]; cls: string };
          return { ids: x.events.map((e) => e.id), cls: x.cls, zoom: groupsMod.groupZoomPx(g, px, vh, vh / 120_000), label: groupsMod.groupCountLabel(x.events.length) };
        }) };
      });
      const refresh = times(40, () => {
        const s = { hidden: !r(4), gestureAt: pick([0, T0 - 9_999, T0 - 10_000, T0 - 500]), settling: !r(4), now: T0 };
        return { ...s, out: cam.todayRefreshAllowed(s) };
      });

      const positions = times(200, () => {
        const t = pick([undefined, 0, -1, T0, T0 + 5000, T0 + 5001, T0 - 90_000]);
        const seekAt = T0 - pick([0, 2499, 2500, 9000]);
        const fresh = !!r(6);
        const at = T0 - r(3000), v = pick([null, 0, 1, -60, 300.5]), rate = pick([0, 1, 8, -400]), target = r(2) ? T0 + r(100_000) - 50_000 : null;
        const drift = pick([null, -4000, 0, 700, 1000, 1000.4, 2500]), age = pick([0, 200, 600, -50]), since = pick([0, 1499, 1500]);
        const width = pick([0, 640, 1248, 1264, 1280]), marker = pick([0, 1248, 1264]), pending = !!r(3), video = pick([0, 1280]);
        const live = !r(3), by = pick([-15_000, 15_000]), current = pick([null, T0 - 30_000, T0 - 35_000, T0 - 35_001, T0 - 900_000]);
        const target2 = skip.skipTarget(live, current, by, T0);
        return {
          t, fresh, now: T0, seekAt, target: T0, verdict: relay.relayPosVerdict(t === undefined ? null : { t }, fresh, T0, seekAt, T0),
          pos: T0 - 100_000, at, v, rate, steer: target, playhead: relay.relayPlayhead(T0 - 100_000, at, T0, v, rate, target),
          drift, age, since, start: relay.startVerdict(drift, age, since),
          width, marker, pending, video, isMarker: stills.isMarkerFrame(pending, marker, width), lift: stills.seekLift(marker, width), avoid: stills.avoidWidth(width, video),
          live, by, current, skip: target2,
        };
      });
      const settles = times(40, () => {
        const target = T0, speed = pick([0, 1, 20, -300]);
        let pos = target + pick([-1, 1]) * pick([800, 20_000, 400_000]), at = T0 + 1500, now = at, prev: { pos: number; at: number } | null = null;
        const s = settle.settleStart(pos, target, now), start = { pos, now };
        const steps = times(40, () => {
          now += 250;
          if (r(3) === 0) {
            const near = Math.abs(pos - target) < 4000;
            const p = near ? pos + (now - at) * pick([1, 1, 0.4]) : pos + Math.sign(target - pos) * Math.min(Math.abs(target - pos), Math.abs(speed) * (now - at));
            prev = r(8) ? { pos, at } : null;
            pos = p; at = now;
          }
          const x = { pos, at, r: pick([null, 1, 1, 1, 12]), prev };
          return { x, now, out: settle.settleStep(s, x, target, now) };
        });
        return { target, start, steps };
      });
      const retries = [1, 2, 3, 4].map((n) => ({ n, out: relay.relayFailure(n) }));

      const areas = ['Küche', 'Garten', 'Garten Nord', 'Pool', 'Büro', 'Straße', 'Entrée', '', 'Wohn-Zimmer', 'Terrasse Süd', 'Hof'].map((name, i) => ({ id: `a${i}`, name }));
      const suggest = ['Kamera Pool', 'Buero', 'Garten Nord 2', 'garten', 'Nord', 'Süd', 'SUED', 'No', 'STRASSE', 'Entree vorne', 'Poolhaus', 'Wohn Zimmer',
        'wohnzimmer', '', '  ', 'Küchen', 'Ku\u0308che links', 'Hof/Einfahrt', 'İnnenhof'].map((name) => ({ name, out: suggestArea(name, areas) }));
      const cams = ['1', '2', '3'].map((id) => ({ id, name: id, recording: true, online: id !== '2', eventsToday: 0, stalled: id === '3' }));
      const assigned = { 1: 'a1', 2: null, 3: 'a1', 9: 'a1' };
      const rooms = { cams, assigned, ids: camerasForArea(assigned, 'a1', cams).map((c) => c.id) };

      const constants = {
        maxMs: clip.CLIP_MAX_MS, padMs: clip.CLIP_PAD_MS, leadMs: clip.CLIP_LEAD_MS, liveEdgeMs: clip.CLIP_LIVE_EDGE_MS,
        gapMs: clip.CLIP_GAP_MS, pollMs: clip.CLIP_POLL_MS, pollGiveUpMs: clip.CLIP_POLL_GIVEUP_MS,
        gapSnapMs: clipList.GAP_SNAP_MS, minSpanMs: api.SENTINEL_MIN_SPAN_MS, priority: api.SENTINEL_CLASS_PRIORITY,
        deadPolls: relay.DEAD_POLLS, retries: relay.RELAY_RETRIES, swapMs: stills.SWAP_MS, markCapMs: stills.MARK_CAP_MS,
        liftFrames: stills.LIFT_FRAMES, liftFadeMs: stills.LIFT_FADE_MS, stillCapMs: stills.STILL_CAP_MS,
        group: [groupsMod.GROUP_PX, groupsMod.GROUP_FILL, groupsMod.GROUP_MIN_STEP],
      };
      writeJson(join(FIX, 'sentinelRules.json'), { constants, events, durations, storage, bytes, words, clock, clipCases, merge, ranges, errors,
        groups, refresh, positions, settles, retries, areas, suggest, rooms });
    } finally {
      process.env.TZ = before;
      if (before === undefined) delete process.env.TZ;
    }
  });

  it('golden: battery window', () => {
    // the battery's window (EnergyBatteryWindow, EnergyBatteryHistory, EnergyBatteryParts): the battery now with its
    // times, limits and mode; its phases; "lasts until" with its day; the demo's days. The zone is set for this test only.
    let seed = 41;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor((seed / 2147483648) * n);
    };
    const pick = <T,>(a: readonly T[]): T => a[r(a.length)]!;
    const before = process.env.TZ;
    // the dashboard's own helpers (EnergyBatteryParts.tsx), copied: they are not in core
    const midnightAfter = (now: Date, h: number) => { const m = new Date(now); m.setHours(h, 0, 0, 0); return m.getTime(); };
    const fullAtToday = (at: number | null, now: Date) => (at === null ? null : at < midnightAfter(now, 24) ? at : null);
    const batteryTime = (at: number, locale: string) => new Intl.DateTimeFormat(locale, { hour: 'numeric', minute: '2-digit' }).format(at);
    const lastsUntil = (until: number, now: Date, locale: string) => {
      if (until >= midnightAfter(now, 48)) return null;
      return { key: until < midnightAfter(now, 24) ? 'energy.battery.lastsUntil' : 'energy.battery.lastsUntilTomorrow', time: batteryTime(until, locale) };
    };
    const batteryPower = (watts: number, locale: string) => {
      const w = Math.abs(watts);
      return Math.round(w) < 1000 ? `${core.formatNumber(Math.round(w), locale, { maxDecimals: 0 })} W` : `${core.formatNumber(w / 1000, locale, { minDecimals: 1, maxDecimals: 1 })} kW`;
    };
    // the battery now, with what the window shows
    const now: unknown[] = [];
    for (let k = 0; k < 250; k++) {
      process.env.TZ = pick(['Europe/Berlin', 'America/New_York', 'UTC']);
      const at = Date.parse(FIXED_NOW) + r(48) * 1_800_000 + r(900) * 1000;
      const entities: Record<string, unknown> = {};
      const regs: Record<string, unknown>[] = [];
      const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}) => {
        entities[entity_id] = { entity_id, state, attributes, last_changed: FIXED_NOW, last_updated: FIXED_NOW, context: { id: 'c' } };
      };
      const n = pick([1, 1, 1, 2]);
      const sources: Record<string, unknown>[] = [];
      for (let b = 0; b < n; b++) {
        const soc = `sensor.bat${b}_soc`, power = `sensor.bat${b}_power`;
        sources.push({ type: 'battery', stat_energy_from: `sensor.bat${b}_out`, stat_energy_to: `sensor.bat${b}_in`, stat_soc: soc,
          ...(r(5) ? { stat_rate: power } : {}), ...(r(4) ? { capacity: pick([5.12, 10, 2.5, 0, 13.4]) } : {}) });
        ent(soc, pick(['71', '99.6', '100', '10.4', '11', '20', '5', '50', '97', '88.2', '35', 'unavailable']));
        ent(power, pick(['-1200', '0', '30', '-49', '50', '-2.1', '0.8', '-3500', '800', '420', '999.6', '1000', 'unknown']), r(4) ? { unit_of_measurement: pick(['W', 'kW']) } : {});
        const device = r(6) ? `dev${b}` : null;
        const platform = r(6) ? 'aecc_battery' : 'other';
        regs.push({ entity_id: soc, device_id: device, platform, unique_id: `b${b}_soc` });
        if (r(4)) { regs.push({ entity_id: `number.bat${b}_max`, device_id: device, platform, unique_id: `b${b}_max_soc` }); ent(`number.bat${b}_max`, pick(['98', '100', '90', '80', 'unavailable', '0'])); }
        if (r(4)) { regs.push({ entity_id: `number.bat${b}_min`, device_id: device, platform, unique_id: `b${b}_min_soc` }); ent(`number.bat${b}_min`, pick(['10', '0', '20', '12', '95', 'x'])); }
        if (r(3)) {
          regs.push({ entity_id: `select.bat${b}_mode`, device_id: device, platform, unique_id: `b${b}_work_mode` });
          ent(`select.bat${b}_mode`, pick(['Self-Consumption (AI)', 'Custom / Manual', 'Time of Use', 'unavailable', '']));
        }
      }
      const prefs = { energy_sources: sources, device_consumption: [] };
      const ids = core.energyBatteryIds(prefs as never)!;
      const map = entities as never as Record<string, { state: string }>;
      const socs = ids.soc.map((i) => { const v = parseFloat(map[i]?.state ?? ''); return Number.isFinite(v) ? v : null; });
      const soc = core.combinedSoc(socs, ids.capacities);
      const powers = ids.power.map((i) => core.powerWatts(entities as never, i));
      const power = powers.length > 0 && powers.every((p) => p !== null) ? (powers as number[]).reduce((a, b) => a + b, 0) : null;
      const capacity = ids.capacities ? ids.capacities.reduce((a, b) => a + b, 0) : null;
      const details = core.batteryDetails(core.findBatteryDetails({ areas: [], devices: [], entities: regs } as never, ids.soc, ids.power), entities as never);
      const date = new Date(at);
      const status = soc === null ? null : core.batteryStatus(soc, power, capacity, date, { full: details.chargeLimit, reserve: details.reserve });
      const locale = pick(['de', 'en', 'fr']);
      const until = status && status.until !== null ? lastsUntil(status.until, date, locale) : null;
      now.push({ tz: process.env.TZ, at, locale, prefs, entities, registry: regs, soc, power, capacity, details, status,
        fullAt: status ? fullAtToday(status.at, date) : null, until, powerText: power === null ? null : batteryPower(power, locale) });
    }
    // phases over random charge series
    const phases: unknown[] = [];
    for (let k = 0; k < 200; k++) {
      const points: { t: number; v: number }[] = [];
      let t = Date.parse(FIXED_NOW) - 3 * 86_400_000, v = r(101);
      const count = r(80);
      for (let i = 0; i < count; i++) {
        t += 60_000 * (1 + r(240));
        v = Math.max(0, Math.min(100, v + pick([-5, -2, -1, -1, 0, 1, 1, 2, 4, 8, -12])));
        points.push({ t, v: r(30) ? v : r(3) ? NaN : v + 0.5 });
        if (r(25) === 0) points.push({ t: t - 120_000, v });
      }
      const nowMs = t + r(3) * 3_600_000 * (r(2) ? 1 : 0.2);
      const opts = r(3) ? {} : { minSwing: pick([1, 2, 5]), minRestMs: pick([0, 600_000, 7_200_000]), minPauseMs: pick([1_800_000, 7_200_000, 86_400_000]) };
      phases.push({ points: points.map((p) => ({ t: p.t, v: Number.isFinite(p.v) ? p.v : 'NaN' })), now: nowMs, opts, phases: core.batteryPhases(points, nowMs, opts) });
    }
    // the series combined (two batteries by capacity) and the demo's days
    process.env.TZ = 'Europe/Berlin';
    const combined: unknown[] = [];
    for (let k = 0; k < 40; k++) {
      const series = [...Array(1 + r(3))].map(() => [...Array(r(12))].map(() => ({ t: Date.parse(FIXED_NOW) + r(600) * 60_000, v: r(101) })));
      const caps = r(2) ? series.map(() => pick([5, 10, 2.5])) : null;
      const start = Date.parse(FIXED_NOW) + r(120) * 60_000;
      const step = pick([60_000, 300_000, 900_000]);
      combined.push({ series, caps, start, end: start + 6 * 3_600_000, step, out: core.combinedSocSeries(series, caps, start, start + 6 * 3_600_000, step) });
    }
    const demo = [
      ['2026-06-07T09:41:00.000Z', '2026-06-15T09:41:00.000Z', 71], ['2026-10-17T10:00:00.000Z', '2026-10-25T10:00:00.000Z', 55],
      ['2026-03-21T23:00:00.000Z', '2026-03-29T06:30:00.000Z', 30], ['2026-06-14T09:41:00.000Z', '2026-06-15T09:41:00.000Z', 71],
    ].map(([from, to, s]) => {
      const start = Date.parse(from as string), end = Date.parse(to as string);
      const e = new Date(end), d = new Date(start);
      const day = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
      const days = day < new Date(e.getFullYear(), e.getMonth(), e.getDate()).getTime();
      return { start, end, soc: s, out: days ? core.demoBatteryDays(start, end, s as number) : core.demoBatterySoc(day, end, s as number).filter((p) => p.t >= start) };
    });
    // Home Assistant's answer read as numbers (core `parseNumericHistory`, minimal shape)
    const parse: unknown[] = [];
    for (let k = 0; k < 60; k++) {
      const raw = [...Array(r(10))].map(() => {
        const o: Record<string, unknown> = {};
        if (r(8)) o.s = pick(['71', '20.5', 'unavailable', 'unknown', '', '-3', '1e2', '12abc', 'Infinity', '0']);
        if (r(4)) o.lu = pick([1781516460.1234, 1781516400, 1781516399.9995, 1781510000.5]);
        if (r(3)) o.lc = pick([1781516300.25, 1781500000, 1781516460.1234]);
        return r(20) ? o : null;
      });
      parse.push({ raw, out: core.parseNumericHistory(raw as never) });
    }
    // jumps that the energy counters do not explain: random charges with counters that follow, fall short or are missing
    const SLOT = 300_000;
    const corrections: unknown[] = [];
    for (let k = 0; k < 80; k++) {
      const points: { t: number; v: number }[] = [];
      let t = Date.parse(FIXED_NOW) - 2 * 86_400_000, v = 20 + r(60);
      const way = pick([1, -1]);
      const slow = r(6) === 0;
      for (let i = 0; i < 10 + r(20); i++) {
        t += 60_000 * (slow ? 20 : pick([1, 2, 3, 5, 9, 20]));
        v = Math.max(0, Math.min(100, v + way * (slow ? 1 : pick([1, 1, 1, 2, 3, 6, -1, -4]))));
        points.push({ t, v });
      }
      const count = 1 + r(2);
      const capacities = r(10) ? [...Array(count)].map(() => pick([5.12, 10])) : null;
      const ids = { charged: [...Array(count)].map((_, b) => `in${b}`), discharged: r(12) ? [...Array(count)].map((_, b) => `out${b}`) : [] };
      const size = (capacities ?? [5]).reduce((a, b) => a + b, 0);
      const stats: Record<string, { start: number; change: number | null }[]> = {};
      const honest = r(3);
      for (const [list, dir] of [[ids.charged, 1], [ids.discharged, -1]] as const) {
        for (const id of list) {
          const rows: { start: number; change: number | null }[] = [];
          for (let s = Math.floor(points[0]!.t / SLOT) * SLOT - 2 * SLOT; s <= t + 3 * SLOT; s += SLOT) {
            const at = (ms: number) => points.reduce((x, p) => (p.t <= ms ? p.v : x), points[0]!.v);
            const real = (Math.max(0, dir * (at(s + SLOT - 1) - at(s - 1))) * size) / 100 / count;
            // rows without energy are the many: only a missing one says something
            if (r(60) === 0) { if (r(2)) rows.push({ start: s, change: null }); continue; }
            rows.push({ start: s, change: Math.round(real * (honest === 0 ? 1 : pick([0, 0, 0.1, 0.4, 1])) * 1e4) / 1e4 });
          }
          stats[id] = rows;
        }
      }
      const energy = core.batteryEnergy(stats as never, ids, capacities);
      corrections.push({ points, stats, ids, capacities, now: t + 60_000, span: core.batteryJumpSpan(points), phases: core.batteryPhases(points, t + 60_000, { energy }) });
    }
    const demoAt = Date.parse('2026-12-16T09:41:00.000Z');
    const counters = [[demoAt - 86_400_000, demoAt], [demoAt - 8 * 86_400_000 + 12_345, demoAt - 6 * 86_400_000]].map(([start, end]) =>
      ({ start, end, now: demoAt, out: core.demoBatteryStatistics(['x_in', 'x_out'], start!, end!, demoAt, 71, 5.12) }));
    if (before === undefined) delete process.env.TZ;
    else process.env.TZ = before;
    writeText(join(FIX, 'battery.json'), `{"now": [\n${now.map((c) => JSON.stringify(sortKeys(c))).join(',\n')}\n],\n"phases": [\n${phases.map((c) => JSON.stringify(sortKeys(c))).join(',\n')}\n],\n"corrections": [\n${corrections.map((c) => JSON.stringify(sortKeys(c))).join(',\n')}\n],\n"counters": ${JSON.stringify(counters)},\n"combined": ${JSON.stringify(combined)},\n"demo": ${JSON.stringify(demo)},\n"parse": ${JSON.stringify(parse)}}\n`);
  });

  it('golden: battery control', () => {
    // setting and steering the battery from its window (core batteryDetails.ts E5, batteryControl.ts E5b) over random
    // homes and drafts, and the window's derivation of what ✓ does (a copy of EnergyBatteryWindow.tsx, lines "const {
    // mode, chargeLimit, reserve } = controls" to "canSet", kept in step by hand)
    let seed = 53;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor((seed / 2147483648) * n);
    };
    const pick = <T,>(a: readonly T[]): T => a[r(a.length)]!;
    const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}) =>
      ({ entity_id, state, attributes, last_changed: FIXED_NOW, last_updated: FIXED_NOW, context: { id: 'c' } });
    type Ctl = ReturnType<Core['batteryControls']>;
    type Steer = ReturnType<Core['batterySteer']>;
    type Draft = Parameters<Core['batterySaveCalls']>[2];
    const win = (controls: Ctl, steer: Steer, draft: Draft, quickBusy: boolean) => {
      const { mode, chargeLimit, reserve } = controls;
      const modeSettable = !!mode && mode.options.length > 0;
      let modeRows: { raw: string; key: string | null }[] = [];
      if (mode) {
        modeRows = mode.options.length > 0 ? [...mode.options] : [];
        if (!modeRows.some((o) => o.raw === mode.raw)) modeRows.push({ raw: mode.raw, key: mode.key });
      }
      const shownMode = draft.mode ?? mode?.raw ?? '';
      const newMode = mode && draft.mode !== null && draft.mode !== mode.raw ? modeRows.find((o) => o.raw === draft.mode) ?? null : null;
      const shownKey = mode ? (newMode ? newMode.key : mode.key) : null;
      const steering = !!steer && (shownKey === 'manual' || !mode);
      const reachable = !!steer && steer.setpoint.value !== null;
      const controlNow = steer ? core.batteryControlNow(steer, core.batteryModeKey(controls)) : null;
      const shownControl = steer ? core.batteryControlShown(controls, steer, draft) : null;
      const controlChanged = draft.control !== null && controlNow !== null && !core.sameBatteryControl(draft.control, controlNow);
      const planCut =
        steering && reachable && !controlChanged && shownControl?.kind === 'plan' && !!steer?.plan && core.batteryPlanOutOfRange(shownControl.periods, steer.setpoint);
      const saveControl = !reachable ? null : controlChanged ? draft.control : planCut ? shownControl : null;
      const saveDraft = { ...draft, control: saveControl };
      const changed = core.batteryWrites(controls, draft).length > 0 || controlChanged;
      const calls = changed || saveControl !== null ? core.batterySaveCalls(controls, steer, saveDraft) : [];
      const savesSteering = steering && (saveControl !== null || newMode?.key === 'manual');
      const planProblem = savesSteering && shownControl?.kind === 'plan' ? core.batteryPlanProblem(shownControl.periods) : null;
      const steerWaits = !!steer && !reachable && (controlChanged || newMode?.key === 'manual');
      const blocked = !!planProblem || steerWaits || quickBusy;
      const canSet = modeSettable || !!chargeLimit?.range || !!reserve?.range || reachable;
      const planStillOn = !!steer?.plan?.on && !!mode && mode.key !== 'manual' && !newMode;
      const rivalsAuto = !!steer && steer.rivals.length > 0 && !!mode && shownKey !== 'manual';
      return { modeSettable, modeRows, shownMode, newMode, shownKey, steering, reachable, controlNow, shownControl, controlChanged,
        planCut, saveDraft, changed, calls, planProblem, steerWaits, blocked, canSet, planStillOn, rivalsAuto };
    };
    const SP = 'number.b_sp';
    const days = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
    const hhmm = (m: number) => `${String(Math.floor(m / 60) % 24).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}`;
    const randomSlots = () => {
      // a day in parts, mostly well formed
      const cuts = [0, ...Array.from({ length: r(4) }, () => 15 * r(96)).sort((a, b) => a - b), 1440].filter((v, i, a) => i === 0 || v !== a[i - 1]);
      const timeslots: unknown[] = [];
      const actions: unknown[] = [];
      for (let i = 0; i + 1 < cuts.length; i++) {
        const value = r(30) ? pick([0, 0, 300, -500, 800, 1000, -2.5, 2.5, '200', ' -350 ', 0.4, -0.4]) : 'x';
        timeslots.push(r(25) ? `${hhmm(cuts[i]!)} - ${hhmm(cuts[i + 1]!)}` : pick(['06:00-07:00', '24:00 - 01:00', 7, '6:00:00 - 07:30']));
        actions.push(r(20) ? (r(2) ? { service: 'number.set_value', data: { value } } : { service: 'number.set_value', data: null, service_data: { value } })
          : pick([{ service: 'switch.turn_on' }, null, [1], { service: 'number.set_value', data: [] }]));
      }
      if (!r(15) && timeslots.length > 1) timeslots.pop();
      return { timeslots, actions };
    };
    const randomPeriods = () => {
      const n = r(5);
      const out: { from: string; to: string; setpoint: number }[] = [];
      for (let i = 0; i < n; i++) {
        const a = 15 * r(96), b = Math.min(1440, a + 15 * (1 + r(24)));
        out.push({ from: hhmm(a), to: b === 1440 ? '24:00' : hhmm(b), setpoint: pick([300, -500, 1200, -2000, -2.5, 2.5, 0.4, 800, -800]) });
      }
      if (n === 1 && !r(4)) return [{ from: '00:00', to: '24:00', setpoint: 400 }];
      return out;
    };
    const homes: unknown[] = [];
    for (let k = 0; k < 160; k++) {
      const entities: Record<string, unknown> = {};
      const regs: Record<string, unknown>[] = [];
      const platform = r(8) ? 'aecc_battery' : 'other';
      const device = r(10) ? 'dev' : null;
      regs.push({ entity_id: 'sensor.b_soc', device_id: device, platform, unique_id: 'x_soc' });
      regs.push({ entity_id: 'sensor.b_power', device_id: r(3) ? device : 'dev', platform, unique_id: 'x_power' });
      const reg = (entity_id: string, unique_id: string) => {
        if (!r(12)) return;
        regs.push({ entity_id, device_id: r(15) ? 'dev' : 'other', platform: r(15) ? platform : 'x', unique_id, ...(r(20) ? {} : { disabled_by: 'user' }) });
      };
      reg('number.b_max', 'x_max_soc');
      reg('number.b_min', 'x_min_soc');
      reg('select.b_mode', 'x_work_mode');
      reg(SP, 'x_signed_power_setpoint');
      if (!r(3)) reg('number.b_old', 'x_power_setpoint');
      if (!r(20)) reg('number.b_max2', 'y_max_soc');
      const ranges = [{ min: 50, max: 100, step: 5 }, { min: 0, max: 100, step: 1 }, { min: 60, max: 100 }, { min: '50', max: 100 }, { min: 100, max: 50 },
        {}, { min: 0, max: 100, step: 0.1 }, { min: 0, max: 100, step: null }, { min: 5, max: 50, step: 5 }, { min: 0, max: 30, step: 7 }];
      entities['number.b_max'] = ent('number.b_max', pick(['98', '100', '90', '80', 'unavailable', '0', '85.5', ' 95 ', 'abc', '', '1e2', '0x5A']), pick(ranges));
      entities['number.b_min'] = ent('number.b_min', pick(['10', '0', '20', '12', '95', 'x', '5.5', '30', 'unknown']), pick(ranges));
      entities['number.b_max2'] = ent('number.b_max2', '90', { min: 0, max: 100, step: 1 });
      const both = ['Self-Consumption (AI)', 'Custom / Manual'];
      const options = pick<unknown>([both, both, [...both, 'Time of Use'], [], 'x', [1, 'Custom / Manual', ''], ['Custom / Manual']]);
      if (r(10)) entities['select.b_mode'] = ent('select.b_mode', pick(['Self-Consumption (AI)', 'Custom / Manual', 'Custom / Manual', 'Time of Use', 'unavailable', '']), { options });
      if (r(10)) {
        entities[SP] = ent(SP, pick(['0', '200', '-350', 'unavailable', '2.5', '-2.5', '799.6', 'x', '0', '-0.3']),
          pick([{ min: -800, max: 800, step: 1 }, { min: -800, max: 800, step: 1 }, { min: 0, max: 800 }, { min: -800, max: 0 }, { min: 0, max: 0.5 }, {},
            { min: -1200.7, max: 1000.4 }, { min: '-800', max: 800 }]));
      }
      const nSched = pick([0, 0, 1, 1, 2, 3]);
      for (let s = 0; s < nSched; s++) {
        const id = pick(['switch.schedule_batterie', 'switch.schedule_batterie_2', 'switch.schedule_pool', 'switch.schedulex', 'switch.schedule_a']);
        const { timeslots, actions } = randomSlots();
        entities[id] = ent(id, pick(['on', 'on', 'on', 'off', 'triggered', 'unavailable', 'completed']), {
          tags: pick<unknown>([['hapulse-batterie'], ['hapulse-batterie'], [], ['x', 'hapulse-batterie'], 'hapulse-batterie']),
          weekdays: pick<unknown>([['daily'], ['daily'], ['daily'], ['daily'], days, ['mon'], 'daily', [...days.slice(1), 'mon']]),
          entities: pick<unknown>([[SP], [SP], [SP], [SP], [SP], [SP, 'x'], ['number.other'], []]),
          timeslots, actions,
          ...(r(4) ? { current_slot: pick<unknown>([0, 0, 0, 0, 1, 1, 2, '1', 1.5, -1, 99, null]) } : {}),
          friendly_name: pick(['Batterie', 'Pool', '']),
        });
      }
      const registries = { areas: [], devices: [], entities: regs };
      const soc = r(15) ? ['sensor.b_soc'] : ['sensor.b_soc', 'sensor.c_soc'];
      const power = pick([['sensor.b_power'], [], ['sensor.b_power', 'x']]);
      const ids = core.findBatteryDetails(registries as never, soc, power);
      const controls = core.batteryControls(ids, entities as never);
      const steer = core.batterySteer(ids?.setpoint ?? null, entities as never);
      const modeKey = core.batteryModeKey(controls);
      const drafts: unknown[] = [];
      for (let d = 0; d < 4; d++) {
        const optionsNow = controls.mode?.options.map((o) => o.raw) ?? [];
        const slider = (c: typeof controls.chargeLimit) => (c?.range ? core.batterySlider('chargeLimit', c.range, c.value, null)?.stops ?? [] : []);
        const draft = {
          mode: pick([null, null, ...optionsNow, 'Weird', controls.mode?.raw ?? null]),
          chargeLimit: pick([null, null, controls.chargeLimit?.value ?? null, ...slider(controls.chargeLimit).slice(0, 3), 70]),
          reserve: pick([null, null, controls.reserve?.value ?? null, 5, 15, 95]),
          control: pick<Draft['control']>([null, null, { kind: 'command', command: { kind: 'idle', watts: 0 } },
            { kind: 'command', command: { kind: 'charge', watts: 200 } }, { kind: 'command', command: { kind: 'discharge', watts: 350 } },
            { kind: 'command', command: { kind: 'discharge', watts: 2000 } }, { kind: 'command', command: { kind: 'charge', watts: 2.5 } },
            { kind: 'plan', periods: randomPeriods() }, { kind: 'plan', periods: [] }, ...(steer?.plan ? [{ kind: 'plan' as const, periods: steer.plan.periods }] : [])]),
        };
        const saved = core.batterySaved(controls, steer, draft);
        drafts.push({ draft, quickBusy: !r(10), writes: core.batteryWrites(controls, draft), calls: core.batterySaveCalls(controls, steer, draft), saved,
          recheck: core.batteryRecheck(controls, steer, saved), window: win(controls, steer, draft, false) });
        (drafts[drafts.length - 1] as { windowBusy: unknown }).windowBusy = win(controls, steer, draft, true).blocked;
      }
      const sliders: unknown[] = [];
      for (const knob of ['chargeLimit', 'reserve'] as const) {
        const c = controls[knob];
        if (!c?.range) continue;
        for (const other of [null, 20, 50, 90, 100, 0]) sliders.push({ knob, range: c.range, keep: c.value, other, slider: core.batterySlider(knob, c.range, c.value, other) });
      }
      homes.push({ entities, registry: regs, soc, power, ids, controls, steer, modeKey, drafts, sliders,
        mismatch: [core.batteryPlanMismatch(steer, 'manual'), core.batteryPlanMismatch(steer, modeKey)] });
    }
    // the app's own paths, fixed: it never sets a control in this step, so ✓ writes steering only through a new mode
    // (the shown control goes with it) or a plan beyond the setpoint's range; each home with a plan off, on, foreign,
    // too strong, or none, in both modes
    const AUTO = 'Self-Consumption (AI)', MANUAL = 'Custom / Manual';
    const fixedPlan = (state: string, weekdays: string[], value: number) => ({
      'switch.schedule_batterie': ent('switch.schedule_batterie', state, {
        tags: ['hapulse-batterie'], weekdays, entities: [SP], timeslots: ['00:00 - 18:00', '18:00 - 22:00', '22:00 - 24:00'],
        actions: [{ service: 'number.set_value', data: { value: 0 } }, { service: 'number.set_value', data: { value } },
          { service: 'number.set_value', data: { value: 0 } }],
        current_slot: 0, friendly_name: 'Batterie',
      }),
    });
    const fixedHomes: [string, string, Record<string, unknown>][] = [
      [AUTO, '0', fixedPlan('off', ['daily'], -500)],
      [AUTO, '0', fixedPlan('on', ['daily'], -500)],
      [AUTO, '0', fixedPlan('on', ['mon'], -500)],
      [MANUAL, '0', fixedPlan('on', ['daily'], -1200)],
      [MANUAL, '-500', fixedPlan('on', ['daily'], -500)],
      [AUTO, '0', {}],
      [MANUAL, '200', {}],
      [MANUAL, 'unavailable', {}],
    ];
    for (const [modeNow, setpointNow, plan] of fixedHomes) {
      const regs = [['sensor.b_soc', 'x_soc'], ['sensor.b_power', 'x_power'], ['number.b_max', 'x_max_soc'], ['number.b_min', 'x_min_soc'],
        ['select.b_mode', 'x_work_mode'], [SP, 'x_signed_power_setpoint']].map(([entity_id, unique_id]) => ({ entity_id, device_id: 'dev', platform: 'aecc_battery', unique_id }));
      const entities: Record<string, unknown> = {
        'number.b_max': ent('number.b_max', '98', { min: 50, max: 100, step: 5 }),
        'number.b_min': ent('number.b_min', '10', { min: 5, max: 50, step: 5 }),
        'select.b_mode': ent('select.b_mode', modeNow, { options: [AUTO, MANUAL] }),
        [SP]: ent(SP, setpointNow, { min: -800, max: 800, step: 1 }),
        ...plan,
      };
      const ids = core.findBatteryDetails({ areas: [], devices: [], entities: regs } as never, ['sensor.b_soc'], ['sensor.b_power']);
      const controls = core.batteryControls(ids, entities as never);
      const steer = core.batterySteer(ids?.setpoint ?? null, entities as never);
      const drafts = [{}, { mode: MANUAL }, { mode: AUTO }, { reserve: 20 }, { chargeLimit: 90, mode: MANUAL }, { mode: modeNow, reserve: 10 }]
        .map((d) => ({ mode: null, chargeLimit: null, reserve: null, control: null, ...d }) as Draft)
        .map((draft) => {
          const saved = core.batterySaved(controls, steer, draft);
          return { draft, writes: core.batteryWrites(controls, draft), calls: core.batterySaveCalls(controls, steer, draft), saved,
            recheck: core.batteryRecheck(controls, steer, saved), window: win(controls, steer, draft, false), windowBusy: win(controls, steer, draft, true).blocked };
        });
      homes.push({ entities, registry: regs, soc: ['sensor.b_soc'], power: ['sensor.b_power'], ids, controls, steer, modeKey: core.batteryModeKey(controls),
        drafts, sliders: [], mismatch: [core.batteryPlanMismatch(steer, 'manual'), core.batteryPlanMismatch(steer, core.batteryModeKey(controls))] });
    }
    // plans on their own: timeslots, what runs at a minute, problems, the range
    const plans: unknown[] = [];
    for (let k = 0; k < 200; k++) {
      const periods = randomPeriods();
      const minute = r(1440);
      const sp = { entityId: SP, value: 0, maxCharge: pick([800, 1000, 0]), maxDischarge: pick([800, 300, 0]) };
      plans.push({ periods, minute, sp, timeslots: core.batteryPlanTimeslots(periods, SP), at: periods.length ? core.batteryPlanAt(periods, minute) : null,
        problem: core.batteryPlanProblem(periods), outOfRange: core.batteryPlanOutOfRange(periods, sp),
        clamp: periods.map((p) => core.clampBatterySetpoint(p.setpoint, sp)), add: core.addBatteryPeriod(periods, -350) });
    }
    const power = [0, 30, 49, 50, 230, 800, 1000.4, 1200, -5].map((most) => ({ most, keep: pick([null, 230, 75, 0, 5000]), stops: [] as number[], start: 0 }))
      .map((p) => ({ ...p, stops: core.batteryPowerStops(p.most, p.keep), start: core.batteryStartPower(p.most) }));
    const commands = [0, 0.4, 0.5, -0.5, 2.5, -2.5, 200.4, -350.6, NaN].map((v) => ({ setpoint: Number.isNaN(v) ? null : v, command: core.batteryCommandOf(v) }));
    writeText(join(FIX, 'battery-control.json'), `{"homes": [\n${homes.map((c) => JSON.stringify(sortKeys(c))).join(',\n')}\n],\n"plans": ${JSON.stringify(plans)},\n"power": ${JSON.stringify(power)},\n"commands": ${JSON.stringify(commands)}}\n`);
  });

  it('golden: energy card of the overview', () => {
    // core glasEnergy.ts with energy.ts over random energy settings and statistics, in several time zones (clock change
    // on the day, half-hour zones, a zone whose clock change is at midnight); the zone is set for this test only
    // the high bits: the low ones of this generator repeat after a few steps
    let seed = 23;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor((seed / 2147483648) * n);
    };
    const pick = <T,>(a: readonly T[]): T => a[r(a.length)]!;
    const zones = ['Europe/Berlin', 'America/New_York', 'UTC', 'Asia/Kolkata', 'America/Santiago', 'Australia/Lord_Howe'];
    // Berlin around its clock changes (29 March, 25 October), New York around its own (8 March, 1 November): each with
    // every period first, then random ones
    const fixed: [string, string][] = [
      ...['2026-03-29T10:20:00Z', '2026-03-29T22:30:00Z', '2026-03-30T00:30:00Z', '2026-10-25T14:05:00Z', '2026-10-25T22:59:00Z',
        '2026-10-26T08:00:00Z', '2026-04-27T12:00:00Z', '2026-06-15T09:41:00Z', '2026-12-31T23:30:00Z'].map((t) => ['Europe/Berlin', t] as [string, string]),
      ...['2026-03-08T15:00:00Z', '2026-11-01T16:59:00Z', '2026-11-02T04:30:00Z'].map((t) => ['America/New_York', t] as [string, string]),
    ];
    const before = process.env.TZ;
    const cases: unknown[] = [];
    const battery: unknown[] = [];
    try {
      for (let k = 0; k < 150; k++) {
        const set = k < fixed.length * 3 ? fixed[k % fixed.length]! : null;
        const zone = set?.[0] ?? zones[k % zones.length]!;
        process.env.TZ = zone;
        const now = new Date(set ? set[1] : Date.UTC(2026, r(12), 1 + r(28), r(24), r(60)));
        const period = set ? (['day', 'week', 'month'] as const)[Math.floor(k / fixed.length)]! : pick(['day', 'week', 'month'] as const);
        // settings: the old lists, the flat grid format, or none of a kind; solar and batteries optional
        const id = (n: string) => `sensor.${n}_${r(3)}`;
        const sources: Record<string, unknown>[] = [];
        const grids = r(3);
        for (let g = 0; g < grids; g++) {
          const from = id('grid_in'), to = id('grid_out');
          if (r(2)) sources.push({ type: 'grid', flow_from: r(4) ? [{ stat_energy_from: from }, ...(r(3) ? [] : [{ stat_energy_from: id('grid_in2') }])] : [],
            flow_to: r(3) ? [{ stat_energy_to: to }] : [], cost_adjustment_day: 0 });
          else sources.push({ type: 'grid', stat_energy_from: from, stat_energy_to: r(3) ? to : null, stat_rate: 'sensor.grid_power' });
        }
        if (r(3)) sources.push({ type: 'solar', stat_energy_from: id('solar'), config_entry_solar_forecast: null });
        if (r(2)) sources.push({ type: 'battery', stat_energy_from: id('bat_out'), stat_energy_to: id('bat_in') });
        if (r(4) === 0) sources.push({ type: 'gas', stat_energy_from: 'sensor.gas' });
        const prefs = { energy_sources: sources, device_consumption: r(4) ? [] : [{ stat_consumption: 'sensor.device' }] };
        const ids = core.energyStatisticIds(prefs as never).filter((i) => i !== 'sensor.gas' && i !== 'sensor.device');
        const win = core.glasEnergyWindow(period, now);
        const cmp = core.glasEnergyCompare(win, now);
        const rows = (from: number, to: number) => {
          const out: Record<string, { start: number; end: number; change: number | null }[]> = {};
          for (const i of ids) {
            if (r(9) === 0) continue; // a statistic without rows
            const list: { start: number; end: number; change: number | null }[] = [];
            const step = win.bucket === 'hour' ? 3600_000 : 0;
            for (let t = from; t < to; ) {
              const d = new Date(t);
              const next = step ? t + step : new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1).getTime();
              // what leaves the home (export, charging) mostly smaller than what comes in, so most homes use something
              const most = /grid_out|bat_in/.test(i) ? 700 : 2500;
              if (r(8)) list.push({ start: t + (r(15) === 0 ? 1800_000 : 0), end: next, change: r(20) === 0 ? null : r(25) === 0 ? -(r(300) / 1000) : r(most) / 1000 });
              t = next;
            }
            out[i] = list;
          }
          return out;
        };
        const stats = rows(win.bounds[0]!, now.getTime());
        const previous = cmp.previous.end > cmp.previous.start ? rows(cmp.previous.start, cmp.previous.end) : null;
        const dash = core.computeEnergyDashboard(prefs as never, stats);
        const change = previous
          ? core.energyChange(core.computeEnergyDashboard(prefs as never, core.trimStatistics(stats, cmp.current.end)).homeConsumption,
            core.computeEnergyDashboard(prefs as never, core.trimStatistics(previous, cmp.previous.end)).homeConsumption)
          : null;
        const bars = core.glasEnergyBars(win, dash.series, now);
        cases.push({
          zone, now: now.getTime(), period, prefs, stats, previous, bounds: win.bounds, compare: cmp,
          configured: core.isEnergyConfigured(prefs as never), home: dash.homeConsumption, produced: dash.solarProduced,
          hasGrid: dash.hasGrid, hasSolar: dash.hasSolar, hasBattery: dash.hasBattery, change, bars,
          axisStep: core.energyAxis(Math.max(0, ...bars.map((b) => b.total))).step, average: core.energyAverage(bars),
        });
      }
    } finally {
      if (before === undefined) delete process.env.TZ;
      else process.env.TZ = before;
    }
    expect(new Date(2026, 5, 15).getTimezoneOffset()).toBe(0);
    // the battery line now: useBatteryNow's chain over random batteries, their sensors and the registry
    for (let k = 0; k < 250; k++) {
      const n = pick([0, 1, 1, 1, 2]);
      const entities: Record<string, unknown> = {};
      const regs: Record<string, unknown>[] = [];
      const sources: Record<string, unknown>[] = [];
      const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}) => {
        entities[entity_id] = { entity_id, state, attributes, last_changed: FIXED_NOW, last_updated: FIXED_NOW, context: { id: 'c' } };
      };
      for (let b = 0; b < n; b++) {
        const soc = `sensor.bat${b}_soc`, power = `sensor.bat${b}_power`;
        sources.push({ type: 'battery', stat_energy_from: `sensor.bat${b}_out`, stat_energy_to: `sensor.bat${b}_in`,
          ...(r(6) ? { stat_soc: soc } : {}), ...(r(4) ? { stat_rate: power } : {}), ...(r(3) ? { capacity: pick([5.12, 10, 2.5, 0]) } : {}) });
        if (r(8)) ent(soc, pick(['71', '99.6', '100', '10.4', '11', '12', '5', 'unavailable', '97', '98', '42.5abc']));
        if (r(6)) ent(power, pick(['-1200', '0', '30', '-49', '50', '2.1', '-0.3', 'unknown', '800']), r(2) ? { unit_of_measurement: pick(['W', 'kW', 'Wh']) } : {});
        const device = r(5) ? `dev${b}` : null;
        const platform = r(5) ? 'aecc_battery' : 'other';
        if (r(5)) regs.push({ entity_id: soc, device_id: device, platform, unique_id: `b${b}_soc` });
        if (r(3)) regs.push({ entity_id: power, device_id: r(2) ? device : 'devX', platform, unique_id: `b${b}_power` });
        const max = `number.bat${b}_max`, min = `number.bat${b}_min`;
        if (r(4)) { regs.push({ entity_id: max, device_id: device, platform, unique_id: `b${b}_max_soc`, disabled_by: r(8) ? null : 'user' }); ent(max, pick(['98', '100', '0', '120', 'unavailable', '90'])); }
        if (r(4)) { regs.push({ entity_id: min, device_id: device, platform, unique_id: `b${b}_min_soc` }); ent(min, pick(['10', '0', '99', '12', 'x'])); }
        if (r(10) === 0) regs.push({ entity_id: `number.bat${b}_max2`, device_id: device, platform, unique_id: `x_max_soc` });
      }
      const prefs = { energy_sources: sources, device_consumption: [] };
      const ids = core.energyBatteryIds(prefs as never);
      let out: unknown = null;
      if (ids && !ids.soc.some((i) => !entities[i])) {
        const map = entities as never as Record<string, { state: string }>;
        const socs = ids.soc.map((i) => { const v = parseFloat(map[i]?.state ?? ''); return Number.isFinite(v) ? v : null; });
        const soc = core.combinedSoc(socs, ids.capacities);
        const powers = ids.power.map((i) => core.powerWatts(entities as never, i));
        const power = powers.length > 0 && powers.every((p) => p !== null) ? (powers as number[]).reduce((a, b) => a + b, 0) : null;
        const capacity = ids.capacities ? ids.capacities.reduce((a, b) => a + b, 0) : null;
        const details = core.batteryDetails(core.findBatteryDetails({ areas: [], devices: [], entities: regs } as never, ids.soc, ids.power), entities as never);
        const status = soc === null ? null : core.batteryStatus(soc, power, capacity, new Date(FIXED_NOW), { full: details.chargeLimit, reserve: details.reserve });
        const showState = !!status && (power !== null || status.state === 'full' || status.state === 'reserve');
        out = { soc, state: showState ? status!.state : null };
      }
      battery.push({ prefs, entities, registry: regs, now: out });
    }
    // the demo's made-up statistics (Berlin): hours across a clock change, days, a running bucket
    process.env.TZ = 'Europe/Berlin';
    const demoIds = ['sensor.demo_grid_consumption', 'sensor.demo_grid_return', 'sensor.demo_solar_production', 'sensor.demo_battery_in', 'sensor.demo_battery_out', 'sensor.demo_water'];
    const demo = [['hour', '2026-10-24T22:00:00.000Z', '2026-10-25T23:00:00.000Z'], ['day', '2026-11-17T23:00:00.000Z', '2026-12-16T10:41:00.000Z'],
      ['hour', '2026-12-15T23:00:00.000Z', '2026-12-16T10:41:00.000Z'], ['day', '2026-03-22T23:00:00.000Z', '2026-04-01T09:00:00.000Z']]
      .map(([bucket, start, end]) => ({ bucket, start, end, stats: core.demoEnergyStatistics(demoIds, bucket as never, start!, end!) }));
    if (before === undefined) delete process.env.TZ;
    else process.env.TZ = before;
    // one case per line: the statistics would make a pretty-printed file of many thousand lines
    writeText(join(FIX, 'energy.json'), `{"cases": [\n${cases.map((c) => JSON.stringify(sortKeys(c))).join(',\n')}\n],\n"battery": [\n${battery.map((c) => JSON.stringify(sortKeys(c))).join(',\n')}\n],\n"demo": ${JSON.stringify(demo)}}\n`);
  });

  it('golden: energy page', () => {
    // core energy.ts (settings, statistics ids, the dashboard with prices, gas, water, devices) and energyFlow.ts (the
    // page's windows, comparison, flows per bucket, shares) over random settings and statistics in several time zones;
    // the comparison's load as useEnergyCompare does it. The zone is set for this test only.
    let seed = 41;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor((seed / 2147483648) * n);
    };
    const pick = <T,>(a: readonly T[]): T => a[r(a.length)]!;
    const zones = ['Europe/Berlin', 'America/New_York', 'UTC', 'Asia/Kolkata', 'America/Santiago', 'Australia/Lord_Howe'];
    const periods = ['today', 'week', 'month', 'year'] as const;
    // clock changes, month and year ends, a leap day, the first 90 s of a period
    const fixed: [string, string][] = [
      ...['2026-03-29T10:20:00Z', '2026-03-29T00:30:00Z', '2026-10-25T14:05:00Z', '2026-10-25T00:30:00Z', '2026-12-31T23:30:00Z',
        '2026-03-31T21:59:00Z', '2026-01-01T00:00:30Z', '2026-12-31T23:01:00Z', '2028-02-29T13:00:00Z', '2028-03-29T12:00:00Z',
        '2026-05-31T22:00:45Z', '2026-06-15T09:41:00Z'].map((t) => ['Europe/Berlin', t] as [string, string]),
      ...['2026-03-08T15:00:00Z', '2026-11-01T16:59:00Z', '2026-03-31T12:00:00Z'].map((t) => ['America/New_York', t] as [string, string]),
      ...['2026-09-06T05:00:00Z', '2026-04-05T04:00:00Z'].map((t) => ['America/Santiago', t] as [string, string]),
      ...['2026-10-04T03:00:00Z', '2026-04-05T01:00:00Z'].map((t) => ['Australia/Lord_Howe', t] as [string, string]),
    ];
    const ms = (iso: string) => new Date(iso).getTime();
    const before = process.env.TZ;
    const cases: unknown[] = [];
    const ent = (entities: Record<string, unknown>, entity_id: string, state: string, attributes: Record<string, unknown>) => {
      entities[entity_id] = { entity_id, state, attributes, last_changed: FIXED_NOW, last_updated: FIXED_NOW, context: { id: 'c' } };
    };
    try {
      for (let k = 0; k < 260; k++) {
        const set = k < fixed.length * 4 ? fixed[k % fixed.length]! : null;
        const zone = set?.[0] ?? zones[k % zones.length]!;
        process.env.TZ = zone;
        const now = new Date(set ? set[1] : Date.UTC(2026 + r(3), r(12), 1 + r(28), r(24), r(60), r(4) ? 0 : r(120)));
        const period = set ? periods[Math.floor(k / fixed.length)]! : pick(periods);
        const id = (n: string) => `sensor.${n}_${r(3)}`;
        const entities: Record<string, unknown> = {};
        const price = () => (r(3) ? { number_energy_price: pick([0.32, 0, 0.081, 1]) } : r(2) ? { entity_energy_price: 'sensor.price' } : {});
        const sources: Record<string, unknown>[] = [];
        for (let g = r(3); g > 0; g--) {
          const from = id('grid_in'), to = id('grid_out');
          if (r(2)) {
            sources.push({ type: 'grid', cost_adjustment_day: 0,
              flow_from: r(5) ? [{ stat_energy_from: from, ...(r(4) ? {} : { stat_cost: id('cost') }), ...price() },
                ...(r(3) ? [] : [{ stat_energy_from: r(6) ? id('grid_in2') : '', ...price() }])] : [],
              flow_to: r(3) ? [{ stat_energy_to: to, ...(r(4) ? {} : { stat_compensation: id('comp') }), ...price() }] : [] });
          } else {
            sources.push({ type: 'grid', stat_energy_from: r(8) ? from : '', stat_energy_to: r(3) ? to : null, ...(r(4) ? {} : { stat_cost: id('cost') }),
              ...(r(5) ? {} : { stat_compensation: id('comp') }), ...price(),
              ...(r(2) ? { number_energy_price_export: pick([0.08, 0, 0.1]) } : r(2) ? { entity_energy_price_export: 'sensor.price_export' } : {}) });
          }
        }
        if (r(3)) sources.push({ type: 'solar', stat_energy_from: id('solar'), config_entry_solar_forecast: null });
        if (r(2)) sources.push({ type: 'battery', stat_energy_from: id('bat_out'), stat_energy_to: id('bat_in') });
        if (r(3) === 0) sources.push({ type: 'gas', stat_energy_from: 'sensor.gas', ...(r(3) ? {} : { stat_cost: 'sensor.gas_cost' }),
          ...(r(2) ? { unit_of_measurement: pick(['m³', 'kWh', 'Wh', 'ft³', '']) } : {}) });
        for (let w = r(4) === 0 ? 2 : r(3) === 0 ? 1 : 0; w > 0; w--) sources.push({ type: 'water', stat_energy_from: `sensor.water_${w}`, ...price() });
        if (r(10) === 0) sources.push({ type: 'wind', stat_energy_from: 'sensor.wind' });
        const devices = Array.from({ length: pick([0, 0, 1, 3, 5]) }, (_, i) => {
          const sid = pick(['sensor.dev_a', 'sensor.dev_b', 'sensor.dev_c_d', 'switch.plug', 'nodot', 'sensor.']) + (i % 2 ? '' : `_${i}`);
          return { stat_consumption: sid, ...(r(2) ? { name: pick(['Spüler', '  ', '', '\u00a0', 'Oven']) } : {}) };
        });
        const prefs = { energy_sources: sources, device_consumption: devices, ...(r(3) ? {} : { device_consumption_water: [{ stat_consumption: 'sensor.water_dev' }] }) };
        // the entities the dashboard reads: prices, units, names
        if (r(3)) ent(entities, 'sensor.price', pick(['0.30', '0.25 €', 'unknown', ' 1.5', 'Infinity', '1e-1']), {});
        if (r(3)) ent(entities, 'sensor.price_export', pick(['0.07', 'x']), {});
        if (r(2)) ent(entities, 'sensor.gas', '0', r(2) ? { unit_of_measurement: pick(['m³', 'kWh', 'MJ', '']) } : {});
        if (r(2)) ent(entities, 'sensor.water_1', '0', r(2) ? { unit_of_measurement: pick(['L', 'm³', 'gal']) } : {});
        for (const d of devices) if (r(2)) ent(entities, d.stat_consumption, '0', r(2) ? { friendly_name: pick(['Kühlschrank', '', 'Herd']) } : {});
        const ids = core.energyStatisticIds(prefs as never);
        const win = core.energyPageWindow(period, now);
        const bucketMs = win.bucket === 'hour' ? 3600_000 : 0;
        // statistics from the period's start to now, rows per bucket as Home Assistant forms them (some missing, some odd)
        const rows = (from: number, to: number, bucket: string) => {
          const out: Record<string, { start: number; end: number; change: number | null }[]> = {};
          for (const i of ids) {
            if (r(9) === 0) continue;
            const list: { start: number; end: number; change: number | null }[] = [];
            for (let t = from; t < to; ) {
              const d = new Date(t);
              const next = bucket === 'hour' ? t + 3600_000 : bucket === 'day' ? new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1).getTime()
                : new Date(d.getFullYear(), d.getMonth() + 1, 1).getTime();
              const most = /grid_out|bat_in/.test(i) ? 700 : 2500;
              const scale = bucket === 'hour' ? 1 : bucket === 'day' ? 10 : 100;
              if (r(8)) list.push({ start: t + (r(20) === 0 ? 1800_000 : 0) - (r(25) === 0 ? 86_400_000 * 40 : 0), end: next,
                change: r(20) === 0 ? null : r(25) === 0 ? -(r(300) / 1000) : (r(most) * scale) / 1000 });
              t = next;
            }
            out[i] = list;
          }
          return out;
        };
        void bucketMs;
        const stats = rows(win.bounds[0]!, now.getTime(), win.bucket);
        const dash = core.computeEnergyDashboard(prefs as never, stats, entities as never);
        const bars = core.energyOriginBars(win, dash.series, now);
        // the comparison's load (useEnergyCompare `load`)
        let load: unknown = null;
        const lagged = new Date(now.getTime() - 90_000);
        if (core.isEnergyConfigured(prefs as never) && lagged.getTime() >= core.energyPageWindow(period, now).bounds[0]!) {
          const { current, previous } = core.energyPageCompare(period, lagged);
          const mid = (t: number) => { const d = new Date(t); return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime(); };
          const cur = period === 'year' ? { start: current.start, end: mid(current.end) } : current;
          const prev = period === 'year' ? { start: previous.start, end: mid(previous.end) } : previous;
          if (cur.end > cur.start && prev.end > prev.start) load = { current: cur, previous: prev, bucket: period === 'year' ? 'day' : 'hour' };
        }
        const elec = { energy_sources: sources.filter((s) => s.type === 'grid' || s.type === 'solar' || s.type === 'battery'), device_consumption: [] };
        const values = Array.from({ length: 3 }, () => (r(5) === 0 ? 0 : r(4) === 0 ? -1 : r(1000) / 7));
        cases.push({
          zone, now: now.getTime(), period, prefs, entities, stats,
          configured: core.isEnergyConfigured(prefs as never), ids, electricityIds: core.energyStatisticIds(elec as never),
          dashboard: dash, bounds: win.bounds, bucket: win.bucket, compare: core.energyPageCompare(period, now), load,
          bars, shares: core.energyShares(bars), percentsOf: values, percents: core.sharePercents(values),
        });
      }
    } finally {
      if (before === undefined) delete process.env.TZ;
      else process.env.TZ = before;
    }
    // the demo's months (Berlin): this year so far, a year end
    process.env.TZ = 'Europe/Berlin';
    const demoIds = ['sensor.demo_grid_consumption', 'sensor.demo_solar_production', 'sensor.demo_water', 'sensor.demo_dev_ev'];
    const demo = [['month', '2025-12-31T23:00:00.000Z', '2026-12-16T10:41:00.000Z'], ['month', '2026-02-28T23:00:00.000Z', '2026-04-02T09:00:00.000Z']]
      .map(([bucket, start, end]) => ({ bucket, start, end, stats: core.demoEnergyStatistics(demoIds, bucket as never, start!, end!) }));
    if (before === undefined) delete process.env.TZ;
    else process.env.TZ = before;
    void ms;
    writeText(join(FIX, 'energyPage.json'), `{"cases": [\n${cases.map((c) => JSON.stringify(sortKeys(c))).join(',\n')}\n],\n"demo": ${JSON.stringify(demo)}}\n`);
  });

  it('golden: pool', async () => {
    // the pool page: core's rules, and the cards themselves rendered over random homes. The steppers are caught as they
    // are drawn and pressed, so what each button writes is what the web writes.
    const de = JSON.parse(readFileSync(join(CORE, 'locales/de.json'), 'utf8')) as Record<string, string>;
    const before = process.env.TZ;
    const zones = ['Europe/Berlin', 'America/New_York', 'UTC', 'America/Santiago'];
    let seed = 97;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n;
    };
    const pick = <T,>(a: readonly T[]): T => a[r(a.length)]!;
    type Call = { domain: string; service: string; data?: unknown; target?: unknown };
    type Stepper = { label: string; stepText: string; value: number; text: (v: number) => string; next: (from: number, dir: 1 | -1) => number | null; send: (v: number) => unknown };
    let calls: Call[] = [];
    let steppers: Stepper[] = [];
    let map: Record<string, unknown> = {};
    let failing: string | null = null;
    vi.doMock('../../../dashboard/src/ha/service', () => ({
      callService: async (domain: string, service: string, data?: unknown, target?: unknown) => {
        calls.push({ domain, service, ...(data ? { data } : {}), ...(target ? { target } : {}) });
        if (failing === `${domain}.${service}`) throw new Error('refused');
      },
    }));
    vi.doMock('../../../dashboard/src/ha/hooks', () => ({ useEntity: (id: string) => map[id] }));
    vi.doMock('../../../dashboard/src/i18n/useT', () => ({
      useT: () => (key: string, vars?: Record<string, string | number>) => core.translate(de, de, 'de', key, vars),
      useLocale: () => 'de',
    }));
    vi.doMock('../../../dashboard/src/components/pool/PoolStepper', () => ({ PoolStepper: (p: Stepper) => { steppers.push(p); return null; } }));
    const { createElement } = await import('react');
    const { renderToStaticMarkup } = await import('react-dom/server');
    const plan = await import('../../../dashboard/src/components/pool/poolPlan');
    const format = await import('../../../dashboard/src/components/pool/poolFormat');
    const { formatCountdown } = await import('../../../dashboard/src/components/pool/usePoolTimer');
    const { POOL_ENTITIES: P, poolModeTone } = await import('../../../dashboard/src/components/pool/poolConfig');
    const { poolDayLength, poolTimesChanged } = await import('../../../dashboard/src/components/pool/PoolTimesPage');
    const service = await import('../../../dashboard/src/ha/pool');
    const cards = {
      hero: (await import('../../../dashboard/src/components/pool/PumpPanel')).PumpPanel,
      target: (await import('../../../dashboard/src/components/pool/PoolTargetCard')).PoolTargetCard,
      battery: (await import('../../../dashboard/src/components/pool/PoolBatteryCard')).PoolBatteryCard,
      schedule: (await import('../../../dashboard/src/components/pool/ScheduleCard')).ScheduleCard,
      manual: (await import('../../../dashboard/src/components/pool/ManualTimerCard')).ManualTimerCard,
    };
    const plain = (x: string) => x.replace(/<[^>]*>/g, '').replace(/&#x27;/g, "'").replace(/&quot;/g, '"').replace(/&amp;/g, '&');
    const all = (html: string, tag: string, cls: string) =>
      [...html.matchAll(new RegExp(`<${tag} class="${cls}(?: [^"]*)?"[^>]*>(.*?)</${tag}>`, 'g'))].map((m) => plain(m[1]!));
    const one = (html: string, tag: string, cls: string) => all(html, tag, cls)[0] ?? null;

    // the homes
    const homes: unknown[] = [];
    for (let k = 0; k < 160; k++) {
      process.env.TZ = pick(zones);
      const now = Date.parse(FIXED_NOW) + r(96) * 900_000 + r(900) * 1000;
      vi.setSystemTime(now);
      const at = (min: number) => new Date(now + min * 60_000).toISOString();
      map = {};
      const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}) => {
        map[entity_id] = { entity_id, state, attributes, last_changed: FIXED_NOW, last_updated: FIXED_NOW, context: { id: 'x', parent_id: null, user_id: null } };
      };
      const range = (min: number, max: number, step: number) => (r(4) ? { min, max, step } : {});
      ent(P.pump, pick(['on', 'on', 'off', 'unavailable', 'unknown']));
      ent(P.mode, pick(['Automatik', 'Automatik', 'Manuell', 'Ausgeschalten', 'unavailable']),
        r(8) ? { options: ['Ausgeschalten', 'Automatik', 'Manuell'] } : pick([{}, { options: ['Aus', 'Auto', 'Hand', 'Pause'] }]));
      ent(P.reason, pick(['Keiner', 'Akku voll', 'Sonne', 'Tagesziel', 'Zeitplan', 'Mindestlaufzeit', 'Frost', 'unknown']));
      ent(P.dailyTarget, pick(['8.0', '0.0', '12.0', '5.5', '0.5', '8.2', '11.9', 'unavailable']), range(0, 12, 0.5));
      if (r(8)) ent(P.runtimeToday, pick(['5.47', '0.0', '8.0', '7.99', '12.3', '3', 'unavailable', 'unknown']));
      if (r(8)) ent(P.finishBy, pick(['20:00:00', '10:00:00', '23:00:00', '09:00:00', '20:15:00', '23:45:00', '22:40:00', 'unknown']));
      if (r(8)) ent(P.mustRunFrom, pick([at(90), at(-30), at(600), at(1), 'unknown', 'unavailable']));
      ent(P.batterySoc, pick(['92', '100', '7.6', '0', 'unavailable']));
      if (r(4)) ent(P.batteryChargeLimit, pick(['98', '100', '85', '80', 'unavailable']));
      ent(P.surplusOn, pick(['90.0', '100.0', '50.0', '85.0', '97', 'unknown']), range(50, 100, 5));
      ent(P.surplusOff, pick(['80.0', '85.0', '45.0', '30.0', '95.0', '78']), range(30, 95, 5));
      if (r(8)) ent(P.surplusActive, pick(['on', 'off', 'unavailable']));
      if (r(3)) ent(P.zeroFeedIn, pick(['on', 'off', 'unknown']));
      if (r(8)) ent(P.solarPower, pick(['403', '1234.5', '0', 'unavailable']));
      if (r(8)) ent(P.solarThreshold, pick(['400.0', '0.0', '800.0', '790', '20', 'unknown']), r(4) ? { min: 0, max: 800, step: 50, unit_of_measurement: 'W' } : {});
      const timer = pick(['idle', 'active', 'active', 'paused', 'unavailable']);
      ent(P.manualTimer, timer, { duration: pick(['2:00:00', '0:30:00', '24:00:00', '0:05:00', 'x']), ...(timer === 'active' ? { finishes_at: at(pick([0.5, 12.3, 61, 300, 1439, 1500, 3000, -3])) } : {}),
        remaining: pick(['1:12:05', '0:00:30', '2:00:00']) });
      if (r(8)) ent(P.siriDuration, pick(['30.0', '5.0', '1440.0', 'unknown', '32.4']));
      const slots = pick([
        { timeslots: ['00:00 - 12:00', '12:00 - 14:00', '14:00 - 00:00'], actions: ['off', 'on', 'off'] },
        { timeslots: ['00:00:00 - 06:15:00', '06:15:00 - 08:00:00', '08:00:00 - 22:00:00', '22:00:00 - 00:00:00'], actions: ['off', 'on', 'off', 'on'] },
        { timeslots: ['00:00 - 00:00'], actions: ['off'] }, { timeslots: ['00:00 - 00:00'], actions: ['on'] }, {},
      ]) as { timeslots?: string[]; actions?: string[] };
      ent(P.scheduleSwitch, pick(['on', 'on', 'off', 'unavailable']), {
        ...(slots.timeslots ? { timeslots: slots.timeslots, actions: slots.actions!.map((a) => ({ service: `input_boolean.turn_${a}` })) } : {}),
        ...(r(4) ? { next_trigger: at(pick([20, 200, 900])), ...(r(4) ? { next_slot: r(4) } : {}) } : {}), weekdays: pick([['daily'], ['workday'], ['sat', 'mon'], ['weekend', 'wed'], []]) });
      const html: Record<string, string> = {};
      const steps: Record<string, unknown[]> = {};
      for (const [name, card] of Object.entries(cards)) {
        steppers = [];
        html[name] = renderToStaticMarkup(createElement(card as never));
        const press = (s: Stepper, dir: 1 | -1) => {
          const to = Number.isNaN(s.value) ? null : s.next(s.value, dir);
          calls = [];
          if (to !== null) s.send(to);
          return calls[0] ?? null;
        };
        steps[name] = steppers.map((s) => ({ label: s.label, value: Number.isNaN(s.value) ? '—' : s.text(s.value), step: s.stepText, down: press(s, -1), up: press(s, 1) }));
      }
      const model = core.parseScheduleAttributes((map[P.scheduleSwitch] as { attributes: Record<string, unknown> }).attributes);
      const next = / (\d\d:\d\d)(?: · (.*))?$/.exec(one(html.schedule!, 'p', 'pool-note') ?? '');
      const perDay = one(html.schedule!, 'span', 'pool-row__value');
      homes.push({
        tz: process.env.TZ, now, entities: Object.values(map),
        hero: { status: one(html.hero!, 'span', 'pool-hero__status'), reason: all(html.hero!, 'span', 'pool-hero__title').find((x) => x.startsWith(de['pool.reason.label']!.split('{')[0]!)) ?? null },
        target: { chip: one(html.target!, 'span', 'pool-chip'), line: all(html.target!, 'span', 'pool-split__line').find((x) => x !== de['pool.target.goal']) ?? null, hint: one(html.target!, 'p', 'pool-note'), steps: steps.target },
        battery: { chip: one(html.battery!, 'span', 'pool-chip'), now: one(html.battery!, 'span', 'pool-line__detail'), hints: all(html.battery!, 'p', 'pool-note'), steps: steps.battery },
        // the days as such: their wording is the heating plan's (`golden: heating`)
        schedule: { next: next?.[1] ?? null, action: next?.[2] ?? null, days: core.POOL_WEEKDAYS.map((d) => model.weekdays.includes(d)),
          windows: all(html.schedule!, 'span', 'pool-line__detail').filter((x) => x !== de['pool.schedule.noWindows']),
          perDay: perDay && core.translate(de, de, 'de', 'pool.times.perDay', { duration: perDay }) },
        manual: { until: /<p>([^<]*)<\/p><button/.exec(html.manual!.split('pool-manual__run')[1] ?? '')?.[1] ?? null,
          ring: html.manual!.includes('pool-manual__run') ? one(html.manual!, 'span', 'pool-gauge__primary') : null,
          unit: one(html.manual!, 'span', 'pool-gauge__secondary'), stop: !/pool-manual__action" disabled=""/.test(html.manual!) },
      });
    }

    // the modes' words
    const tones = ['Ausgeschalten', 'Automatik', 'Manuell', 'Aus', 'Pause', 'Haus', 'off', 'OFF ', 'av', 'Avancerat', 'Hand', 'auto-off', 'Apagado', 'Arrêté', 'arret',
      'Spento', 'Desligado', 'Éaus', 'aus_1', 'aus-1', 'Eco', '', 'Turn off now', 'avé'].map((o) => ({ option: o, tone: poolModeTone(o) }));

    // lengths and seconds
    const minutes = [5, 30, 45, 59, 60, 65, 90, 120, 125, 360, 725, 1435, 1440];
    const durations = minutes.flatMap((m) => ['de', 'en', 'fr'].map((locale) => ({ m, locale, short: core.formatManualDuration(m, locale) })));
    const seconds = [0, 1, 59, 60, 61, 599, 3599, 3600, 3661, 35_999, 36_000, 86_399, 86_400].map((s) => ({ s, ring: format.formatRingCountdown(s), clock: formatCountdown(s) }));
    const clamps = [-5, 0, 4.4, 5, 32.4, 32.5, 1440, 1440.4, 2000].map((v) => ({ v, out: core.clampManualMinutes(v) }));
    const lengths = [[], [['08:00', '09:30'], ['12:00', '12:45']], [['12:00', '14:00']], [['00:00', '24:00']], [['23:55', '24:00']]].flatMap((p) => ['de', 'en'].map((locale) => {
      const periods = p.map(([from, to]) => ({ from: from!, to: to! }));
      return { periods, locale, text: poolDayLength(periods, locale) };
    }));

    // the end of a run around midnight and the clock changes; the days of the chart
    const instants = ['2026-03-28T22:30:00Z', '2026-03-29T00:30:00Z', '2026-03-29T12:00:00Z', '2026-10-24T21:30:00Z', '2026-10-25T00:30:00Z', '2026-10-25T23:30:00Z',
      '2026-03-08T06:30:00Z', '2026-11-01T05:30:00Z', '2026-09-06T03:30:00Z', '2026-09-06T04:30:00Z', '2026-04-05T03:30:00Z', '2026-06-15T09:41:00Z', '2026-12-31T23:30:00Z'];
    const until: unknown[] = [], days: unknown[] = [];
    for (const tz of zones) {
      process.env.TZ = tz;
      for (const i of instants) {
        const now = Date.parse(i);
        for (const h of [0.1, 6, 23.5, 24, 25, 40, 72]) {
          const end = now + h * 3_600_000;
          until.push({ tz, now, end, ...format.formatUntil(new Date(end), new Date(now), 'de') });
        }
        // where today has no 00:00 (Santiago, 6 September) the web lets the days before begin at 01:00 too; the app does not
        if (tz === 'America/Santiago' && i === '2026-09-06T04:30:00Z') continue;
        const starts = core.poolDayStarts(now, 14);
        const points = [...Array(40)].map(() => ({ t: starts[0]! - 7_200_000 + r(Math.max(1, Math.round((now - starts[0]!) / 1000))) * 1000, v: r(120) / 10 }));
        // on the borders themselves
        points.push({ t: starts[5]!, v: 13 }, { t: starts[6]! - 1, v: 14 });
        if (r(2)) points.splice(0, points.length, ...points.filter((p) => p.t >= starts[4]!));
        days.push({ tz, now, starts, points, bars: core.dailyRuntimeBars(points, starts) });
      }
    }

    // schedules as they may be stored, what is saved, and when ✓ has something to save
    const time = () => core.minutesToHHMM(r(288) * 5);
    const schedules: unknown[] = [];
    for (let k = 0; k < 150; k++) {
      const n = r(6);
      const attributes: Record<string, unknown> = {
        ...(r(12) ? { timeslots: [...Array(n)].map(() => pick([`${time()} - ${time()}`, `${time()}:00 - ${time()}:00`, `${time()}-${time()}`, '9:00 - 10:30', 'sunrise+00:30 - 12:00', '24:00 - 25:00', 7, `${time()} - 00:00`])) } : {}),
        ...(r(12) ? { actions: [...Array(Math.max(0, n - (r(8) ? 0 : 1)))].map(() => pick([{ service: 'input_boolean.turn_on' }, { service: 'input_boolean.turn_on' }, { service: 'input_boolean.turn_off' }, { service: 'turn_on' }, { service: 'x.return_on' }, {}, null])) } : {}),
        ...(r(12) ? { weekdays: pick([['daily'], ['workday'], ['weekend'], ['mon', 'Wed', 'sun'], ['weekend', 'fri'], [], ['holiday'], 'daily', [1, 'tue']]) } : {}),
        ...(r(3) ? { repeat_type: pick(['repeat', 'single', 'pause', 'x']) } : {}),
      };
      const model = core.parseScheduleAttributes(attributes);
      const periods = core.poolWindowsToPeriods(model.windows);
      let edited = [...periods];
      if (r(2)) edited = core.addPeriod(edited, { max: core.POOL_MAX_PERIODS, first: core.POOL_FIRST_PERIOD }) ?? edited;
      if (r(3) === 0) edited = edited.slice(1);
      if (r(3) === 0 && edited[0]) {
        // cut in two that touch: saved as one
        const [from, to] = [core.periodMinutes(edited[0].from), core.periodMinutes(edited[0].to)];
        const cut = core.periodTimeOf(Math.round((from + to) / 10) * 5);
        if (to - from >= 20) edited = [{ from: edited[0].from, to: cut }, { from: cut, to: edited[0].to }, ...edited.slice(1)];
      }
      const chosen = r(3) ? model.weekdays : core.POOL_WEEKDAYS.filter(() => r(2));
      calls = [];
      await service.savePoolSchedule(P.scheduleSwitch, P.scheduleBoolean, { weekdays: [...chosen], windows: core.poolPeriodsToWindows(edited), repeatType: model.repeatType });
      schedules.push({ attributes, days: model.weekdays, periods, repeats: model.repeatType, minutes: core.scheduleOnMinutes(model.windows), edited, chosen, changed: poolTimesChanged(model, chosen, edited), call: calls[0] });
    }

    // the order of a manual start, and where it stops
    const manual: unknown[] = [];
    for (const already of [false, true]) {
      for (const fail of [null, 'input_number.set_value', 'input_select.select_option', 'script.turn_on']) {
        calls = [];
        failing = fail;
        const ok = await service.startManualRun(P.manualDuration, P.mode, 'Manuell', already, P.manualRestartScript, 45).then(() => true, () => false);
        manual.push({ already, fail, ok, calls });
      }
    }
    failing = null;
    const finish = [...Array(100)].map(() => r(1440)).concat([600, 1380, 570, 1410]).map((m) => ({
      m, state: plan.clockState(m), earlier: plan.shiftFinishBy(m, -30), later: plan.shiftFinishBy(m, 30) }));

    if (before === undefined) delete process.env.TZ;
    else process.env.TZ = before;
    vi.setSystemTime(new Date(FIXED_NOW));
    for (const m of ['ha/service', 'ha/hooks', 'i18n/useT', 'components/pool/PoolStepper']) vi.doUnmock(`../../../dashboard/src/${m}`);
    vi.resetModules();
    const parts = { homes, tones, durations, seconds, clamps, lengths, until, days, schedules, manual, finish, ids: P };
    writeText(join(FIX, 'pool.json'), `{${Object.entries(parts).map(([k, v]) =>
      `"${k}": ${Array.isArray(v) ? `[\n${v.map((c) => JSON.stringify(sortKeys(c))).join(',\n')}\n]` : JSON.stringify(sortKeys(v))}`).join(',\n')}}\n`);
  });

  it('golden: doorbell', () => {
    // core doorbell.ts over random homes: which entity is a doorbell, its quick replies and camera; rings live and
    // from the history; missed rings; the lock's service
    let seed = 31;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor((seed / 2147483648) * n);
    };
    const pick = <T,>(a: readonly T[]): T => a[r(a.length)]!;
    const now = Date.parse(FIXED_NOW);
    const iso = (ms: number) => new Date(ms).toISOString();
    const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}, lc = now) =>
      ({ entity_id, state, attributes, last_changed: iso(lc), last_updated: iso(lc), context: { id: 'c' } });
    const names = ['Klingel JaJo', 'Haustür Besucher', 'Front Doorbell', 'Garten', 'Sonnette entrée', 'Visitor', 'Bewegung', 'Türklingel', 'Klingeltaster', 'Kamera Hof'];
    const homes: unknown[] = [];
    for (let k = 0; k < 120; k++) {
      const entities: Record<string, unknown>[] = [];
      const regs: Record<string, unknown>[] = [];
      const devices: Record<string, unknown>[] = [];
      const areas = [{ area_id: 'flur', name: 'Flur' }, { area_id: 'garten', name: 'Garten' }];
      const n = 1 + r(5);
      for (let d = 0; d < n; d++) {
        const dev = r(5) ? `dev${d}` : null;
        const devName = pick(names);
        if (dev) devices.push({ id: dev, name: devName, name_by_user: r(4) ? null : pick(['', 'Eingang', ' Tür vorne ']), area_id: r(2) ? pick(['flur', 'garten', 'weg']) : null });
        const parts = 1 + r(3);
        for (let p = 0; p < parts; p++) {
          const domain = pick(['binary_sensor', 'event', 'event', 'sensor', 'button', 'binary_sensor']);
          const id = `${domain}.${pick(['klingel', 'doorbell', 'besucher', 'motion', 'door', 'ring', 'visitor'])}_${d}_${p}`;
          const dc = pick([undefined, undefined, 'doorbell', 'motion', 'button', '']);
          entities.push(ent(id, pick(['off', 'on', 'unknown', '2026-06-15T09:40:30.123456+00:00']), {
            ...(r(3) ? { friendly_name: r(2) ? `${devName} ${pick(['Besucher', 'Klingel', 'Bewegung', ''])}`.trim() : pick(names) } : {}),
            ...(dc !== undefined ? { device_class: dc } : {}),
          }));
          regs.push({ entity_id: id, device_id: dev, area_id: r(4) ? null : pick(['flur', 'garten']), translation_key: r(3) ? null : pick(['visitor', 'motion', null]),
            entity_category: r(8) ? null : 'diagnostic', disabled_by: r(10) ? null : 'user' });
        }
        if (dev && r(2)) {
          const sel = `select.${pick(['play_quick_reply', 'klingel_schnellantwort', 'auto_quick_reply_message', 'volume'])}_${d}`;
          entities.push(ent(sel, 'off', { options: pick([['off', 'Komme gleich', '', 'Bitte warten'], ['Moment'], [], 'x']) }));
          regs.push({ entity_id: sel, device_id: dev, translation_key: pick([null, 'play_quick_reply_message', 'auto_quick_reply_message']) });
          if (r(3) === 0) {
            const sel2 = `select.quick_reply_${d}_b`;
            entities.push(ent(sel2, 'off', { options: ['A'] }));
            regs.push({ entity_id: sel2, device_id: dev, translation_key: null });
          }
        }
      }
      const cameras = [...Array(r(4))].map((_, i) => ({ id: `cam${i}`, name: pick(['Klingel JaJo', 'Hof', 'Haustür', 'Front door', 'Doorbell Cam', 'Garten Nord', 'Türklingel Kamera']) }));
      const withRegs = r(6) !== 0;
      const registries = withRegs ? { areas, devices, entities: regs } : null;
      const found = core.findDoorbells(entities as never, registries as never, cameras);
      const quick = entities.filter((e) => String(e['entity_id']).startsWith('select.')).map((e) => ({ id: e['entity_id'], options: core.quickReplyOptions(e as never) }));
      homes.push({ entities, registries, cameras, found, quick });
    }
    // live rings: a state before and after
    const live: unknown[] = [];
    const states = ['off', 'on', 'unavailable', 'unknown', '', '2026-06-15T09:40:30.123Z', '2026-06-15T09:40:30.123456+00:00', '2026-06-15T09:38:00+00:00',
      '2026-06-15T09:41:00.000Z', '2026-06-15T09:39:59.999Z', 'garbage', '2026-06-15'];
    for (let k = 0; k < 300; k++) {
      const id = `${pick(['binary_sensor', 'event', 'input_button', 'button', 'sensor'])}.door`;
      const prev = r(8) ? ent(id, pick(states)) : undefined;
      const next = r(12) ? ent(id, pick(states), {}, now - r(100_000)) : undefined;
      live.push({ prev: prev ?? null, next: next ?? null, at: core.doorbellRingAt(prev as never, next as never, now) });
    }
    // rings from the history, missed ones
    const history: unknown[] = [];
    for (let k = 0; k < 120; k++) {
      const id = `${pick(['binary_sensor', 'event', 'button', 'sensor'])}.door`;
      const rows: Record<string, unknown>[] = [];
      let t = now / 1000 - 86400 * 3;
      for (let i = 0, m = r(25); i < m; i++) {
        t += pick([1, 5, 15, 19.999, 20, 25, 600, 3600]);
        const s = id.startsWith('binary_sensor') ? pick(['off', 'on', 'on', 'unavailable']) : pick([iso(t * 1000), iso(t * 1000), 'unknown', iso((t - 5) * 1000)]);
        rows.push({ ...(r(20) ? { s } : {}), ...(r(4) ? { lu: t } : {}), ...(r(2) ? { lc: t - pick([0, 0.5]) } : {}) });
      }
      const rings = core.doorbellRingsFromHistory(id, rows as never);
      const seenAt = pick([0, now - 86400_000, rings[Math.floor(rings.length / 2)] ?? 0]);
      history.push({ entityId: id, rows, rings, seenAt, missed: core.missedRings(rings, seenAt) });
    }
    const locks = [undefined, {}, { supported_features: 1 }, { supported_features: 0 }, { supported_features: 3 }, { supported_features: '1' },
      { supported_features: 'x' }, { supported_features: -1 }, { supported_features: 2 }, { supported_features: null }, { supported_features: 4294967297 }]
      .map((a) => ({ attributes: a ?? null, service: core.doorbellOpenService(a === undefined ? undefined : ({ attributes: a } as never)) }));
    writeText(join(FIX, 'doorbell.json'), `{"homes": [\n${homes.map((c) => JSON.stringify(sortKeys(c))).join(',\n')}\n],\n"live": ${JSON.stringify(live)},\n"history": ${JSON.stringify(history)},\n"locks": ${JSON.stringify(locks)}}\n`);
  });

  it('golden: two-factor sign-in', () => {
    // core twoFactor.ts: whether it is on, the answers of its setup, the code typed, the link into "Passwords", when to ask
    const password = { auth_provider_type: 'homeassistant' }, network = { auth_provider_type: 'trusted_networks' };
    const totp = (enabled: boolean) => ({ id: 'totp', name: 'Authenticator app', enabled }), notify = (enabled: boolean) => ({ id: 'notify', enabled });
    const users = [{}, { credentials: [password] }, { mfa_modules: [totp(false)] }, { credentials: [network], mfa_modules: [totp(false)] },
      { credentials: [password], mfa_modules: [totp(false)] }, { credentials: [password], mfa_modules: [totp(true)] },
      { credentials: [password], mfa_modules: [totp(false), notify(true)] }, { credentials: [password], mfa_modules: [notify(false)] },
      { credentials: [network, password], mfa_modules: [notify(false), totp(false)] }, { credentials: [], mfa_modules: [totp(true)] }]
      .map((user) => ({ user, state: core.twoFactorState(user) }));
    const form = (more: object, holders: object | null = { code: 'ABC234', qr_code: '<svg/>' }) => ({ type: 'form', flow_id: 'f1', description_placeholders: holders, ...more });
    const answers = [form({}), form({ errors: null }), form({ errors: { base: 'invalid_code' } }), form({ errors: { base: 'other' } }), form({}, null), form({}, { code: '' }),
      form({ flow_id: 5 }), { type: 'create_entry' }, { type: 'abort' }, {}, null].map((raw) => ({ raw, answer: core.readTwoFactorAnswer(raw) }));
    const codes = ['', '4', '482 913', '482-913', '48291377', 'abc', '٤٨٢٩١٣', ' 4 8 2 '].map((text) => ({ text, code: core.twoFactorDigits(text) }));
    const links = [['ABC234', 'Alice', 'ha.example.org'], ['ABC234', 'Jörg Müller', '192.0.2.5'], ['ABC234', "a&b=c/d?e's (1)*!~", 'ha.example.org'], ['ABC234', 'Alice', '']]
      .map(([secret, account, host]) => ({ secret, account, host, link: core.applePasswordsLink(secret!, account!, host!) }));
    const hosts = ['https://ha.example.org', 'https://HA.Example.org:8123/lovelace', 'http://192.0.2.5:8123'].map((url) => ({ url, host: core.signInHost(url) }));
    const days = ['2026-12-27T00:00:00Z', '2026-12-27T23:59:59Z', '2027-01-01T00:00:00Z', '2026-03-05T12:00:00Z']
      .map((at) => ({ at, day: core.localDay(new Date(at)), due: (['on', 'off', 'unavailable', undefined] as const).map((s) => [undefined, '2026-12-26', '2026-12-27'].map((asked) => core.twoFactorAskDue(s, asked, new Date(at)))) }));
    // the RFC's own secret among them: "287082" is its answer for the first step
    const key = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ', moment = 1_798_000_000_000, at30 = Math.floor(moment / 30_000);
    const totp1 = [[key, 1], [key, 37037036], [key, 666666666], ['JBSWY3DPEHPK3PXP', at30], ['jbsw y3dp ehpk 3pxp', at30], [key.repeat(4), at30], ['', 1], ['ABC1', 1]]
      .map(([secret, step]) => ({ secret, step, code: core.totpCode(secret as string, step as number) }));
    const late = [-6, -5, -4, -1, 0, 1, 2].map((d) => core.totpCode(key, at30 + d)).concat('', '000000')
      .map((typed) => ({ secret: key, typed, now: moment, tries: core.twoFactorLateCodes(typed, key, new Date(moment)) }));
    writeJson(join(FIX, 'twofactor.json'), { users, answers, codes, links, hosts, days, totp: totp1, late });
  });

  it('golden: homes of the sign-in page', () => {
    // core signInHomes.ts: the list on the HAPulse server, and everything that is none (its page for a missing file)
    const h = (name: unknown, url: unknown) => ({ name, url });
    const texts = ['', '<!doctype html><title>HAPulse</title>', 'null', '[]', '{}', '{"homes":{}}', '{"homes":[]}', ...[
      [h('Zuhause', 'https://ha.example.org')], [h(' Zuhause ', ' https://ha.example.org// ')], [h('Zuhause', 'http://192.0.2.5:8123'), h('Büro', 'https://b.example.org/ha/')],
      [h('', 'https://a.example.org'), h('  ', 'https://a.example.org'), h(5, 'https://a.example.org'), h('A', null), null, 'x', h('B', 'https://b.example.org')],
      [h('A', 'ha.example.org'), h('A', 'ftp://ha.example.org'), h('A', 'https://'), h('A', 'https://u:p@ha.example.org'), h('A', 'https://ha.example.org?x=1'), h('A', 'https://ha.example.org/#a'), h('A', 'https://ha example.org'), h('A', 'javascript:alert(1)')],
      [h('A', 'https://a.example.org'), h('B', 'https://a.example.org/')], Array.from({ length: 10 }, (_, i) => h(`H${i}`, `https://h${i}.example.org`)),
    ].map((homes) => JSON.stringify({ homes }))];
    writeJson(join(FIX, 'signinhomes.json'), { cases: texts.map((text) => ({ text, homes: core.readSignInHomes(text) })) });
  });

  it('golden: doorbell settings', () => {
    // core doorbell.ts and doorbellSpeakers.ts: the chime of a doorbell, the stored choices and a change of one, the
    // locks to choose from, the speakers that can announce, and the automation that plays the gong on them
    let seed = 77;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor((seed / 2147483648) * n);
    };
    const pick = <T,>(a: readonly T[]): T => a[r(a.length)]!;
    const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}) =>
      ({ entity_id, state, attributes, last_changed: FIXED_NOW, last_updated: FIXED_NOW, context: { id: 'c' } });
    const areas = [{ area_id: 'kueche', name: 'Küche' }, { area_id: 'bad', name: 'Bad' }, { area_id: 'flur', name: 'Flur' }];
    const homes: unknown[] = [];
    for (let k = 0; k < 120; k++) {
      const entities: Record<string, unknown>[] = [];
      const regs: Record<string, unknown>[] = [];
      const devices: Record<string, unknown>[] = [];
      const reg = (entity_id: string, device_id: string | null, more: Record<string, unknown> = {}) => regs.push({
        entity_id, device_id, area_id: r(3) ? null : pick(['kueche', 'bad', 'weg']), disabled_by: r(9) ? null : 'user', hidden_by: r(9) ? null : 'user', ...more });
      for (let d = 0, n = 1 + r(2); d < n; d++) {
        devices.push({ id: `bell${d}`, name: `Klingel ${d}`, name_by_user: null, area_id: null });
        entities.push(ent(`event.klingel_${d}`, 'unknown', { device_class: 'doorbell' }));
        regs.push({ entity_id: `event.klingel_${d}`, device_id: `bell${d}`, translation_key: 'visitor' });
        for (let c = 0, m = r(4); c < m; c++) {
          const dev = `chime${d}_${c}`;
          devices.push({ id: dev, name: pick(['Gong Flur', 'Gong Bad', '', 'Gong Flur']), name_by_user: r(4) ? null : pick(['', ' Diele ']), area_id: null,
            via_device_id: r(6) ? `bell${d}` : pick([null, 'hub']) });
          if (r(6)) {
            entities.push(ent(`select.${dev}_ton`, 'originaltune'));
            reg(`select.${dev}_ton`, dev, { translation_key: r(5) ? 'visitor_tone' : 'motion_tone' });
          }
          if (r(3)) {
            if (r(6)) entities.push(ent(`number.${dev}_volume`, '3', { min: 0, max: 4 }));
            reg(`number.${dev}_volume`, dev, { translation_key: r(5) ? 'volume' : null });
          }
        }
      }
      for (let i = 0, n = r(7); i < n; i++) {
        const id = `media_player.box_${i}`;
        const dev = r(3) ? `box${i}` : null;
        if (dev) devices.push({ id: dev, name: 'Box', area_id: r(3) ? pick(['kueche', 'bad', 'flur']) : null });
        entities.push(ent(id, pick(['idle', 'playing', 'unavailable', 'unknown', 'off']), {
          ...(r(6) ? { supported_features: pick([1049088, 1049088, 1049088, 512, 1048576, 0, 837693, '1049088', null, 'x', 4294967296 + 1049088]) } : {}),
          ...(r(6) ? { friendly_name: pick(['Sonos Küche', 'Sonos Bad', 'Ecke', ' Übung ', '', 'ecke']) } : {}),
        }));
        if (r(8)) reg(id, dev, { platform: pick(['sonos', 'music_assistant', 'music_assistant', 'cast', null]), unique_id: r(5) ? pick(['RINCON_1', 'RINCON_2', 'x']) : null });
      }
      for (let i = 0, n = r(5); i < n; i++) {
        entities.push(ent(`lock.${pick(['haustuer', 'tor', 'garage', 'front_door'])}_${i}`, 'locked', r(5) ? { friendly_name: pick(['Haustür', 'Tor', 'Keller', 'Front Door', 'Ärger', 'Tresor']) } : {}));
      }
      const registries = r(8) ? { areas, devices, entities: regs } : null;
      homes.push({ entities, registries, chimes: Object.fromEntries(core.findDoorbells(entities as never, registries as never, []).map((f) => [f.entityId, f.chime])),
        speakers: core.findDoorbellSpeakers(entities as never, registries as never), locks: core.lockCandidates(entities as never) });
    }
    const field = {
      enabled: [true, false, null, 'no'], lockEntity: ['lock.a', '', null, 'switch.x', 3], wallSound: [true, false, 0], wallVolume: [0, 33.5, 100, 140, -3, '50', null],
      otherSound: [true, false], chimeTone: ['citybird', 'off', '', null, 4], speakers: [[], ['media_player.a', 'media_player.b', 'media_player.a', 'light.x', 5], 'media_player.a', null],
      speakerVolume: [0, 5, 42.5, 100, 101, 'x', null],
    } as const;
    const some = () => Object.fromEntries(Object.entries(field).filter(() => r(2)).map(([k, v]) => [k, pick(v as readonly unknown[])]));
    const settings: unknown[] = [undefined, null, {}, 'x', []].map((raw) => ({ raw: raw ?? null, list: core.sanitizeDoorbellSettings(raw) }));
    for (let k = 0; k < 160; k++) {
      const raw = [...Array(r(4))].map(() => (r(9) ? { entityId: pick(['event.a', 'binary_sensor.b', 'button.c', 'sensor.d', '', 7]), ...some() } : pick([null, 'x', [], 3])));
      const id = pick(['event.a', 'binary_sensor.b', 'button.new']);
      const patch = { [pick(['wallVolume', 'speakerVolume'])]: pick([0, 55, 100]), speakers: pick([['media_player.b'], []]), enabled: pick([true, false]), chimeTone: pick([null, 'pianokey']) };
      settings.push({ raw, list: core.sanitizeDoorbellSettings(raw), id, patch, next: core.setDoorbellSetting(raw, id, patch as never) });
    }
    const automations = ['binary_sensor.klingel_besucher', 'event.Klingel-JaJo', 'button.tür__klingel_', 'input_button.a'].flatMap((doorbellEntityId) =>
      [[1, ['media_player.a']], [0, ['media_player.a', 'media_player.b']], [100, []], [45, ['media_player.x']]].map(([volume, speakers]) => {
        const input = { doorbellEntityId, alias: 'Klingel', description: 'Text', speakers: speakers as string[], volume: volume as number };
        const config = core.doorbellSpeakerAutomation(input);
        return { input, id: core.doorbellSpeakerAutomationId(doorbellEntityId), config, read: core.readDoorbellSpeakerAutomation(config) };
      }));
    const step = (id: unknown, volume?: unknown) => ({ target: { entity_id: id }, data: { extra: { volume } } });
    const read = [null, {}, { actions: [] }, { actions: [{}] }, { actions: [{ parallel: 'x' }] }, { actions: [{ parallel: [] }] }, { actions: [{ parallel: [step('a', '12.5'), step(['b'], 40.4)] }] },
      { actions: [{ parallel: [step('a', 'x'), {}, step('b')] }] }, { actions: { parallel: [] } }].map((config) => ({ config, read: core.readDoorbellSpeakerAutomation(config) }));
    const tones = ['off', 'on', '', 'unavailable', 'unknown', 'citybird'].map((state) => ({ state, ...core.chimeTone({ state }) }));
    const volumes = ([['3', { min: 0, max: 4 }], ['9', { min: 0, max: 4 }], ['-1', { min: 0, max: 4 }], ['unavailable', { min: 0, max: 4 }], ['', {}], ['2', {}], ['2', { min: 4, max: 4 }],
      ['2', { min: '1', max: '3' }], ['2', { min: null, max: 4 }], ['2', { min: 'x' }]] as const)
      .map(([state, attributes]) => ({ state, attributes, volume: core.chimeVolume({ state, attributes } as never) }));
    writeText(join(FIX, 'doorbellSettings.json'), `{"homes": [\n${homes.map((c) => JSON.stringify(sortKeys(c))).join(',\n')}\n],\n"settings": [\n${settings
      .map((c) => JSON.stringify(c)).join(',\n')}\n],\n"automations": ${JSON.stringify(automations)},\n"read": ${JSON.stringify(read)},\n"tones": ${JSON.stringify(tones)},\n"volumes": ${JSON.stringify(volumes)}}\n`);
    // the gong the setup uploads to Home Assistant, the same file as the web's
    copyFileSync(join(ROOT, 'apps/dashboard/public/sounds/klingel.mp3'), join(RES, 'klingel.mp3'));
  });

  it('golden: door controller', () => {
    // core doorController.ts and doorFingers.ts: which device is one, its state and activity, fingers, guests, enrolling
    let seed = 47;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor((seed / 2147483648) * n);
    };
    const pick = <T,>(a: readonly T[]): T => a[r(a.length)]!;
    const some = <T,>(a: readonly T[], keep = 2): T[] => a.filter(() => r(keep) === 0);
    const now = Date.parse(FIXED_NOW);
    const iso = (ms: number) => new Date(ms).toISOString();
    const ent = (entity_id: string, state: string, attributes: Record<string, unknown> = {}, lc = now) =>
      ({ entity_id, state, attributes, last_changed: iso(lc), last_updated: iso(lc), context: { id: 'c' } });
    const roles = Object.entries(core.DOOR_ENTITY_NAMES) as [string, string][];
    const domains = ['sensor', 'sensor', 'sensor', 'binary_sensor', 'number', 'event', 'button', 'lock'];
    const right: Record<string, string> = { lockout: 'binary_sensor', brightness: 'number', button: 'event', restart: 'button' };

    const find: unknown[] = [];
    for (let k = 0; k < 120; k++) {
      const devices: Record<string, unknown>[] = [], entities: Record<string, unknown>[] = [];
      for (let d = 0, n = 1 + r(3); d < n; d++) {
        if (r(8)) devices.push({ id: `dev${d}`, area_id: null, name: pick(['Haustür', 'Garden Gate', '', ' Tor ', null]), ...(r(3) ? {} : { name_by_user: pick(['Eingang', '']) }), sw_version: pick([undefined, null, '', ' 2026.12.1 (Dec 19 2026, 21:04:10) ']) });
        const platform = r(6) ? 'esphome' : 'mqtt';
        if (r(6)) entities.push({ entity_id: `lock.d${d}`, device_id: `dev${d}`, platform, original_name: null, disabled_by: r(9) ? null : 'user' });
        for (const [role, name] of roles) {
          if (r(role === 'enroll' || role === 'lastOpened' ? 12 : 3) === 0) continue;
          entities.push({ entity_id: `${r(12) ? (right[role] ?? 'sensor') : pick(domains)}.d${d}_${role.toLowerCase()}`, device_id: r(15) ? `dev${d}` : null, platform, original_name: r(20) ? name : `${name} 2`, disabled_by: r(14) ? null : 'user' });
        }
      }
      const registries = { areas: [], devices, entities };
      find.push({ registries, found: core.findDoorControllers(registries as never) });
    }

    const names = ['Haustür', 'Garden Gate', 'Straße 7', '  Tür--Nord ', 'Élise', '', 'ß', 'Haustür 2'];
    const lists = [[], ['haustuer_tuer_oeffnen'], ['haustuer_tuer_oeffnen', 'haustuer_finger_liste'], ['x_tuer_oeffnen', 'x_finger_liste', 'garden_gate_tuer_oeffnen', 'garden_gate_finger_liste'],
      ['haustuer_tuer_oeffnen', 'haustuer_finger_liste', 'haustuer_2_tuer_oeffnen', 'haustuer_2_finger_liste'], ['_tuer_oeffnen', '_finger_liste']];
    const stems = names.flatMap((name) => lists.flatMap((services) => [1, 2].map((controllers) => ({ name, services, controllers, stem: core.doorServiceStem({ name }, services, controllers) }))));
    const sources = ['Georg', '', '  Anna   Maria ', 'Ü'.repeat(40), 'x'.repeat(80), '👩‍👩‍👧'.repeat(6), 'Alex (HAPulse)'].map((name) => ({ name, source: core.doorOpenSource(name) }));

    const lockStates = ['locked', 'locking', 'unlocked', 'unlocking', 'open', 'opening', 'unavailable', 'unknown', 'jammed'];
    const states: unknown[] = [];
    for (const lock of [undefined, ...lockStates]) for (const contact of [undefined, 'on', 'off', 'unavailable', 'unknown']) for (const ago of [-500, 0, 1200, 3999, 4000, 9500, 60_000]) {
      const l = lock === undefined ? undefined : ent('lock.d', lock, {}, now - ago);
      const c = contact === undefined ? undefined : ent('binary_sensor.c', contact);
      states.push({ lock: lock ?? null, contact: contact ?? null, ago, state: core.doorLockState(l as never), view: core.doorView(l as never, c as never), contactState: core.doorContactState(c as never),
        total: core.doorBuzzTime(c as never), left: core.doorBuzzLeft(l as never, now, core.doorBuzzTime(c as never)) });
    }
    const health = [undefined, 'in_ordnung', 'unavailable', 'sensor_antwortet_nicht', 'taster_haengt, summer_abgeschaltet', 'sensor_antwortet_nicht,taster_haengt', 'neu'].map((s) =>
      ({ state: s ?? null, health: core.doorHealth(s === undefined ? undefined : (ent('sensor.z', s) as never)) }));
    const lockouts = ['on', 'off', 'unavailable', undefined].flatMap((s) => [undefined, 'unknown', iso(now + 30_000), 'garbage'].map((u) =>
      ({ state: s ?? null, until: u ?? null, result: core.doorLockout(s === undefined ? undefined : (ent('binary_sensor.l', s) as never), u === undefined ? undefined : (ent('sensor.u', u) as never)) })));

    const people = ['Georg', 'Alice (HAPulse)', 'person.bob', 'Home Assistant', 'Oma · Ruth', 'A: B', ''];
    const line = (kind: keyof typeof core.DOOR_LOG_TEXT, p: string, f: string) => core.DOOR_LOG_TEXT[kind]
      .replace(' · {f}', f ? ` · ${f}` : '').replace('{p}', p).replace('{f}', f).replace('{n}', String(r(200))).replace('{s}', String(pick([30, 60, 120, 900])));
    const messages = [...core.DOOR_EVENT_KINDS.flatMap((k) => people.map((p) => line(k, p, pick(['', 'Zeigefinger rechts', 'Daumen · links'])))), 'ist entriegelt', '', 'geöffnet von ', 'Finger während der Sperre:', ' unbekannter Finger ']
      .map((m) => ({ message: m, event: core.parseDoorLogMessage(m) }));
    const splits = [...people, 'Anna (Tablet) (HAPulse)', '(HAPulse)', 'Georg()', ' Georg (X) '].map((s) => ({ source: s, split: core.splitDoorSource(s) }));

    const activity: unknown[] = [];
    for (let k = 0; k < 150; k++) {
      let t = now / 1000 - 86_400 * 2;
      const lockRows: Record<string, unknown>[] = [], lastOpenedRows: Record<string, unknown>[] = [], contactRows: Record<string, unknown>[] = [], rings: number[] = [];
      for (let i = 0, m = r(18); i < m; i++) {
        t += pick([0.4, 1, 3, 20, 100, 170, 200, 600, 7200]);
        const what = r(7);
        if (what === 0) rings.push(Math.round(t * 1000));
        else if (what === 1 || what === 2) {
          lockRows.push({ when: t, state: 'unlocked' }, { when: t + 4, state: 'locked' });
          if (r(2)) lastOpenedRows.push({ when: t + pick([0, 0.2, 6]), state: pick(['Georg', 'unknown', 'unavailable', ' Alice (HAPulse) ', '']) });
          if (r(2)) lockRows.push({ when: t + 0.3, message: line(pick(['erkannt', 'geoeffnet']), pick(people), 'Daumen links') });
          if (r(3) === 0) { contactRows.push({ when: t + 2, state: 'on' }); if (r(5)) contactRows.push({ when: t + pick([8, 299, 300, 360, 4000]), state: pick(['off', 'off', 'unavailable']) }); }
        } else if (what === 3 || what === 4) lockRows.push({ when: t, message: line(pick(['unbekannt', 'gesperrt', 'ohne_name', 'unbekannt']), pick(people), '') });
        else lockRows.push(pick([{ when: t, message: line(pick(core.DOOR_EVENT_KINDS), pick(people), pick(['', 'Finger 1'])) }, { when: t, message: 'etwas anderes' }, { message: 'unbekannter Finger' }, { when: t, message: 'unbekannter Finger', state: 'locked' }]));
      }
      const since = pick([undefined, now - 86_400_000]);
      const built = core.buildDoorActivity({ lockRows, rings, lastOpenedRows, contactRows, since });
      const rows = core.groupDoorActivity(built.items);
      activity.push({ lockRows, rings, lastOpenedRows, contactRows, since: since ?? null, ...built, rows,
        opened: rows.filter((x: never) => core.doorActivityMatches(x, 'opened')).length, ringRows: rows.filter((x: never) => core.doorActivityMatches(x, 'rings')).length });
    }
    const automation = { id: core.doorLogAutomationId('haustür-1'), config: core.doorLogAutomation({ name: 'Haustür', lock: 'lock.haustuer' }, 'haustuer') };

    // fingers and guests
    const labels = core.DOOR_FINGERS.flatMap((f: string) => core.DOOR_HANDS.map((h: string) => ({ finger: f, hand: h, stored: core.doorFingerStored(f as never, h as never) })));
    const keys = [...labels.map((l: { stored: string }) => l.stored), 'zeigefinger RECHTS', 'Finger 1', 'kleiner finger links', ''].map((label) => ({ label, key: core.doorFingerKey(label) }));
    const problems = ['', '  ', ' Oma  Ruth ', 'oma ruth', 'ÜMIT', 'ümit', 'Ü'.repeat(16), 'Ü'.repeat(17), 'person.alex', 'Person.x', 'Müller'].flatMap((name) => [true, false].map((guest) =>
      ({ name, guest, tidy: core.tidyDoorName(name), problem: core.doorNameProblem(name, ['Oma Ruth', 'Ümit'], guest) })));
    const who = ['person.alice', 'person.bob', 'person.gone', 'Oma Ruth', 'Handwerker Müller', 'élan', 'Zoe'];
    const homes: unknown[] = [];
    for (let k = 0; k < 120; k++) {
      let slot = 0;
      const parts = Array.from({ length: 1 + r(3) }, (_, i) => ({
        faecher: 200, ...(r(8) ? { frei: 200 - r(9) } : {}), finger_gesamt: r(9), teil: i + 1, teile: 3,
        personen: some(who).map((name) => ({ name, ...(r(5) ? { bis: pick([0, 0, now / 1000 - 3 * 86_400, now / 1000, now / 1000 + 86_400, now / 1000 - 60]) } : {}),
          finger: Array.from({ length: r(4) }, () => ({ name: pick(['Zeigefinger rechts', 'Finger 1', 'Daumen links']), fach: r(9) ? slot++ : 0, abdruck: r(6) > 0, angelernt: pick([0, 1_780_000_000]) })) })),
        ohne_name: some([5, 9, 11], 3),
      }));
      const parsed = parts.map((p) => core.parseDoorFingerPart(p)!);
      const list = r(12) ? core.mergeDoorFingerParts(parsed) : null;
      const persons = some(['alice', 'bob', 'Carla', 'dog'], 1 + r(2)).map((n) => ent(`person.${n.toLowerCase()}`, 'home', { friendly_name: pick([n, ' ', undefined, `${n} X`]), user_id: pick([null, undefined, 'u1', 'u2', '']) }));
      const hidden = some(['person.dog', 'person.bob'], 2);
      const user = pick([null, { id: 'u1', is_admin: false }, { id: 'u1', is_admin: true }, { id: 'wall', is_admin: false }]);
      homes.push({ parts, list, persons, hidden, user, residents: core.doorResidents(list, persons as never, new Set(hidden), user), guests: core.doorGuests(list, now) });
    }
    const terms = core.DOOR_GUEST_TERMS.flatMap((term: string) => [now, now + 14 * 3_600_000].map((at) => ({ term, at, date: now + 9.5 * 86_400_000, until: core.doorGuestUntil(term as never, at, now + 9.5 * 86_400_000) })));
    const enrolls: unknown[] = [];
    for (let k = 0; k < 150; k++) {
      let cur: ReturnType<typeof core.doorEnrollNext> = { step: 'start', progress: 0 };
      const steps: unknown[] = [];
      for (let i = 0, m = 2 + r(8); i < m; i++) {
        const state = pick(['auflegen', 'abheben', 'nochmal_auflegen', 'auflegen', 'nochmal_auflegen', 'bereit', 'fertig', 'passt_nicht', 'lesefehler', 'abgebrochen', 'zeit_abgelaufen', 'fehlgeschlagen', 'unavailable', undefined, 'neu']);
        const percent = pick([null, 0, 50, 100, 150]);
        cur = core.doorEnrollNext(cur, state, percent);
        steps.push({ state: state ?? null, percent, step: cur.step, reason: cur.reason ?? null, progress: cur.progress });
      }
      enrolls.push(steps);
    }
    const rows = (l: unknown[]) => `[\n${l.map((c) => JSON.stringify(sortKeys(c))).join(',\n')}\n]`;
    const out = { find, stems, sources, states, health, lockouts, messages, splits, activity, labels, keys, problems, homes, terms, enrolls };
    writeText(join(FIX, 'door.json'), `{${Object.entries(out).map(([k, v]) => `"${k}": ${rows(v as unknown[])}`).join(',\n')},\n"automation": ${JSON.stringify(sortKeys(automation))}}\n`);
  });

  it('golden: assistant', async () => {
    // dashboard assistant/sse.ts, assistant/markdown.ts, client.ts (proposals, HTTP answers, stream events) and the
    // store's helpers; the client runs against a stubbed fetch and connection
    vi.doMock('../../../dashboard/src/stores/connectionStore', () => ({
      getLiveConnection: () => ({ restAuth: async () => ({ accessToken: 'tok' }) }),
    }));
    const { createSseParser } = await import('../../../dashboard/src/assistant/sse');
    const { parseMarkdown } = await import('../../../dashboard/src/assistant/markdown');
    const client = await import('../../../dashboard/src/assistant/client');
    const store = await import('../../../dashboard/src/stores/assistantStore');

    let seed = 47;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor((seed / 2147483648) * n);
    };
    // streams, each also cut into random chunks (the Swift parser gets the same chunks)
    const streams = [
      'event: text\ndata: {"text":"Hallo"}\n\n: ping\n\nevent: done\ndata: {"ok":true}\n\n',
      'event: text\r\ndata: {"text":"a"}\r\n\r\nevent: tool\r\ndata: {"name":"get_states"}\r\n\r\n',
      'data: eins\ndata: zwei\n\nevent: x\n\nevent: last\ndata:ohne Leerzeichen',
      'event:text\rdata: {"text":"ä ö ü – ✓"}\r\rid: 7\nretry: 10\ndata\n\n',
      ': nur Kommentar\n\n\n\nevent: done\ndata: {"ok":false,"subtype":"error_max_turns"}\n',
    ];
    const sse = streams.map((src) => {
      const chunks: string[] = [];
      for (let rest = src; rest.length; ) {
        const n = 1 + r(9);
        chunks.push(rest.slice(0, n));
        rest = rest.slice(n);
      }
      const events: { event: string; data: string }[] = [];
      const p = createSseParser((e) => events.push(e));
      for (const c of chunks) p.push(c);
      p.end();
      return { chunks, events };
    });

    const md = [
      'Hallo **Welt**, das ist *kursiv* und `code`.',
      'Zeile eins\nZeile zwei\n\nNeuer Absatz',
      '# Titel #\n- eins\n- zwei\n  weiter\n* drei\n\n1. a\n2) b\n10. c',
      'sensor.akku_ladestand bleibt, <b>HTML</b> bleibt, **offen und *halb',
      '---\nText\r\n***\r\n• Punkt\n3. drei\nnach der Liste',
      '  ## Zwischen  \n\n\n   - eingerückt\n      tiefer\n``doppelt``  und ` leer`',
      '**fett über\nzwei Zeilen**',
      'So geht es:\n\n> Hallo **Papa**,\n> der Akku läuft.\n>\n> - eins\n> - zwei\n\nPasst das?',
      '>ohne Leerzeichen\n   > eingerückt\n>> doppelt\nnicht mehr dabei\n>\n1. a\n> b',
      'a > b\n    > vier Leerzeichen',
    ].map((src) => ({ src, blocks: parseMarkdown(src) }));

    const proposalInputs: unknown[] = [
      { id: 'p1', title: 'Licht aus', kind: 'service', tool: 'call_service', call: { domain: 'light' }, before: { state: 'on' }, status: 'pending', expiresAt: '2026-06-15T10:11:00.000Z' },
      { id: 'p2', title: 'Automation', kind: 'automation', status: 'failed', error: 'nein' },
      { id: 'p3', title: 'x', kind: 'weird', call: [1, 2], status: 'done', before: null },
      { id: 'p6', title: 'Nachricht an Jannick', kind: 'message', tool: 'nachricht_an_jannick', call: { text: 'Hallo\nJannick' }, status: 'pending' },
      { id: 'p4', title: 'x', status: 'unknown' },
      { id: 5, title: 'x', status: 'done' },
      { title: 'x', status: 'done' },
      'p6',
      null,
    ];
    const proposals = proposalInputs.map((input) => ({ input, out: client.readProposal(input) }));

    const P = (id: string, status: string) => client.readProposal({ id, title: id, status })!;
    const merges = [
      { local: { a: P('a', 'pending'), b: P('b', 'running'), c: P('c', 'done') }, service: [P('a', 'done')], complete: true },
      { local: { a: P('a', 'pending'), b: P('b', 'pending') }, service: [P('z', 'pending')], complete: false },
      { local: {}, service: [P('a', 'pending')], complete: true },
      { local: { a: P('a', 'rejected'), b: P('b', 'pending') }, service: [P('b', 'running')], complete: true },
    ].map((c) => ({ ...c, out: store.mergeProposals(c.local, c.service, c.complete) }));

    const subtypes = ['daily_budget', 'error_max_budget_usd', 'error_max_turns', 'aborted', 'success', '', 'error_during_execution'].map(
      (s) => ({ subtype: s, problem: store.problemOfSubtype(s) }),
    );

    const msg = (role: string, status: string, problem?: string) => ({ id: role + status, role, text: role === 'user' ? 'Frage?' : '', lookups: 0, status, ...(problem ? { problem } : {}) });
    const lost = [
      [msg('user', 'done'), msg('assistant', 'error', 'interrupted')],
      [msg('user', 'done'), msg('assistant', 'error', 'offline')],
      [msg('user', 'done'), msg('assistant', 'error', 'server')],
      [msg('user', 'done'), msg('assistant', 'done')],
      [msg('assistant', 'error', 'interrupted')],
      [msg('assistant', 'done'), msg('assistant', 'error', 'interrupted')],
    ].map((messages) => ({ messages, question: store.lostAnswer(messages as never)?.question ?? null }));

    // HTTP answers that are not the expected ones → the problem (status, decide)
    const answers: { status: number; type: string }[] = [];
    for (const status of [200, 400, 401, 403, 404, 409, 410, 413, 429, 500, 501, 502, 503]) {
      for (const type of ['application/json', 'text/html', 'application/json; charset=utf-8']) answers.push({ status, type });
    }
    const problemOf = async (fn: () => Promise<unknown>) => {
      try {
        await fn();
        return null;
      } catch (e) {
        return e instanceof client.AssistantError ? e.problem : 'other';
      }
    };
    const http: { status: number; type: string; status_: string | null; decide: string | null }[] = [];
    for (const a of answers) {
      vi.stubGlobal('fetch', async () => new Response(a.type.startsWith('application/json') ? '{"error":"x"}' : '<html></html>', { status: a.status, headers: { 'content-type': a.type } }));
      const status_ = a.status === 200 && a.type.startsWith('application/json') ? null : await problemOf(() => client.fetchAssistantStatus());
      const decide = a.status === 200 ? null : await problemOf(() => client.decideProposal('p1', 'approve'));
      http.push({ status: a.status, type: a.type, status_, decide });
    }

    // one event of the stream → what the page gets
    const eventInputs = [
      { event: 'text', data: '{"text":"Hallo"}' },
      { event: 'text', data: '{"text":5}' },
      { event: 'tool', data: '{"name":"get_history"}' },
      { event: 'denied', data: '{"name":"call_service"}' },
      { event: 'denied', data: '{}' },
      { event: 'proposal', data: JSON.stringify({ proposal: proposalInputs[0] }) },
      { event: 'proposal', data: '{"proposal":{"id":"x"}}' },
      { event: 'message', data: '{"text":"nein"}' },
      { event: 'text', data: 'kein JSON' },
      { event: 'done', data: '{"ok":true,"subtype":"success","answer":"A","costUsd":"0.25","turns":3,"sessionId":"s1"}' },
      { event: 'done', data: JSON.stringify({ ok: 'yes', subtype: 42, answer: 7, costUsd: 'teuer', proposals: [proposalInputs[1], 'x'], error: 'e' }) },
      { event: 'done', data: '{"ok":false,"subtype":"daily_budget","proposals":"nein"}' },
    ];
    const events: { input: { event: string; data: string }; out: unknown[] }[] = [];
    for (const input of eventInputs) {
      const end = input.event === 'done' ? '' : 'event: done\ndata: {"ok":true}\n\n';
      const body = `event: ${input.event}\ndata: ${input.data}\n\n${end}`;
      vi.stubGlobal('fetch', async () => new Response(body, { status: 200, headers: { 'content-type': 'text/event-stream' } }));
      const out: unknown[] = [];
      await client.askAssistant({ question: 'q', onEvent: (ev) => out.push(ev) });
      // the added `done` of the frame is not part of the case
      events.push({ input, out: input.event === 'done' ? out : out.slice(0, -1) });
    }
    vi.unstubAllGlobals();
    vi.doUnmock('../../../dashboard/src/stores/connectionStore');

    writeJson(join(FIX, 'assistant.json'), { sse, md, proposals, merges, subtypes, lost, http, events });
  });

  it('golden: subscribe_entities', async () => {
    // The library's own reducer (home-assistant-js-websocket processEvent) behind a fake connection: the Swift
    // EntityStore must turn the same compressed messages into the same states.
    const { subscribeEntities } = await import('home-assistant-js-websocket');
    let push: ((ev: unknown) => void) | undefined;
    const conn = {
      haVersion: '2026.11.0',
      connected: true,
      addEventListener() {},
      removeEventListener() {},
      subscribeMessage: async (cb: (ev: unknown) => void) => {
        push = cb;
        return () => {};
      },
    };
    let last: unknown = null;
    subscribeEntities(conn as never, (e) => (last = e));
    await Promise.resolve();
    const events: unknown[] = [
      {
        a: {
          'light.kitchen': { s: 'on', a: { brightness: 180, friendly_name: 'Küche' }, c: 'ctx1', lc: 1781516460.123456 },
          'sensor.power': { s: '412.5', a: { unit_of_measurement: 'W' }, c: { id: 'ctx2', parent_id: 'p', user_id: null }, lc: 1781516400, lu: 1781516455.5 },
          'switch.pump': { s: 'off', a: {}, c: 'ctx3', lc: 1781510000.999 },
        },
      },
      { c: { 'light.kitchen': { '+': { s: 'off', lc: 1781516470.25, c: 'ctx4', a: { brightness: null } } } } },
      { c: { 'sensor.power': { '+': { s: '415', lu: 1781516480.75 } } } },
      { c: { 'light.kitchen': { '-': { a: ['brightness'] } }, 'switch.pump': { '+': { c: { user_id: 'u1' } } } } },
      { c: { 'climate.unknown': { '+': { s: 'heat' } } } },
      { r: ['switch.pump'], a: { 'cover.garage': { s: 'closed', a: { device_class: 'garage' }, c: 'ctx5', lc: 1781516490 } } },
      { c: { 'cover.garage': { '+': { s: 'opening', a: { current_position: 10 }, lc: 1781516500.0005 }, '-': { a: ['device_class'] } } } },
    ];
    const cases = [];
    for (const ev of events) {
      push!(ev);
      cases.push({ event: ev, state: JSON.parse(JSON.stringify(last)) });
    }
    writeJson(join(FIX, 'entities.json'), cases);
  });

  it('golden: settings', () => {
    const D = core.DEFAULT_CUSTOMIZATION;
    const OLD_CHIPS = ['people', 'lights', 'doors', 'alarm', 'media'];
    const OLD_ORDER = ['hero', 'scenes', 'security', 'rooms'];
    const base: core.ScopedState = {
      theme: 'aurora', mode: 'light', appIconHidden: false, language: 'auto', customization: D,
    };
    const synced = { ...D, scryptedUrl: 'https://nvr.example.com', scryptedToken: 'tok-device', maServerUrl: 'http://ma.local:8095', maToken: 'ma-device' };
    const migrated = { ...D, poolChipMigrated: true, garageChipMigrated: true, locksChipMigrated: true, wasteSectionMigrated: true,
      nvrSectionMigrated: true, hintsSectionMigrated: true, nvrOnTopMigrated: true, navOrderV2Migrated: true };

    const hydrate = [
      undefined,
      {},
      { homeChips: OLD_CHIPS, homeSectionOrder: OLD_ORDER, navOrder: ['energy', 'pool', 'overview', 'music'] },
      { homeChips: [], homeSectionOrder: [], navOrder: [] },
      { homeSectionOrder: ['scenes', 'hints', 'energy', 'nvr', 'rooms'] },
      { homeSectionOrder: ['scenes', 'nvr', 'hints'], nvrOnTopMigrated: true },
      { scryptedUrl: 'https://nvr.example.com/endpoint/x/public/?token=abc&x=1', scryptedToken: '' },
      { ...migrated, homeChips: ['people'], homeSectionOrder: ['rooms'] },
      { favorites: ['light.a'], uiStyle: 'glas', unknownKey: 5 },
    ].map((input) => ({ input: input ?? null, out: core.hydrateCustomization(input) }));

    const imports = [
      { cur: synced, raw: { scryptedUrl: 'https://nvr.example.com/', maServerUrl: 'http://ma.local:8095' } },
      { cur: synced, raw: { scryptedUrl: 'https://other.example.com', maServerUrl: 'http://other:8095' } },
      { cur: synced, raw: { scryptedUrl: 'https://other.example.com?token=fromurl', maToken: 'ma-explicit' } },
      { cur: D, raw: { favorites: ['a', 2], entityOrder: { k: ['x', 'y'], bad: [1], worse: 'no' }, roomOrder: 'nope', hiddenRooms: ['r1'] } },
      { cur: D, raw: { scryptedUrl: 123, weatherEntity: null, libraryPlayerId: 7, uiStyle: ['glas'], reduceTransparency: 'yes' } },
      { cur: D, raw: { homeChips: OLD_CHIPS, homeSectionOrder: ['hero', 'security'], navOrder: ['music', 'rooms'] } },
      { cur: D, raw: null },
    ].map((c) => ({ ...c, out: core.importedCustomization(c.cur, c.raw) }));

    const g = (customization: Record<string, unknown>, top: Partial<core.GlobalSettingsPayload> = {}): core.GlobalSettingsPayload => ({
      theme: 'ocean', mode: 'dark', accentHue: 210, appName: 'Haus', appIcon: 'zap', appIconHidden: false,
      customization: customization as core.GlobalSettingsPayload['customization'], ...top,
    });
    const curMigrated: core.ScopedState = { ...base, accentHue: 40, appName: 'Alt', customization: { ...migrated, favorites: ['light.mine'], scryptedToken: 'tok' } };
    const globals = [
      { cur: base, payload: g({ uiStyle: 'glas', glassStrength: 'tinted' }) },
      { cur: curMigrated, payload: g({ homeChips: OLD_CHIPS, homeSectionOrder: OLD_ORDER }) },
      { cur: curMigrated, payload: g({ favorites: ['light.admin'], scryptedToken: 'leak', maToken: 'leak', hiddenRooms: ['x'] }) },
      { cur: curMigrated, payload: g({}, { theme: 'dusk' as never, mode: 'bogus' as never, accentHue: null, appName: null, appIcon: null }) },
      { cur: { ...curMigrated, customization: { ...curMigrated.customization, uiStyle: 'glas' } }, payload: g({ roomOrder: 'bad', navOrder: ['pool'] }) },
    ].map((c) => ({ ...c, out: core.applyGlobalSettings(c.cur, c.payload) }));

    const users = [
      { cur: base, payload: { v: 1, language: 'de', userName: 'Jan', favorites: ['light.a'], libraryPlayerId: 'media_player.k', detailHistoryRange: '7d', editingEnabled: false } },
      { cur: { ...base, userName: 'Alt', language: 'fr' as const }, payload: { language: 'xx', userName: null, favorites: [1, 2] } },
      { cur: { ...base, userName: 'Alt' }, payload: { favorites: 'nope', detailHistoryRange: 30 } },
    ].map((c) => ({ ...c, out: core.applyUserSettings(c.cur, c.payload as Partial<core.UserSettingsPayload>) }));

    const secretsCur = { scryptedToken: 'own', maToken: 'ownma' };
    const shared = [
      { secrets: { scryptedToken: 'shared', maToken: null }, keepOwn: false },
      { secrets: { scryptedToken: 5, maToken: 'm' }, keepOwn: true },
      { secrets: null, keepOwn: true },
      { secrets: null, keepOwn: false },
    ].map((c) => ({ cur: secretsCur, ...c, out: core.sharedSecretsFor(secretsCur, c.secrets as core.SharedSecrets | null, c.keepOwn) }));

    const urls = ['', 'nvr.example.com', 'https://NVR.Example.com:10443/x?token=a', 'http://192.0.2.4:8095', 'not a url', '  https://a.b  ',
      'https://h/p?token=abc', 'https://h/p?x=1&token=a%20b&y=2#frag', 'https://h/p?token=&y=1', 'https://h/?a=1&token=t', '192.0.2.4:8095', 'wss://ma.example/x'];
    const secrets = urls.map((u) => ({ input: u, origin: core.originOf(u), music: core.maOriginOf(u), split: core.splitUrlToken(u) }));

    const st: core.ScopedState = { ...curMigrated, userName: 'Jan', language: 'de', customization: { ...curMigrated.customization, maToken: 'm' } };
    const ex = core.extractGlobal(st);
    const changed = { ...ex, accentHue: 300, customization: { ...ex.customization, uiStyle: 'glas', hiddenRooms: ['a'] } };
    const diff = core.diffGlobal(ex, changed);
    const scope = {
      userKeys: core.USER_CUSTOMIZATION_KEYS, secretKeys: core.SECRET_CUSTOMIZATION_KEYS,
      globalTop: core.GLOBAL_TOP_KEYS, userTop: core.USER_TOP_KEYS, deviceTop: core.DEVICE_TOP_KEYS,
      state: st, extractGlobal: ex, extractUser: core.extractUser(st), extractSecrets: core.extractSecrets(st),
      changed, diff, hasChanges: core.hasChanges(diff), noChanges: core.hasChanges(core.diffGlobal(ex, ex)),
      merged: core.mergeGlobal({ ...ex, mode: 'auto' }, diff),
      validDoc: [
        { doc: { v: 1, rev: 3, activatedAt: 'a', updatedAt: 'b', activatedBy: { id: 'i', name: 'n' }, updatedBy: { id: 'i', name: 'n' },
          settings: ex, userDefaults: { favorites: [], language: 'auto' }, shareSecrets: false }, ok: true },
        { doc: { v: 2 }, ok: false },
        { doc: { v: 1, rev: '3' }, ok: false },
      ].map((c) => ({ doc: c.doc, out: core.isValidGlobalDoc(c.doc) })),
      validUser: [{ v: 1, favorites: [], language: 'de' }, { v: 1, favorites: 'x', language: 'de' }, null]
        .map((doc) => ({ doc, out: core.isValidUserPayload(doc) })),
    };

    const themes = ['aurora', 'sunset', 'ocean', 'forest', 'dusk', 'dawn', 'midnight', 'sage', 'nope', 5, null]
      .map((input) => ({ input, out: core.migrateTheme(input) ?? null }));

    writeJson(join(FIX, 'settings.json'), { defaults: D, hydrate, imports, globals, users, shared, secrets, scope, themes });
    // the tables the Swift port reads at run time (so defaults and scopes are never maintained twice)
    writeJson(join(RES, 'settings.json'), {
      customization: D, themes: core.THEME_NAMES, locales: core.LOCALES, navOrderV2Head: core.NAV_ORDER_V2_HEAD,
      userKeys: core.USER_CUSTOMIZATION_KEYS, secretKeys: core.SECRET_CUSTOMIZATION_KEYS,
      globalTop: core.GLOBAL_TOP_KEYS, userTop: core.USER_TOP_KEYS, deviceTop: core.DEVICE_TOP_KEYS,
    });
  });

  it('golden: frame (nav groups, notifications)', async () => {
    // the frame of the app: sidebar groups, the notifications sheet's order and times. Each
    // from the web's own DOM-free module (the app symbol's id is ported by hand: appIcon.ts pulls in React).
    const { navGroups } = await import('../../../dashboard/src/app/glas/navGroups');
    const { createdMs, newestFirst } = await import('../../../dashboard/src/components/glas/notificationOrder');
    const { relativeTime } = await import('../../../dashboard/src/components/security/roomUtils');
    let seed = 11;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n;
    };
    const shuffle = <T,>(list: readonly T[]): T[] => {
      const a = [...list];
      for (let i = a.length - 1; i > 0; i--) { const j = r(i + 1); [a[i], a[j]] = [a[j]!, a[i]!]; }
      return a;
    };

    const ids = ['overview', 'rooms', 'nvr', 'pool', 'devices', 'automations', 'energy', 'security', 'music', 'scenes',
      'assistant', 'system', 'settings', 'unknown-page'];
    const groups = Array.from({ length: 60 }, () => {
      const order = shuffle(ids).slice(0, 1 + r(ids.length));
      const hidden = shuffle(ids).slice(0, r(6));
      return { order, hidden, out: navGroups(order, hidden) };
    });

    const now = Date.parse(FIXED_NOW);
    const times = [undefined, '', 'garbage', '2026-06-15T08:00:00+00:00', '2026-06-15T08:00:00.123456+00:00',
      '2026-06-15T09:40:30.5+02:00', '2026-06-14T03:00:00Z', '2026-06-15T09:41:00.000Z', '2026-06-15T08:00:00+00:00'];
    const order = Array.from({ length: 40 }, () => {
      const list = Array.from({ length: r(6) }, (_, i) => {
        const createdAt = times[r(times.length)];
        return createdAt === undefined ? { id: `n${i}` } : { id: `n${i}`, createdAt };
      });
      return { list, out: newestFirst(list).map((n) => n.id) };
    });
    const created = times.map((t) => ({ input: t ?? null, ms: createdMs({ createdAt: t }) }));
    // the translator hands back key and count, so the Swift side compares rules, not words
    const tKey = ((key: string, vars?: { count?: number }) => JSON.stringify({ key, count: vars?.count ?? null })) as never;
    const diffs = [-5, 0, 10, 29.4, 29.6, 30, 30.4, 44.5, 59.4, 59.6, 60, 61, 3599, 3600, 7200, 86399, 86400, 172800.5, 1e7];
    const relative = diffs.map((d) => ({ seconds: d, out: JSON.parse(relativeTime(tKey, new Date(now - d * 1000).toISOString())) }));

    writeJson(join(FIX, 'frame.json'), { groups, order, created, relative });
  });

  it('golden: context menu', async () => {
    const { contextActions, contextRights, contextService } = await import('../../../dashboard/src/components/glas/contextActions');
    const domains = ['light', 'switch', 'fan', 'input_boolean', 'scene', 'script', 'button', 'input_button', 'lock', 'cover',
      'climate', 'media_player', 'vacuum', 'sensor', 'binary_sensor', 'person'];
    const actions = [];
    for (const domain of domains) {
      for (const state of ['on', 'off', 'unknown', 'unavailable']) {
        for (const [favorite, canFavorite, canHide] of [[false, false, false], [false, true, false], [true, true, true], [false, false, true]] as const) {
          for (const [roomId, currentRoomId] of [[null, null], ['bath', null], ['bath', 'bath'], ['bath', 'kitchen']] as const) {
            const entityId = `${domain}.x`;
            const out = contextActions({ entityId, state, favorite, canFavorite, canHide, roomId, currentRoomId });
            actions.push({ entityId, state, favorite, canFavorite, canHide, roomId, currentRoomId, out,
              services: out.map((a) => contextService(a, entityId)?.join('.') ?? null) });
          }
        }
      }
    }
    const rights = [];
    for (const managed of [false, true]) {
      for (const isAdmin of [false, true]) {
        rights.push({ managed, isAdmin, out: contextRights({ managed, isAdmin }) });
      }
    }
    writeJson(join(FIX, 'context.json'), { actions, rights });
  });

  it('golden: music', () => {
    // Music Assistant's answers through the web's parsers (musicAssistant.ts): whole, broken and older ones
    const media = (o: Record<string, unknown> = {}) => ({ media_type: 'album', uri: 'spotify://album/1', name: 'Eins', version: '', image: 'https://img.example/1.jpg', favorite: true, ...o });
    const artists = [{ media_type: 'artist', uri: 'a', name: 'Drake' }, { name: 7 }, null, { name: 'Yebba' }];
    const raws: unknown[] = [
      media(), media({ image: '' }), media({ image: null, favorite: null }), media({ media_type: undefined }), media({ version: 'Deluxe' }), media({ artists }),
      media({ artists: [] }), media({ artists: 'x' }), media({ uri: undefined }), media({ name: 3 }), null, 'x', 4,
    ];
    const pageIn: unknown[] = [
      null, 'x', [], {}, { items: 'x' }, { items: raws }, { items: raws, limit: 36, offset: 72, media_type: 'artist' }, { items: [media()], limit: '36', offset: null },
    ];
    const pages = core.MA_MEDIA_TYPES.flatMap((type) => pageIn.map((input) => ({ type, input, out: core.parseMALibraryPage(input, type) })));
    const searchIn: unknown[] = [
      null, [], {}, { albums: 'x' },
      { artists: [media({ media_type: 'artist' })], albums: raws, tracks: raws.slice(3), playlists: [], radio: [media({ media_type: 'radio' })], audiobooks: [], podcasts: [] },
    ];
    const searches = core.MA_MEDIA_TYPES.flatMap((type) => searchIn.map((input) => ({ type, input, out: core.parseMASearchResults(input, type) })));
    const item = (o: Record<string, unknown> = {}) => ({ queue_item_id: 'q1', name: 'Titel', duration: 178, media_item: media({ media_type: 'track', artists }), ...o });
    const queue = (o: Record<string, unknown> = {}) => ({ 'media_player.x': { queue_id: 'RINCON_1', active: true, name: 'Küche', items: 21, shuffle_enabled: true, repeat_mode: 'all', current_index: 4, elapsed_time: 12, current_item: item(), next_item: item({ name: 'Zwei' }), ...o } });
    const queues = [
      null, {}, { 'media_player.y': {} }, { 'media_player.x': null }, { 'media_player.x': {} }, queue(), queue({ repeat_mode: 'one', shuffle_enabled: null }),
      queue({ repeat_mode: 'x', current_index: null, queue_id: null }), queue({ current_item: null, next_item: 'x', items: 0, current_index: 0 }),
      queue({ next_item: item({ name: undefined }) }), queue({ next_item: { name: 'Nur Name', image: 'https://img.example/2.jpg' } }),
      queue({ next_item: item({ media_item: media({ image: '', name: 'Medium' }), image: 'https://img.example/3.jpg' }) }), queue({ next_item: { duration: 3 } }),
    ].map((input) => ({ input, out: core.parseMAQueue(input, 'media_player.x') }));
    const entry = (entity_id: string, platform: string | null, config_entry_id: string | null) => ({ entity_id, platform, config_entry_id });
    const found = [
      [], [entry('media_player.b', 'music_assistant', 'E1'), entry('media_player.a', 'music_assistant', 'E2'), entry('media_player.c', 'sonos', 'S')],
      [entry('media_player.a', 'music_assistant', null)], [entry('media_player.b', 'music_assistant', null), entry('media_player.a', 'music_assistant', 'E2')],
      [entry('button.a', 'music_assistant', 'E1')], [entry('media_player.a', 'sonos', 'S')],
    ].map((entities) => ({ entities, out: core.findMusicAssistant({ areas: [], devices: [], entities } as never) }));
    writeJson(join(FIX, 'music.json'), { pages, searches, queues, found });
  });

  it('golden: automations page', async () => {
    const { applyStoredOrder } = await import('../../../dashboard/src/lib/order');

    let seed = 77;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n;
    };
    const pick = <T,>(list: readonly T[]): T => list[r(list.length)]!;

    type E = { entity_id: string; state: string; attributes: Record<string, unknown> };
    const page = (list: E[], registries: { areas: { area_id: string; name: string }[]; devices: { id: string; area_id: string | null }[]; entities: Record<string, unknown>[] },
      categoryNames: Record<string, string>, order: string[], hidden: string[], filters: { text: string; room: string; category: string }[]) => {
      const items = core.automationItems(list as never, registries as never, categoryNames);
      const groups = (lang: string) => core.automationGroups(items, lang)
        .map(({ id, category, items: own, active }) => ({ id, category, names: own.map((a) => a.name), count: `${active}/${own.length}` }));
      const { total, active, disabled, categories, last } = core.automationSummary(items, 'en');
      return {
        groups: { en: groups('en'), de: groups('de') },
        tafel: [...(last ? ['Last ran', last.name] : []), 'Automations', `${total}`, 'active', `${active}`, 'disabled', `${disabled}`,
          categories === 1 ? 'category' : 'categories', `${categories}`],
        recent: core.recentAutomations(items, 8, 'en').map((a) => a.name),
        sections: applyStoredOrder(['hero', 'activity', ...groups('en').map((g) => g.id)], order).filter((id) => !hidden.includes(id)),
        rooms: core.automationRooms(items, registries as never, 'en'),
        filters: filters.map((f) => ({ ...f, ids: core.matchAutomations(items, f).map((a) => a.id).sort() })),
      };
    };

    const homes = Array.from({ length: 60 }, () => {
      const areas = [{ area_id: 'a1', name: 'Küche' }, { area_id: 'a2', name: 'Ärger' }, { area_id: 'a3', name: 'Bad' }];
      const devices = [{ id: 'd1', area_id: 'a1' }, { id: 'd2', area_id: null }];
      const categoryNames = { c1: 'Heizung Zeitplan', c2: ' Licht ', c3: pick(['Heizung alt', 'Öl', '  ']), c4: 'Heizung (alt)', c5: '🌙', c6: '⭐️' };
      const list: E[] = Array.from({ length: 1 + r(14) }, (_, i) => ({
        entity_id: `automation.${pick(['pool', 'licht_flur', 'x', 'auto_light', 'heizung'])}_${i}`,
        state: pick(['on', 'on', 'on', 'off', 'unavailable']),
        attributes: {
          // every time once: the web leaves equal ones in the order Home Assistant sent them
          last_triggered: r(4) ? new Date(Date.parse(FIXED_NOW) - (r(4000) * 20 + i) * 60000).toISOString().replace('Z', pick(['Z', '123+00:00'])) : pick([null, undefined]),
          ...(r(6) ? { friendly_name: `${pick(['Pool', 'Älter', 'zett', 'Bad'])} ${i}` } : {}),
          ...(r(8) ? {} : { category: 'Security' }),
        },
      }));
      const entities = list.filter(() => r(6)).map((e) => ({
        entity_id: e.entity_id, area_id: pick([null, null, 'a1', 'a2', 'a3', 'gone']), device_id: pick([null, 'd1', 'd2']),
        categories: pick([{}, undefined, { automation: 'c1' }, { automation: 'c2' }, { automation: 'c3' }, { automation: 'c4' }, { automation: 'c5' }, { automation: 'c6' }, { automation: 'nope' }, { script: 'c1' }]),
      }));
      const order = pick([[], ['cat_licht', 'hero'], ['cat_pool', 'activity', 'gone', 'hero']]);
      const hidden = pick([[], ['activity'], ['cat_licht', 'hero']]);
      const filters = Array.from({ length: 8 }, () => ({
        text: pick(['', '', ' POOL ', 'licht', 'heizung', 'älter', 'automation.x', 'nichts']), room: pick(['', '', 'a1', 'a3']), category: pick(['', '', 'Licht', 'Pool', 'Heizung Zeitplan']),
      }));
      const registries = { areas, devices, entities };
      return { entities: list, registries, categoryNames, order, hidden, ...page(list, registries, categoryNames, order, hidden, filters) };
    });
    expect(homes.filter((h) => h.groups.en.some((g) => /_2$/.test(g.id))).length).toBeGreaterThan(3);
    expect(homes.flatMap((h) => h.filters).filter((f) => f.ids.length && (f.text.trim() || f.room || f.category)).length).toBeGreaterThan(60);
    const demoList = Object.values(core.DEMO_ENTITIES).filter((e) => e.entity_id.startsWith('automation.')) as unknown as E[];
    const demo = page(demoList, core.DEMO_REGISTRIES as never, {}, [], [], []);
    writeJson(join(FIX, 'automations.json'), { homes, demo });
  });

  it('golden: devices page', async () => {
    const texts = (lang: string) => JSON.parse(readFileSync(join(CORE, `locales/${lang}.json`), 'utf8')) as Record<string, string>;
    const en = texts('en');
    const translator = (lang: string) => {
      const own = texts(lang);
      return ((key: string, vars?: Record<string, string | number>) => core.translate(own, en, lang as never, key, vars)) as never;
    };
    // the hook reads the app's stores; it gets the case at hand instead
    let state: Record<string, unknown> = {};
    const useStore = Object.assign((sel: (s: unknown) => unknown) => sel(state), { getState: () => state });
    vi.doMock('../../../dashboard/src/stores/entityStore', () => ({ useEntityStore: useStore }));
    vi.doMock('../../../dashboard/src/stores/settingsStore', () => ({ useSettingsStore: useStore }));
    const { createElement } = await import('react');
    const { renderToStaticMarkup } = await import('react-dom/server');
    const { integrationLabel } = await import('../../../dashboard/src/components/devices/deviceMeta');
    const { useSystemHealth } = await import('../../../dashboard/src/ha/useSystemHealth');

    let seed = 41;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n;
    };
    const pick = <T,>(list: readonly T[]): T => list[r(list.length)]!;

    const plain = (x: string) =>
      x.replace(/<[^>]*>/g, '').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&#x27;/g, "'").replace(/&quot;/g, '"').replace(/&amp;/g, '&');

    type Homes = { registries: never; entities: never };
    const page = (home: Homes, hidden: string[], filters: { text: string; room: string; integration: string }[]) => {
      const devices = core.buildDeviceModels(home.registries, home.entities, hidden);
      const search = { en: core.deviceSearch(devices, (id) => integrationLabel(translator('en'), id), 'en'),
        de: core.deviceSearch(devices, (id) => integrationLabel(translator('de'), id), 'de') };
      return {
        hidden, devices, summary: core.summarizeDevices(devices),
        rooms: search.en.rooms, integrations: { en: search.en.integrations, de: search.de.integrations },
        filters: filters.map((f) => ({ ...f, en: search.en.matches(f).map((d) => d.id), de: search.de.matches(f).map((d) => d.id) })),
      };
    };

    // homes with every rule of buildDeviceModels: missing and empty fields, equal counts, hidden, disabled, no state
    const platforms = ['hue', 'mqtt', 'zwave_js', 'homeassistant', 'tuya_local', 'manual_alarm', '', null, undefined];
    const domains = ['light', 'switch', 'sensor', 'binary_sensor', 'number', 'select', 'button', 'climate', 'update', 'camera', 'event'];
    const homes = Array.from({ length: 40 }, () => {
      const areas = [['a1', 'Küche'], ['a2', 'bad'], ['a3', 'Ärger'], ['a4', 'Zimmer 10'], ['a5', 'Zimmer 9']]
        .filter(() => r(5) > 0).map(([area_id, name]) => ({ area_id, name }));
      const area = () => pick(['a1', 'a2', 'a3', 'a4', 'a5', '', null, null, undefined]);
      const devices = Array.from({ length: 2 + r(9) }, (_, i) => ({
        id: `d${i}`, area_id: area(), name: pick(['Lampe', 'lampe', 'Öl', 'Sensor 10', 'Sensor 9', null, undefined]) ?? null,
        name_by_user: pick([null, null, undefined, 'Meine Lampe', '']), manufacturer: pick([null, undefined, 'Signify', 'Aqara']),
        model: pick([null, 'LCT001', 'T1']),
      }));
      const entities: Record<string, unknown> = {};
      const registry = Array.from({ length: r(40) }, (_, i) => {
        const entity_id = `${pick(domains)}.thing_${i}_ab`;
        if (r(8) > 0) entities[entity_id] = { entity_id, state: 'on', attributes: r(3) ? { friendly_name: pick(['Lampe Licht', 'Akku', '']) } : {} };
        return {
          entity_id, device_id: pick([...devices.map((d) => d.id), ...devices.map((d) => d.id), 'gone', null, '']), area_id: area(),
          disabled_by: r(12) ? null : 'user', hidden_by: r(9) ? null : 'user', entity_category: pick([null, null, undefined, 'diagnostic', 'config']),
          platform: pick(platforms), original_name: pick([null, undefined, 'Original', '']),
        };
      });
      const registries = { areas, devices, entities: registry };
      const hidden = registry.filter(() => r(10) === 0).map((e) => e.entity_id);
      const filters = Array.from({ length: 12 }, () => ({
        text: pick(['', '', '  ', 'LAMPE', ' öl ', 'thing_1', 'signify', 'z-wave', 'Alarm', 'küche', 'nichts']),
        room: pick(['', '', 'a1', 'a2', 'a3']), integration: pick(['', '', 'hue', 'mqtt', 'tuya_local']),
      }));
      return { registries, entities, ...page({ registries, entities } as never, hidden, filters) };
    });
    expect(homes.filter((h) => h.devices.length > 3).length).toBeGreaterThan(15);
    expect(homes.flatMap((h) => h.filters).filter((f) => f.en.length && (f.text.trim() || f.room || f.integration)).length).toBeGreaterThan(60);
    const demo = page({ registries: core.DEMO_REGISTRIES, entities: core.DEMO_ENTITIES } as never, [],
      ['', 'hue', 'living', 'temperature', 'sensor.'].map((text) => ({ text, room: '', integration: '' })));
    const labels = ['hue', 'tplink', 'nest', 'zwave_js', 'zha', 'cast', 'generic', 'manual_alarm', 'roborock', 'systemmonitor', 'person',
      'met', 'sun', 'mqtt', 'spotify', 'homeassistant', 'tuya_local', 'hacs', 'x_2_y', 'über_éa', '', null]
      .map((id) => ({ id, en: integrationLabel(translator('en'), id), de: integrationLabel(translator('de'), id) }));

    // what the rows of the device's window offer
    const row = (entity: { entity_id: string; state: string; attributes: Record<string, unknown> }) => {
      const say = (key: string) => (translator('en') as (key: string, vars: object) => string)(`devices.row.${key}`, { name: 'X' });
      const buttons = (...keys: (string | [string, boolean])[]) =>
        keys.map((k) => (typeof k === 'string' ? { label: say(k), enabled: true } : { label: say(k[0]), enabled: k[1] }));
      const steps = () => buttons('decreaseAria', 'increaseAria');
      const c = core.deviceRowControl(entity as never);
      const offers = (): Record<string, unknown> => {
        switch (c.kind) {
          case 'toggle': return { toggle: { on: c.on, label: say('toggleAria') } };
          case 'lock': return { toggle: { on: c.locked, label: say(c.locked ? 'unlockLabel' : 'lockLabel') } };
          case 'climate': return { buttons: steps(), stepper: `${core.formatNumber(c.target, 'en', { maxDecimals: 2 })}°` };
          case 'number': return { buttons: steps(), stepper: core.formatNumber(c.number.value, 'en', { maxDecimals: 3 }) + (c.number.unit ? ` ${c.number.unit}` : '') };
          case 'garage': return { buttons: buttons(['openAria', c.canOpen], ...(c.canStop ? ['stopAria'] : []), ['closeAria', c.canClose]) };
          case 'cover': return { buttons: buttons('openAria', 'stopAria', 'closeAria') };
          case 'media': return { buttons: buttons('previousAria', c.playing ? 'pauseAria' : 'playAria', 'nextAria') };
          case 'vacuum': return { buttons: buttons(c.cleaning ? 'pauseAria' : 'startAria', 'returnToDockAria') };
          case 'choice': return { options: c.options };
          case 'press': return { action: say('pressLabel') };
          case 'activate': return { action: say('activateLabel') };
          case 'run': return { action: say('runLabel') };
          case 'state': return { text: core.formatEntityState(entity as never, 'en', (_domain: string, s: string) => `<${s}>`) };
        }
      };
      return { entity, toggle: null, buttons: [], stepper: null, action: null, text: null, options: null, ...offers() };
    };
    const rowCases: [string, string[], Record<string, unknown>[]][] = [
      ...['light', 'switch', 'fan', 'input_boolean', 'humidifier', 'siren'].map((d): [string, string[], Record<string, unknown>[]] => [d, ['on', 'off', 'unavailable'], [{}]]),
      ['lock', ['locked', 'unlocked', 'locking', 'jammed', 'unavailable'], [{}]],
      ['climate', ['heat', 'off', 'unavailable'], [{ temperature: 21.5 }, { temperature: 21 }, { temperature: null }, {}]],
      ...['number', 'input_number'].map((d): [string, string[], Record<string, unknown>[]] => [d, ['5', '1234.5678', '-3.25', 'unknown', ''],
        [{}, { unit_of_measurement: '%' }, { unit_of_measurement: '', step: '0.1' }]]),
      ['cover', ['open', 'closed', 'opening', 'unavailable'], [{}, { device_class: 'garage' }, { device_class: 'garage', supported_features: 11 }, { device_class: 'gate', supported_features: 3 }]],
      ['media_player', ['playing', 'paused', 'off'], [{}]], ['vacuum', ['cleaning', 'docked'], [{}]],
      ...['select', 'input_select'].map((d): [string, string[], Record<string, unknown>[]] => [d, ['a', 'unknown'], [{ options: ['a', 'b'] }, {}]]),
      ...['button', 'input_button', 'scene', 'script', 'event', 'update'].map((d): [string, string[], Record<string, unknown>[]] => [d, ['unknown', 'off'], [{}]]),
      ['sensor', ['21.55', 'unavailable', 'idle'], [{}, { unit_of_measurement: '°C' }]],
    ];
    const rows = rowCases.flatMap(([d, states, attrs]) => states.flatMap((s) => attrs.map((attributes) => row({ entity_id: `${d}.x`, state: s, attributes }))));

    // the home's health
    const Health = () => createElement('i', null, JSON.stringify(useSystemHealth()));
    const health = Array.from({ length: 300 }, () => {
      const entities: Record<string, unknown> = {};
      const registry: Record<string, unknown>[] = [];
      const add = (entity_id: string, s: string, attributes: Record<string, unknown>, reg?: Record<string, unknown>) => {
        entities[entity_id] = { entity_id, state: s, attributes };
        if (reg) registry.push({ entity_id, ...reg });
      };
      const value = () => pick(['12.5', '40', '75', '76', '80', '81', '90', '91', 'unknown', 'unavailable']);
      const own = { platform: 'systemmonitor' };
      const calm = r(3) === 0;
      const v = () => (calm ? '12' : value());
      if (r(3)) add('sensor.auslastung', v(), {}, { ...own, translation_key: 'processor_use' });
      if (r(3)) add('sensor.speicher', v(), {}, { ...own, translation_key: null, unique_id: 'memory_use_percent' });
      if (r(3)) add('sensor.platte_media', v(), {}, { ...own, translation_key: 'disk_use_percent' });
      if (r(3)) add('sensor.platte', v(), {}, { ...own, translation_key: 'disk_use_percent' });
      if (r(4) === 0) add('sensor.nice_processor_use', v(), {}, own);
      if (r(4) === 0) add('sensor.system_processor_use', v(), {}, own);
      if (r(4) === 0) add('sensor.other_memory_use_percent', '99', {}, { platform: 'other' });
      if (r(3) === 0) add('sensor.akku', pick(['20', '20.5', '5', 'unknown']), { device_class: 'battery' });
      if (r(4) === 0) add('binary_sensor.akku', pick(['5', 'on']), { device_class: 'battery' });
      if (r(3) === 0) add('light.weg', 'unavailable', {});
      const hiddenEntities = ['sensor.akku', 'light.weg', 'sensor.platte'].filter(() => r(5) === 0);
      state = { entities, registries: { areas: [], devices: [], entities: registry }, customization: { hiddenEntities } };
      const out = JSON.parse(plain(renderToStaticMarkup(createElement(Health)))) as Record<string, unknown>;
      return { entities, registry, hidden: hiddenEntities, out };
    });
    expect(new Set(health.map((h) => h.out.titleKey)).size).toBe(6);

    writeJson(join(FIX, 'devices.json'), { homes, demo, labels, rows, health });
    for (const m of ['stores/entityStore', 'stores/settingsStore', 'ha/service', 'components/security/LockConfirm',
      'components/garage/GarageConfirm', 'i18n/useT']) vi.doUnmock(`../../../dashboard/src/${m}`);
    vi.resetModules();
  });

  it('golden: system page', async () => {
    const read = (path: string) => JSON.parse(readFileSync(join(CORE, 'locales', path), 'utf8')) as Record<string, string>;
    const texts = (l: string) => core.withCase(read(`${l}.json`), read(`case/${l}.json`)) as Record<string, string>;
    const en = texts('en');
    const dicts: Record<string, Record<string, string>> = { en, de: texts('de') };
    const { metricText, percentText } = await import('../../../dashboard/src/components/system/systemText');
    const { applyStoredOrder } = await import('../../../dashboard/src/lib/order');

    let seed = 97;
    const r = (n: number) => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return Math.floor(seed / 65536) % n;
    };
    const pick = <T,>(list: readonly T[]): T => list[r(list.length)]!;

    const metrics: [string, string[], string | undefined][] = [
      ['processor_use', ['1', '12.5', '75', '75.4', '76', '90', '91'], '%'], ['processor_temperature', ['47.31', '9.96', '-3'], '°C'],
      ['memory_use_percent', ['45.7', '80', '81', '90.5'], '%'], ['memory_free', ['3215.6', '0', '512'], 'MiB'],
      ['disk_use_percent', ['31', '80', '80.2', '99.6'], '%'], ['disk_free', ['26.6', '99.96', '120.4', '1023'], 'GiB'],
      ['disk_use', ['999.6', '1.2'], 'GB'], ['network_out', ['1234.56', '0.25'], 'MiB'], ['throughput_network_in', ['1.44', '88.8'], 'MB/s'],
      ['ipv4_address', ['192.0.2.7'], undefined], ['last_boot', ['2026-06-10T06:12:00+00:00', '2026-06-15T04:00:00+00:00', '2026-06-15T09:30:00+00:00'], undefined],
      ['load_1m', ['0.42', '12'], undefined], ['swap_use_percent', ['0', '100.4'], '%'], ['cpu_pressure_some', ['1.05'], '%'], ['fan_speed', ['1200'], 'rpm'],
    ];
    const homes = Array.from({ length: 90 }, () => {
      const entities: Record<string, unknown> = {};
      const registry: Record<string, unknown>[] = [];
      const devices = [{ id: 'monitor', name: 'System_Monitor', name_by_user: pick([null, null, 'Server']) }];
      const at = new Date(FIXED_NOW).toISOString();
      const add = (entity_id: string, state: string, attributes: Record<string, unknown>) => {
        entities[entity_id] = { entity_id, state, attributes, last_changed: at, last_updated: at };
      };
      for (const [key, values, unit] of metrics) {
        if (r(3) === 0) continue;
        const id = `sensor.${pick(['server', 'system_monitor'])}_${key}`;
        const full = pick([`System Monitor ${key}`, `System_Monitor ${key} x`, `Server ${key}`, 'System Monitor', key]);
        add(id, r(9) === 0 ? pick(['unavailable', 'unknown']) : pick(values), { ...(r(9) ? { friendly_name: full } : {}), ...(unit ? { unit_of_measurement: unit } : {}) });
        registry.push({ entity_id: id, platform: 'systemmonitor', device_id: 'monitor', ...pick([{ translation_key: key }, { translation_key: null, unique_id: key }]) });
      }
      for (let i = r(7); i > 0; i--) {
        add(`sensor.akku_${i}`, pick(['5', '10', '10.5', '20', '20.4', '25', '26', '50', '50.6', '99.5', '104', 'unknown', 'unavailable']),
          { device_class: 'battery', ...(r(6) ? { friendly_name: pick(['Hallway Motion Battery', 'Battery', 'battery_level x', 'Akku Tür', 'My batteryless thing']) } : {}) });
      }
      const hidden = ['sensor.akku_1', 'sensor.akku_3'].filter(() => r(4) === 0);
      const registries = { areas: [], devices, entities: registry };

      const own = core.systemMetrics(entities as never, registries as never, Date.parse(FIXED_NOW));
      const tafel = core.systemTafel(entities as never, registries as never);
      const batteries = core.deviceBatteries(entities as never, registries as never, { hidden, locale: 'en' });
      const known = batteries.filter((b) => b.charge !== null);
      const show = (l: string) => {
        const t = (key: string, vars?: Record<string, string | number>) => core.translate(dicts[l]!, en, l as never, key, vars);
        return {
          rings: [t(`system.hero.status.${tafel.level}`), ...tafel.gauges.map((g) => t(`system.hero.chip.${g.kind}`) + percentText(g.value, l)),
            ...(tafel.gauges.length ? [] : [t('system.hero.noMetrics')])],
          names: own.map((m) => m.name), values: own.map((m) => metricText(m, t as never, l)),
        };
      };
      const ids = core.systemCardOrder(1).filter((id) =>
        id === 'system_monitor' ? own.some((m) => m.value.kind !== 'missing') : id !== 'batteries' || known.length > 0);
      const order = pick([null, [], ['batteries', 'system_hero'], ['gone', 'activity', 'system_monitor', 'activity']]);
      const hiddenCards = pick([[], [], ['activity'], ['system_hero', 'batteries']]);
      return {
        entities, registries, hidden, health: tafel.level, en: show('en'), de: show('de'), low: batteries.filter((b) => b.low).length,
        bars: own.flatMap((m) => (m.percent === null ? [] : [{ tone: core.metricLoad(m.percent), width: m.percent }])),
        batteries: { ids: known.map((b) => b.id), names: known.map((b) => b.name), percents: known.map((b) => b.percent), tones: known.map((b) => b.level) },
        order, hiddenCards, cards: applyStoredOrder(ids, order as never).filter((id) => !hiddenCards.includes(id)), editing: applyStoredOrder(ids, order as never),
      };
    });
    expect(new Set(homes.map((h) => h.health))).toEqual(new Set(['healthy', 'warning', 'critical', 'unknown']));
    expect(homes.flatMap((h) => h.batteries.names).length).toBeGreaterThan(150);
    expect(homes.flatMap((h) => h.de.values).length).toBeGreaterThan(700);
    writeJson(join(FIX, 'system.json'), { homes });
  });
});

// ---------------------------------------------------------------------------------------------------------------
// Lucide nodes → SVG path data (so Swift needs one path parser only)
// ---------------------------------------------------------------------------------------------------------------

function n(a: Record<string, string>, k: string): number {
  const v = Number(a[k] ?? 0);
  if (!Number.isFinite(v)) throw new Error(`bad ${k}`);
  return v;
}

function toPath(tag: string, a: Record<string, string>): string {
  switch (tag) {
    case 'path':
      return a.d ?? '';
    case 'line':
      return `M${n(a, 'x1')} ${n(a, 'y1')}L${n(a, 'x2')} ${n(a, 'y2')}`;
    case 'polyline':
    case 'polygon': {
      const pts = (a.points ?? '').trim().split(/[\s,]+/).map(Number);
      let d = '';
      for (let i = 0; i + 1 < pts.length; i += 2) d += `${i === 0 ? 'M' : 'L'}${pts[i]} ${pts[i + 1]}`;
      return tag === 'polygon' ? d + 'Z' : d;
    }
    case 'circle': {
      const cx = n(a, 'cx'), cy = n(a, 'cy'), r = n(a, 'r');
      return `M${cx - r} ${cy}A${r} ${r} 0 1 0 ${cx + r} ${cy}A${r} ${r} 0 1 0 ${cx - r} ${cy}Z`;
    }
    case 'ellipse': {
      const cx = n(a, 'cx'), cy = n(a, 'cy'), rx = n(a, 'rx'), ry = n(a, 'ry');
      return `M${cx - rx} ${cy}A${rx} ${ry} 0 1 0 ${cx + rx} ${cy}A${rx} ${ry} 0 1 0 ${cx - rx} ${cy}Z`;
    }
    case 'rect': {
      const x = n(a, 'x'), y = n(a, 'y'), w = n(a, 'width'), h = n(a, 'height');
      const rx = Math.min(a.rx !== undefined ? n(a, 'rx') : a.ry !== undefined ? n(a, 'ry') : 0, w / 2);
      const ry = Math.min(a.ry !== undefined ? n(a, 'ry') : rx, h / 2);
      if (rx === 0 || ry === 0) return `M${x} ${y}H${x + w}V${y + h}H${x}Z`;
      return `M${x + rx} ${y}H${x + w - rx}A${rx} ${ry} 0 0 1 ${x + w} ${y + ry}V${y + h - ry}A${rx} ${ry} 0 0 1 ${x + w - rx} ${y + h}`
        + `H${x + rx}A${rx} ${ry} 0 0 1 ${x} ${y + h - ry}V${y + ry}A${rx} ${ry} 0 0 1 ${x + rx} ${y}Z`;
    }
    default:
      throw new Error(`unsupported Lucide element <${tag}>`);
  }
}
