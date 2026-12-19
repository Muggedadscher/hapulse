import { describe, expect, it } from 'vitest';
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';

// [fork] Guard for the cost of `:has()`. Chromium keeps ONE invalidation set for all `:has()` rules of a page. A rule
// whose styled element (after the `:has()`) has no class, id or attribute of its own — `.card:has(.x) > :first-child` —
// turns that set into "everything", and from then on every small change any `:has()` rule looks at (the tab bar
// shrinking, a menu opening) restyles the whole page: 500 ms each on a Fire HD 8, 16 ms without such rules.

const SRC = join(__dirname, '../src');
const PACKAGE = join(__dirname, '../../../node_modules/@sentinel-nvr/web/dist/ui');

const files = (dir: string): string[] => readdirSync(dir).flatMap((name) => {
  const p = join(dir, name);
  return statSync(p).isDirectory() ? files(p) : name.endsWith('.css') ? [p] : [];
});

/** Split at `sep` characters outside of brackets. */
function split(s: string, sep: RegExp): string[] {
  const out: string[] = [];
  let depth = 0, cur = '';
  for (const ch of s) {
    if (ch === '(' || ch === '[') depth++;
    if (ch === ')' || ch === ']') depth--;
    if (depth === 0 && sep.test(ch)) { out.push(cur); cur = ''; } else cur += ch;
  }
  return [...out, cur].map((x) => x.trim()).filter(Boolean);
}

/** The compound without pseudo-classes that name nothing: `:not(…)`, `:has(…)`, `:first-child`, `:hover`. */
function names(compound: string): boolean {
  let s = compound, before = '';
  while (s !== before) { before = s; s = s.replace(/:(?:not|has)\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)/g, ''); }
  return /[.#[]/.test(s);
}

/** Selectors with a `:has()` before the styled element, whose styled element names no class, id or attribute. */
export function costly(css: string): string[] {
  return [...css.replace(/\/\*[\s\S]*?\*\//g, '').matchAll(/([^{};]+)\{/g)]
    .map((m) => m[1]!.trim())
    .filter((head) => !head.startsWith('@') && head.includes(':has('))
    .flatMap((head) => split(head, /,/))
    .filter((sel) => {
      const parts = split(sel, /[\s>+~]/);
      return parts.slice(0, -1).some((p) => p.includes(':has(')) && !names(parts.at(-1)!);
    });
}

describe(':has() rules stay cheap', () => {
  it('finds the pattern', () => {
    expect(costly('.a:has(.b) > :first-child{}')).toHaveLength(1);
    expect(costly('.a:not(:has(.b)) > :first-child:hover, .c{}')).toHaveLength(1);
    expect(costly('.a:has(.b) + span{}')).toHaveLength(1);
    expect(costly('@media (x){ .a:has(> .b) > *{} }')).toHaveLength(1);
    expect(costly('.a:has(.b) > .c:first-child{} .a > :not(:has(.b)){} .a > :first-child{}')).toEqual([]);
  });

  it('no stylesheet of the app or the package uses it', () => {
    const bad = [...files(SRC), ...files(PACKAGE)]
      .flatMap((f) => costly(readFileSync(f, 'utf8')).map((s) => `${relative(SRC, f)}: ${s.replace(/\s+/g, ' ')}`));
    expect(bad).toEqual([]);
  });

  it('no :has() looks at inline styles (they change on every frame)', () => {
    const bad = [...files(SRC), ...files(PACKAGE)]
      .filter((f) => /:has\([^{}]*\[style/.test(readFileSync(f, 'utf8').replace(/\/\*[\s\S]*?\*\//g, '')));
    expect(bad).toEqual([]);
  });
});
