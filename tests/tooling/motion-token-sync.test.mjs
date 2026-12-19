import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../..', import.meta.url));

function extractCssVarDeclaration(css, name) {
  const escaped = name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const match = css.match(new RegExp(`(${escaped}\\s*:\\s*[^;]+;)`));
  assert.ok(match, `Missing CSS declaration for ${name}`);
  return match[1];
}

function extractRuleBlock(css, headerPattern) {
  const match = css.match(headerPattern);
  assert.ok(match, `Missing CSS block matching ${headerPattern}`);
  return match[0].replace(/\s+/g, ' ').trim();
}

const IGNORED_DIRS = new Set([
  '.dart_tool',
  '.data',
  '.git',
  '.gradle',
  '.idea',
  '.local',
  '.turbo',
  '.vscode',
  'build',
  'coverage',
  'dist',
  'docs',
  'node_modules',
  'playwright-report',
  'test-results',
]);

const BINARY_EXTENSIONS = new Set([
  '.avif',
  '.eot',
  '.gif',
  '.gz',
  '.ico',
  '.jar',
  '.jpeg',
  '.jpg',
  '.otf',
  '.pdf',
  '.png',
  '.svg',
  '.ttf',
  '.webp',
  '.woff',
  '.woff2',
  '.zip',
]);

async function walkFiles(dir) {
  const entries = await readdir(dir, { withFileTypes: true });
  const files = [];
  for (const entry of entries) {
    if (IGNORED_DIRS.has(entry.name)) continue;
    const fullPath = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      files.push(...(await walkFiles(fullPath)));
    } else if (entry.isFile()) {
      if (BINARY_EXTENSIONS.has(path.extname(entry.name).toLowerCase())) continue;
      files.push(fullPath);
    }
  }
  return files;
}

test('editor-host editor.css mirrors theme.css spring and micro-timing tokens verbatim and syncs block-target-flash', async () => {
  const themeCss = await readFile(path.join(root, 'packages/ui/src/kit/theme.css'), 'utf8');
  const editorCss = await readFile(path.join(root, 'apps/editor-host/public/editor.css'), 'utf8');
  const prosemirrorCss = await readFile(path.join(root, 'apps/web/src/features/editor/editor-prosemirror.css'), 'utf8');

  const mirroredVars = [
    '--da-spring-tactile-dur',
    '--da-spring-tactile',
    '--da-spring-snappy-dur',
    '--da-spring-snappy',
    '--da-spring-fluid-dur',
    '--da-spring-fluid',
    '--da-spring-bouncy-dur',
    '--da-spring-bouncy',
    '--da-dur-fast',
    '--da-dur-overlay',
  ];

  for (const varName of mirroredVars) {
    const themeDecl = extractCssVarDeclaration(themeCss, varName);
    const editorDecl = extractCssVarDeclaration(editorCss, varName);
    assert.equal(editorDecl, themeDecl, `${varName} drifted between theme.css and editor.css`);
  }

  assert.match(editorCss, /\.block-target-flash\s*\{[^}]*animation:\s*block-target-flash\s+1500ms\s+ease-out\s+both;/);
  assert.match(
    prosemirrorCss,
    /\.block-target-flash\s*\{[^}]*animation:\s*block-target-flash\s+1500ms\s+ease-out\s+both;/,
  );

  const editorKeyframes = extractRuleBlock(
    editorCss,
    /@keyframes\s+block-target-flash\s*\{[\s\S]*?100%\s*\{[^}]*\}\s*\}/,
  );
  const webKeyframes = extractRuleBlock(
    prosemirrorCss,
    /@keyframes\s+block-target-flash\s*\{[\s\S]*?100%\s*\{[^}]*\}\s*\}/,
  );
  assert.equal(editorKeyframes, webKeyframes, 'block-target-flash keyframes drifted between editor.css and web');
});

test('repo has zero legacy motion dependencies, hooks, CSS tokens, or bare Flutter showDialog calls', async () => {
  const selfPath = path.join(root, 'tests/tooling/motion-token-sync.test.mjs');
  const files = await walkFiles(root);
  const forbiddenRepoTokens = [
    'tw-animate-css',
    '--ease-dm',
    '--dm-r-card',
    '--dm-r-box',
    'use-content-arrival',
    'use-media-query',
  ];
  const forbiddenSrcMotionTokens = [
    'da-overlay-in',
    'da-overlay-out',
    'da-check-pop',
    'da-content-enter',
    'da-panel-enter',
    'da-surface-exit',
    '--da-dur-tab',
    '--da-dur-panel',
    '--da-dur-shared',
    '--da-ease-out',
  ];

  const violations = [];
  for (const file of files) {
    if (file === selfPath) continue;
    const rel = path.relative(root, file).replaceAll(path.sep, '/');
    const content = await readFile(file, 'utf8');

    for (const token of forbiddenRepoTokens) {
      if (content.includes(token)) {
        violations.push(`${rel}: contains forbidden legacy token "${token}"`);
      }
    }

    if (
      rel.startsWith('packages/ui/src/') ||
      rel.startsWith('apps/web/src/') ||
      rel.startsWith('apps/browser-extension/src/')
    ) {
      for (const token of forbiddenSrcMotionTokens) {
        if (content.includes(token)) {
          violations.push(`${rel}: contains removed transitional motion token "${token}"`);
        }
      }
    }

    if (
      rel.startsWith('apps/flutter_client/lib/') &&
      rel !== 'apps/flutter_client/lib/ui/core/da_overlay.dart' &&
      /\bshowDialog\s*\(/.test(content)
    ) {
      violations.push(`${rel}: contains bare showDialog( call outside da_overlay.dart`);
    }
  }

  assert.deepEqual(violations, []);
});
