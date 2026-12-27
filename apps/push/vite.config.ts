import { resolve } from 'node:path';
import { defineConfig } from 'vitest/config';

// One file for the server: core, Sentinel's client and the texts are inside, so the container needs only Node.
export default defineConfig({
  // core from its source, as in the dashboard: no build of core needed first, never an old one
  resolve: { alias: [{ find: /^@hapulse\/core$/, replacement: resolve(import.meta.dirname, '../../packages/core/src/index.ts') }] },
  build: { ssr: 'src/serve.ts', target: 'node22', outDir: 'dist', emptyOutDir: true, minify: false },
  ssr: { noExternal: true },
  test: { environment: 'node' },
});
