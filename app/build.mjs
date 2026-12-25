import esbuild from 'esbuild';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.dirname(fileURLToPath(import.meta.url));
const src = path.join(root, 'src');
const dist = path.join(root, 'dist');
fs.mkdirSync(dist, { recursive: true });

const result = await esbuild.build({
  entryPoints: [path.join(src, 'main.js')],
  bundle: true,
  minify: true,
  format: 'iife',
  target: ['safari16'],
  write: false,
  legalComments: 'none',
  logLevel: 'warning',
  define: { 'process.env.NODE_ENV': '"production"' },
});

const js = result.outputFiles[0].text;
const previewCss = fs.readFileSync(path.join(src, 'preview.css'), 'utf8');
const appCss = fs.readFileSync(path.join(src, 'app.css'), 'utf8');
let html = fs.readFileSync(path.join(src, 'index.html'), 'utf8');

if (!html.includes('/*__PREVIEW_CSS__*/') || !html.includes('/*__APP_CSS__*/') || !html.includes('/*__APP_JS__*/')) {
  throw new Error('index.html placeholders missing');
}

html = html
  .replace('/*__PREVIEW_CSS__*/', () => previewCss)
  .replace('/*__APP_CSS__*/', () => appCss)
  .replace('/*__APP_JS__*/', () => js.replace(/<\/script/gi, '<\\/script'));

fs.writeFileSync(path.join(dist, 'index.html'), html);
console.log(`built dist/index.html — ${(html.length / 1024 / 1024).toFixed(2)} MB (js ${(js.length / 1024 / 1024).toFixed(2)} MB)`);
