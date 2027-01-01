/** [fork] Every page has its grey shapes for a cold start, in the web and in the app (docs/GLAS-DESIGN.md §7.37). */
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

const read = (path: string) => readFileSync(fileURLToPath(new URL(path, import.meta.url)), 'utf8');
const keys = (text: string) => [...text.matchAll(/(?:^|[\s,{])'?([a-z]+)'?: /gm)].map((m) => m[1]!);
const between = (text: string, from: string, to: string) => text.slice(text.indexOf(from) + from.length, text.indexOf(to, text.indexOf(from)));

describe('a page before the home has answered', () => {
  const source = read('../src/app/PageWaiting.tsx');
  const routes = [...new Set([...read('../src/app/Router.tsx').matchAll(/<Route path="\/([a-z]+)[^"]*" element={<(?!Onboarding|AuthCallback)/g)].map((m) => m[1]!))]
    .filter((page) => page !== 'room'); // below the overview: belowOf

  it('has a title and shapes for every page', () => {
    expect(routes.length).toBeGreaterThan(9);
    expect(keys(between(source, 'const TITLES: Record<string, TKey> = {', '};'))).toEqual(expect.arrayContaining(routes));
    expect(keys(between(source, 'const SHAPES: Record<string, () => ReactNode> = {', '\n};'))).toEqual(expect.arrayContaining(routes));
  });
});
