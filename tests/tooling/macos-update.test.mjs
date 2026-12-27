import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { generateKeyPairSync } from 'node:crypto';
import {
  closeSync,
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  openSync,
  readFileSync,
  renameSync,
  rmSync,
  statSync,
  writeFileSync,
  writeSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, join, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

import { compareTree, previousRelease, releases } from '../../apps/flutter_client/scripts/macos_delta.mjs';
import { prepareAppcast, renderAppcast } from '../../apps/flutter_client/scripts/prepare_macos_appcast.mjs';

const client = fileURLToPath(new URL('../../apps/flutter_client/', import.meta.url));
const scripts = join(client, 'scripts');
const bin = join(client, 'build/macos/SourcePackages/artifacts/sparkle/Sparkle/bin');

function scratch(t) {
  const root = mkdtempSync(join(tmpdir(), 'dontsapp-update-test-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  return root;
}

test('one appcast item offers a full update and only targets the exact source build for the delta', () => {
  const full = { filename: 'DontsApp-1.3.1-macos.zip', length: 6000, signature: 'zip-signature' };
  const options = {
    version: '1.3.1',
    build: '207',
    minimumOS: '14.0',
    full,
    notes: '## 修复 **输入**\n\n- <script> & ]]> 仍是文字',
  };
  const delta = {
    from: '201',
    filename: 'DontsApp-1.3.1-macos-from-201.delta',
    length: 100,
    signature: 'delta-signature',
    sparkleSize: 4321,
    locales: 'fr,zh-Hans',
  };
  const xml = renderAppcast({ ...options, delta });
  const url = `${releases}/download/flutter-macos-v1.3.1/`;
  assert.ok(xml.includes(`<enclosure url="${url}${full.filename}" length="6000"`));
  assert.ok(xml.includes(`<enclosure url="${url}${delta.filename}" length="100"`));
  assert.match(
    xml,
    /<sparkle:version>207<\/sparkle:version>[\s\S]*edSignature="zip-signature"[\s\S]*<sparkle:deltas>[\s\S]*edSignature="delta-signature" sparkle:deltaFrom="201"/,
  );
  assert.match(xml, /sparkle:deltaFromSparkleExecutableSize="4321" sparkle:deltaFromSparkleLocales="fr,zh-Hans"/);
  assert.match(xml, /<strong>输入<\/strong>/);
  assert.doesNotMatch(xml, /<script>/);
  assert.equal(xml.match(/<item>/g)?.length, 1);
  const fallback = renderAppcast(options);
  assert.ok(fallback.includes(full.filename));
  assert.doesNotMatch(fallback, /delta/);
});

test('a stable release pins Latest, handles a missing baseline ZIP and refuses a changed Latest', t => {
  const root = scratch(t);
  const previous = 'flutter-macos-v1.0.0';
  const archive = 'DontsApp-1.0.0-macos.zip';
  const gh = join(root, 'gh');
  writeFileSync(
    gh,
    `#!/bin/bash
set -euo pipefail
if [[ "$1" == api ]]; then
  printf '%s\\t%s\\n' "$RELEASE_ID" "$STABLE_TAG"
  exit
fi
[[ "$1" == release && "$2" == download && "$3" == "$STABLE_TAG" && "$6" == --pattern ]]
if [[ "$7" == appcast.xml ]]; then
  if [[ "$8" == --dir ]]; then
    printf '%s' "$FEED" > "$9/appcast.xml"
  else
    printf '%s' "$FEED"
  fi
else
  [[ "$7" == "${archive}" && "$8" == --output ]]
  printf '%s' "$PAYLOAD" > "$9"
  [[ "$PAYLOAD" == complete ]]
fi
`,
    { mode: 0o755 },
  );
  const env = {
    PATH: `${root}:${process.env.PATH}`,
    GITHUB_REPOSITORY: 'CrxusDonts/DontsApp',
    GITHUB_REF_NAME: 'flutter-macos-v1.0.1',
    GITHUB_OUTPUT: join(root, 'out'),
    RUNNER_TEMP: root,
    RELEASE_ID: '31',
    STABLE_TAG: previous,
    FEED: 'snapshot',
    PAYLOAD: 'partial',
  };
  const run = (command, overrides = {}) =>
    execFileSync('bash', [join(scripts, 'macos_update_source.sh'), command], {
      env: { ...env, ...overrides },
      encoding: 'utf8',
      stdio: 'pipe',
    });
  assert.match(run('fetch'), /full update/);
  const pinned = readFileSync(env.GITHUB_OUTPUT, 'utf8').trim().slice('previous='.length);
  assert.equal(basename(pinned), previous);
  assert.equal(readFileSync(join(pinned, 'appcast.xml'), 'utf8'), 'snapshot');
  assert.equal(existsSync(join(pinned, archive)), false);
  run('check');
  for (const fullOnly of [false, true]) {
    const working = scratch(t);
    const overrides = {
      RUNNER_TEMP: working,
      GITHUB_OUTPUT: join(working, 'out'),
      PAYLOAD: 'complete',
      FULL_ONLY: String(fullOnly),
    };
    run('fetch', overrides);
    const directory = readFileSync(overrides.GITHUB_OUTPUT, 'utf8').trim().slice('previous='.length);
    if (fullOnly) assert.equal(existsSync(join(directory, archive)), false);
    else assert.equal(readFileSync(join(directory, archive), 'utf8'), 'complete');
    run('check', overrides);
  }
  for (const change of [
    { RELEASE_ID: '32' },
    { FEED: 'changed' },
    { STABLE_TAG: 'flutter-macos-v1.0.2' },
    { STABLE_TAG: 'android-v1.0.0' },
    { GITHUB_REF_NAME: previous },
  ]) {
    assert.throws(() => run('check', change));
  }
});

const app = process.env.DONTSAPP_UPDATE_TEST_APP;

test('Sparkle signs, reconstructs and verifies the bundled macOS client, with a full fallback', {
  skip: !app && 'Set DONTSAPP_UPDATE_TEST_APP to a built release .app on macOS',
}, t => {
  const root = scratch(t);
  const { privateKey, publicKey } = generateKeyPairSync('ed25519');
  const signingKey = privateKey.export({ type: 'pkcs8', format: 'der' }).subarray(-32).toString('base64');
  const publicValue = publicKey.export({ type: 'spki', format: 'der' }).subarray(-32).toString('base64');
  const run = (command, ...args) => execFileSync(command, args, { encoding: 'utf8', stdio: 'pipe' }).trim();
  const sign = (...args) =>
    execFileSync(join(bin, 'sign_update'), ['--ed-key-file', '-', ...args], {
      encoding: 'utf8',
      input: signingKey,
      stdio: 'pipe',
    });

  function packaged(version, build) {
    const directory = join(root, 'flutter-macos-v' + version);
    const bundle = join(directory, 'DontsApp.app');
    const archive = join(directory, `DontsApp-${version}-macos.zip`);
    mkdirSync(directory);
    run('ditto', resolve(app), bundle);
    const info = {
      CFBundleShortVersionString: version,
      CFBundleVersion: build,
      SUFeedURL: releases + '/latest/download/appcast.xml',
      SUPublicEDKey: publicValue,
    };
    for (const [name, value] of Object.entries(info))
      run('plutil', '-replace', name, '-string', value, join(bundle, 'Contents/Info.plist'));
    writeFileSync(join(bundle, 'Contents/Resources/update-test.txt'), build);
    run('codesign', '--force', '--sign', '-', '--preserve-metadata=entitlements,flags', bundle);
    run('ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', bundle, archive);
    return { directory, bundle, archive };
  }

  const old = packaged('1.0.0', '101');
  const target = packaged('1.0.1', '102');
  const notes = join(root, 'notes.md');
  writeFileSync(notes, '## 增量更新\n\n- 中文和 & 符号');
  prepareAppcast({ archive: old.archive, bin, signingKey, notes: '基线' });
  const publish = archive => {
    const { status, stderr } = spawnSync(
      process.execPath,
      [join(scripts, 'prepare_macos_appcast.mjs'), archive, '--previous', old.directory, '--notes', notes],
      { input: signingKey, stdio: 'pipe', encoding: 'utf8' },
    );
    assert.equal(status, 0, stderr);
    return stderr;
  };
  publish(target.archive);

  const feed = join(target.directory, 'appcast.xml');
  sign('--verify', feed);
  const delta = join(target.directory, 'DontsApp-1.0.1-macos-from-101.delta');
  assert.ok(statSync(delta).size < statSync(target.archive).size);
  const attr = (element, name) =>
    run('xmllint', '--nonet', '--xpath', `string(/rss/channel/item/${element}/@*[local-name()='${name}'])`, feed);
  const patch = "*[local-name()='deltas']/enclosure";
  assert.equal(attr(patch, 'deltaFrom'), '101');
  assert.equal(attr(patch, 'length'), String(statSync(delta).size));
  sign('--verify', delta, attr(patch, 'edSignature'));
  sign('--verify', target.archive, attr('enclosure', 'edSignature'));
  // The next build must select the full enclosure even when the previous one has a delta.
  const next = previousRelease(target.directory, { version: '1.0.2', build: '103' });
  assert.equal(next.archive, target.archive);
  assert.equal(previousRelease(target.directory, { version: '1.0.1', build: '102' }), null);
  assert.throws(() => previousRelease(target.directory, { version: '1.0.2', build: '102' }), /must exceed/);
  const replay = join(root, 'replay.app');
  run(join(bin, 'BinaryDelta'), 'apply', old.bundle, replay, delta);
  run('codesign', '--verify', '--deep', '--strict', replay);
  run('bash', join(scripts, 'macos_agent.sh'), 'verify', replay);
  assert.equal(readFileSync(join(replay, 'Contents/Resources/update-test.txt'), 'utf8'), '102');
  // The next update must be applicable to both a fresh install and this restored app.
  compareTree(target.bundle, replay);
  writeFileSync(join(replay, 'Contents/CodeResources'), 'one-sided ticket fixture');
  assert.throws(() => compareTree(target.bundle, replay), /CodeResources/);

  const retry = join(root, 'retry');
  mkdirSync(retry);
  const zip = join(retry, basename(target.archive));
  copyFileSync(target.archive, zip);
  const fallback = join(retry, 'appcast.xml');
  // Alter a ZIP timestamp without changing size or the contained application.
  const fd = openSync(old.archive, 'r+');
  try {
    writeSync(fd, Buffer.from([0xfe, 0xff]), 0, 2, 10);
  } finally {
    closeSync(fd);
  }
  assert.match(publish(zip), /failed verification with the app's Sparkle public key/);
  sign('--verify', fallback);
  assert.doesNotMatch(readFileSync(fallback, 'utf8'), /sparkle:deltas/);
  renameSync(old.archive, join(root, 'unavailable.zip'));
  publish(zip);
  sign('--verify', fallback);
  assert.doesNotMatch(readFileSync(fallback, 'utf8'), /sparkle:deltas/);
  assert.ok(readFileSync(fallback, 'utf8').includes(basename(zip)));

  const oldFeed = join(old.directory, 'appcast.xml');
  writeFileSync(oldFeed, readFileSync(oldFeed, 'utf8').replace('101</sparkle:version>', '100</sparkle:version>'));
  assert.throws(() => publish(zip), 'A changed signed feed must stop publication');
});
