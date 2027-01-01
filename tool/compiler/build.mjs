import { execFileSync } from 'node:child_process';
import { copyFileSync, mkdirSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, '../..');
const outDir = resolve(root, 'web/compiler');
mkdirSync(outDir, { recursive: true });

execFileSync(
  resolve(here, 'node_modules/.bin/esbuild'),
  [
    resolve(here, 'bridge-entry.js'),
    '--bundle',
    '--format=iife',
    '--target=es2022',
    '--define:global=globalThis',
    '--alias:blake3-wasm/browser.js=' + resolve(here, 'blake3-disabled.js'),
    '--outfile=' + resolve(outDir, 'bridge.js'),
  ],
  { stdio: 'inherit' },
);
copyFileSync(
  resolve(here, 'node_modules/@siglum/engine/src/worker.js'),
  resolve(outDir, 'worker.js'),
);
console.log('Built web/compiler/bridge.js and web/compiler/worker.js');
