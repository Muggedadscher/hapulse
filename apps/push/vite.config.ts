import { defineConfig } from 'vitest/config';

// One file for the server: core, Sentinel's client and the texts are inside, so the container needs only Node.
export default defineConfig({
  build: { ssr: 'src/serve.ts', target: 'node22', outDir: 'dist', emptyOutDir: true, minify: false },
  ssr: { noExternal: true },
  test: { environment: 'node' },
});
