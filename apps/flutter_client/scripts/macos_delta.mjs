import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { existsSync, lstatSync, readdirSync, readFileSync, readlinkSync, statSync } from 'node:fs';
import { basename, join } from 'node:path';

export const releases = 'https://github.com/CrxusDonts/DontsApp/releases';
const sparkleNS = 'http://www.andymatuschak.org/xml-namespaces/sparkle';

function plist(file) {
  return JSON.parse(execFileSync('plutil', ['-convert', 'json', '-o', '-', file], { encoding: 'utf8' }));
}

export function unpackRelease(archive, directory) {
  execFileSync('ditto', ['-x', '-k', archive, directory]);
  const app = join(directory, 'DontsApp.app');
  execFileSync('codesign', ['--verify', '--deep', '--strict', app]);
  const identity = spawnSync('codesign', ['-dv', '--verbose=2', app], { encoding: 'utf8' });
  assert.equal(identity.status, 0, 'Could not inspect the signed app');
  const team = identity.stderr.match(/^TeamIdentifier=(.+)$/m)?.[1];
  assert.ok(team, 'Missing signing team');
  const info = plist(join(app, 'Contents/Info.plist'));
  const { CFBundleShortVersionString: version, CFBundleVersion: build } = info;
  assert.match(version, /^\d+\.\d+\.\d+$/);
  assert.match(build, /^[1-9]\d*$/);
  assert.equal(info.CFBundleIdentifier, 'com.ddonts.dontsapp.flutter');
  assert.equal(info.SUFeedURL, `${releases}/latest/download/appcast.xml`);
  assert.equal(info.SURequireSignedFeed, true);
  assert.equal(info.SUVerifyUpdateBeforeExtraction, true);
  assert.equal(basename(archive), `DontsApp-${version}-macos.zip`);
  return { app, info, version, build, team };
}

// Only read a feed verified by sign_update. Its own deltas aren't source archives.
export function previousRelease(directory, target) {
  const feed = join(directory, 'appcast.xml');
  const item = '/rss/channel/item';
  const field = name => `*[namespace-uri()='${sparkleNS}' and local-name()='${name}']`;
  const query = expression =>
    execFileSync('xmllint', ['--nonet', '--xpath', expression, feed], { encoding: 'utf8' }).trim();
  assert.equal(query(`count(${item})`), '1');
  const version = query(`string(${item}/${field('shortVersionString')})`);
  const build = query(`string(${item}/${field('version')})`);
  assert.match(version, /^\d+\.\d+\.\d+$/);
  assert.match(build, /^[1-9]\d*$/);
  const tag = `flutter-macos-v${version}`;
  assert.equal(basename(directory), tag, 'Previous release and signed feed disagree');
  // A retry for the already published tag can only verify the existing release.
  if (target.version === version && target.build === build) return null;
  assert.ok(BigInt(target.build) > BigInt(build), `Build ${target.build} must exceed published build ${build}`);
  const name = `DontsApp-${version}-macos.zip`;
  const full = `${item}/enclosure`;
  assert.equal(query(`count(${full})`), '1');
  assert.equal(query(`string(${full}/@url)`), `${releases}/download/${tag}/${name}`);
  return {
    archive: join(directory, name),
    build,
    length: query(`string(${full}/@length)`),
    signature: query(`string(${full}/@${field('edSignature')})`),
  };
}

// Walk without following framework symlinks. A signed app also contains non-executable
// files (JARs and the bundled runtime), so compare the entire restored tree.
export function compareTree(expected, restored) {
  const source = lstatSync(expected);
  assert.equal(lstatSync(restored).mode, source.mode, `Type or permissions changed at ${restored}`);
  if (source.isDirectory()) {
    const names = readdirSync(expected).sort();
    assert.deepEqual(readdirSync(restored).sort(), names);
    for (const name of names) compareTree(join(expected, name), join(restored, name));
  } else if (source.isSymbolicLink()) {
    assert.equal(readlinkSync(restored), readlinkSync(expected));
  } else {
    assert.ok(
      source.isFile() && readFileSync(expected).equals(readFileSync(restored)),
      `Content changed at ${restored}`,
    );
  }
}

function sourceFramework(app) {
  const root = join(app, 'Contents/Frameworks/Sparkle.framework/Versions/B');
  const resources = join(root, 'Resources');
  const version = plist(join(resources, 'Info.plist')).CFBundleVersion;
  // Sparkle 2.7 (2041) introduced format 4. Never send it to an older reader.
  assert.ok(Number(version) >= 2041, 'Previous Sparkle cannot apply format 4');
  const locales = readdirSync(resources)
    .filter(name => /^[\w-]+\.lproj$/.test(name) && !['Base.lproj', 'en.lproj'].includes(name))
    .sort()
    .slice(0, 7)
    .map(name => name.slice(0, -6))
    .join(',');
  return { sparkleSize: statSync(join(root, 'Sparkle')).size, locales };
}

export function createDelta({ source, target, fullSize, work, binaryDelta, verifyArchive }) {
  if (!existsSync(source.archive)) {
    console.log('Previous ZIP unavailable or disabled. Publishing the full ZIP only.');
    return null;
  }
  try {
    assert.equal(String(statSync(source.archive).size), source.length, 'Previous ZIP size mismatch');
    verifyArchive(source.archive, source.signature);
    const earlier = unpackRelease(source.archive, join(work, 'earlier'));
    assert.equal(earlier.build, source.build);
    assert.equal(earlier.team, target.team, 'Previous release belongs to another signing team');
    assert.equal(earlier.info.SUPublicEDKey, target.info.SUPublicEDKey);
    const framework = sourceFramework(earlier.app);
    const path = join(work, `DontsApp-${target.version}-macos-from-${source.build}.delta`);
    execFileSync(binaryDelta, ['create', '--version', '4', earlier.app, target.app, path], {
      timeout: 300_000,
      stdio: 'pipe',
    });
    const size = statSync(path).size;
    console.log(`Sparkle ${source.build} -> ${target.build}: delta ${size} bytes, full ZIP ${fullSize} bytes`);
    // Match generate_appcast's 7/8 threshold.
    if (size === 0 || size * 8 > fullSize * 7) {
      console.log('Delta offers insufficient savings. Publishing the full ZIP only.');
      return null;
    }
    const restored = join(work, 'restored.app');
    execFileSync(binaryDelta, ['apply', earlier.app, restored, path], { timeout: 180_000, stdio: 'pipe' });
    execFileSync('codesign', ['--verify', '--deep', '--strict', restored]);
    compareTree(target.app, restored);
    return { path, from: source.build, ...framework };
  } catch (error) {
    console.warn('::warning::Skipping unusable Sparkle delta. Keeping the full ZIP. ' + error.message.split('\n')[0]);
    return null;
  }
}
