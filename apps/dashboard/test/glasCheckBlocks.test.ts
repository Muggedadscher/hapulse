// The browser checks (scripts/glas-shots.cjs checks) run in parts at the same time. Nothing may get lost on the way: a
// part without a result, a part nobody checks and a name that does not exist must show.
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterAll, describe, expect, it } from 'vitest';

const { blocks, unitsOf, merge, runUnits } = createRequire(import.meta.url)('../scripts/glas-checks-blocks.cjs');

type Out = Record<string, unknown>;

async function run(out: Out, opts: object, how?: object, fn?: (has: (p: string) => boolean) => void) {
  const { block, done } = blocks('x', out, opts);
  await block('xOne', async () => { out.xOneOk = true; });
  await block('xTwo', async (has: (p: string) => boolean) => {
    if (fn) fn(has);
    else out.xTwo = ['a', 'b'].filter(has);
    out.xTwoOk = true;
  }, how ?? { parts: ['a', 'b'] });
  return done() as boolean;
}

describe('blocks', () => {
  it('lists every block without running it', async () => {
    const out: Out = {};
    const list: { name: string }[] = [];
    await run(out, { list });
    expect(list.map((b) => b.name)).toEqual(['xOne', 'xTwo']);
    expect(out).toEqual({});
    expect(unitsOf(list, []).map((u: { id: string }) => u.id)).toEqual(['xOne', 'xTwo:a', 'xTwo:b']);
    expect(unitsOf(list, ['xTwo']).map((u: { id: string }) => u.id)).toEqual(['xTwo:a', 'xTwo:b']);
    expect(() => unitsOf(list, ['xTwo:c'])).toThrow(/no such block/);
  });

  it('runs what --only names', async () => {
    const all: Out = {};
    expect(await run(all, {})).toBe(true);
    expect(all).toMatchObject({ xOneOk: true, xTwo: ['a', 'b'] });
    const one: Out = {};
    expect(await run(one, { only: ['xTwo:b'] })).toBe(true);
    expect(one).toEqual({ xTwo: ['b'], xTwoOk: true, xPageErrors: [] });
  });

  it('is red for a part that is not listed and for a listed one without a check', async () => {
    const unlisted: Out = {};
    expect(await run(unlisted, {}, { parts: ['a'] }, (has) => { has('a'); has('b'); })).toBe(false);
    expect(unlisted.xTwoError).toMatch(/"b" is not in its list/);
    const unused: Out = {};
    expect(await run(unused, {}, { parts: ['a', 'b'] }, (has) => { has('a'); })).toBe(false);
    expect(unused.xTwoError).toMatch(/no check for the part b/);
  });
});

it('merges results without losing one', () => {
  expect(merge({ r: { a: 1 }, list: ['x'], n: 2, xOk: true, s: 'p' }, { r: { b: 2 }, list: ['y'], n: 3, xOk: false, s: 'q' }))
    .toEqual({ r: { a: 1, b: 2 }, list: ['x', 'y'], n: 5, xOk: false, s: ['p', 'q'] });
});

describe('runUnits', () => {
  const dir = mkdtempSync(join(tmpdir(), 'glas-blocks-'));
  afterAll(() => rmSync(dir, { recursive: true, force: true }));
  const script = join(dir, 'unit.cjs');
  // stands in for glas-shots.cjs: answers by the name behind --only
  writeFileSync(script, `const id = process.argv[process.argv.indexOf('--only') + 1];
    const say = (o, code) => { console.log(JSON.stringify(o)); process.exit(code); };
    if (id === 'good') say({ ok: true, goodOk: true }, 0);
    if (id === 'red') say({ ok: false, redOk: false }, 1);
    if (id === 'silent') say({ ok: true }, 0);
    process.exit(2);`);
  const go = (...ids: string[]) =>
    runUnits({ script, url: 'http://x', jobs: 2, units: ids.map((id) => ({ part: 'x', name: id, id, alone: false })) });

  it('is green only when every unit is', async () => {
    expect(await go('good')).toEqual({ ok: true, out: { goodOk: true } });
    expect(await go('good', 'red')).toEqual({ ok: false, out: { goodOk: true, redOk: false } });
  });

  it('is red when a unit says nothing about its block or dies', async () => {
    const { ok, out } = await go('good', 'silent', 'dies');
    expect(ok).toBe(false);
    expect(out.unitsMissing).toEqual(['silent: exit 0', 'dies: exit 2']);
  });
});
