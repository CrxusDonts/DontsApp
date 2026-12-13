import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { test } from 'node:test';

const root = new URL('../../dist/', import.meta.url);
test('MV3 distributable contains local ES module worker, CSP-safe popup and exact icon sizes', async () => {
  const manifest = JSON.parse(await readFile(new URL('manifest.json', root), 'utf8'));
  assert.equal(manifest.background.type, 'module');
  const worker = await readFile(new URL(manifest.background.service_worker, root), 'utf8');
  assert(!worker.includes('node:crypto'));
  assert(!worker.includes('__vite-browser-external'));
  assert(!worker.includes('eval('));
  const html = await readFile(new URL(manifest.action.default_popup, root), 'utf8');
  assert(!/<script(?![^>]*src=)/.test(html));
  assert(!/https?:\/\//.test(html));
  for (const [size, path] of Object.entries(manifest.icons)) {
    const png = await readFile(new URL(path, root));
    assert.equal(png.subarray(1, 4).toString(), 'PNG');
    assert.equal(png.readUInt32BE(16), Number(size));
    assert.equal(png.readUInt32BE(20), Number(size));
  }
  assert.equal(manifest.content_security_policy.extension_pages, "script-src 'self'; object-src 'self'");
  for (const file of await readdir(new URL('assets/', root))) {
    if (file.endsWith('.js')) {
      const js = await readFile(new URL(join('assets', file), root), 'utf8');
      assert(!/["'`]node:[a-z]/.test(js));
      assert(!js.includes('__vite-browser-external'));
    }
    if (file.endsWith('.css')) {
      const css = await readFile(new URL(join('assets', file), root), 'utf8');
      assert(/html,body\{[^}]*width:380px/.test(css), 'popup stylesheet must declare explicit 380px root width');
      assert(!/html,body\{[^}]*vw/.test(css), 'popup stylesheet must not clamp root width with vw');
    }
  }
});
