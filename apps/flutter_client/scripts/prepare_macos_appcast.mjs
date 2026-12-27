import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createPublicKey, verify } from 'node:crypto';
import { copyFileSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { createDelta, previousRelease, releases, unpackRelease } from './macos_delta.mjs';

function escapeHtml(value) {
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function renderInlineMarkdown(text) {
  const codeTokens = [];
  let escaped = escapeHtml(text).replace(/`([^`]+)`/g, (_match, code) => {
    const token = `\u0000CODE${codeTokens.length}\u0000`;
    codeTokens.push(`<code>${code}</code>`);
    return token;
  });

  escaped = escaped.replace(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/g, (_match, label, url) => {
    return `<a href="${url}">${label}</a>`;
  });
  escaped = escaped.replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>');
  escaped = escaped.replace(/\*([^*]+)\*/g, '<em>$1</em>');

  return escaped.replace(/\u0000CODE(\d+)\u0000/g, (_match, idx) => codeTokens[Number(idx)] ?? '');
}

export function renderReleaseNotesHtml(markdown) {
  const lines = String(markdown ?? '')
    .replace(/\r\n?/g, '\n')
    .split('\n');
  const parts = [];
  let inList = false;

  const closeList = () => {
    if (inList) {
      parts.push('</ul>');
      inList = false;
    }
  };

  for (const rawLine of lines) {
    const line = rawLine.trim();
    if (!line || /^<!--.*-->$/.test(line)) {
      closeList();
      continue;
    }
    if (/^<\/?(details|summary)>$/i.test(line)) {
      closeList();
      continue;
    }
    const summaryMatch = /^<summary>(.*)<\/summary>$/i.exec(line);
    if (summaryMatch) {
      closeList();
      parts.push(`<h3>${renderInlineMarkdown(summaryMatch[1].trim())}</h3>`);
      continue;
    }
    const headingMatch = /^(#{1,4})\s+(.+)$/.exec(line);
    if (headingMatch) {
      closeList();
      const level = Math.min(4, Math.max(2, headingMatch[1].length));
      parts.push(`<h${level}>${renderInlineMarkdown(headingMatch[2].trim())}</h${level}>`);
      continue;
    }
    const listMatch = /^[-*]\s+(.+)$/.exec(line);
    if (listMatch) {
      if (!inList) {
        parts.push('<ul>');
        inList = true;
      }
      parts.push(`<li>${renderInlineMarkdown(listMatch[1].trim())}</li>`);
      continue;
    }
    closeList();
    parts.push(`<p>${renderInlineMarkdown(line)}</p>`);
  }
  closeList();

  if (parts.length === 0) return '';
  return `<style>
body { font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif; font-size: 13px; line-height: 1.6; color: #222; margin: 0; padding: 12px 14px; }
h2, h3, h4 { margin: 12px 0 6px; font-weight: 600; line-height: 1.35; }
h2 { font-size: 14px; }
h3, h4 { font-size: 13px; }
ul { margin: 4px 0 10px; padding-left: 18px; }
li { margin: 3px 0; }
p { margin: 6px 0; }
code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 12px; padding: 1px 4px; border-radius: 4px; background: rgba(0, 0, 0, 0.06); }
a { color: #b45309; text-decoration: none; }
a:hover { text-decoration: underline; }
@media (prefers-color-scheme: dark) {
  body { color: #eceae4; background: transparent; }
  code { background: rgba(255, 255, 255, 0.12); }
  a { color: #f59e0b; }
}
</style>
${parts.join('\n')}`;
}

function signer(bin, signingKey, encodedPublicKey) {
  assert.ok(signingKey.length, 'Sparkle signing key required on stdin');
  const rawKey = Buffer.from(encodedPublicKey, 'base64');
  assert.equal(rawKey.length, 32);
  // RFC 8410 Ed25519 SubjectPublicKeyInfo prefix for the raw key embedded in the app.
  const publicKey = createPublicKey({
    key: Buffer.concat([Buffer.from('302a300506032b6570032100', 'hex'), rawKey]),
    format: 'der',
    type: 'spki',
  });

  function run(...args) {
    return execFileSync(join(bin, 'sign_update'), ['--ed-key-file', '-', ...args], {
      input: signingKey,
      encoding: 'utf8',
      stdio: 'pipe',
    }).trim();
  }

  function verifyArchive(file, signature) {
    assert.match(signature, /^[a-zA-Z0-9+/]{86}==$/);
    assert.ok(
      verify(null, readFileSync(file), publicKey, Buffer.from(signature, 'base64')),
      `${basename(file)} failed verification with the app's Sparkle public key`,
    );
  }

  function signArchive(file) {
    const signature = run('-p', file);
    verifyArchive(file, signature);
    return { filename: basename(file), length: statSync(file).size, signature };
  }

  return {
    signArchive,
    verifyArchive,
    signFeed: file => run(file),
    verifyFeed: file => run('--verify', file),
  };
}

export function renderAppcast({ version, build, minimumOS, full, delta, notes }) {
  const tag = `flutter-macos-v${version}`;
  const notesHtml = renderReleaseNotesHtml(notes);
  const safeCdata = notesHtml.replaceAll(']]>', ']]]]><![CDATA[>');
  const descriptionXml = safeCdata ? `\n      <description><![CDATA[${safeCdata}]]></description>` : '';
  const enclosure = ({ filename, length, signature }, extra = '') =>
    `<enclosure url="${releases}/download/${tag}/${filename}" length="${length}" type="application/octet-stream" sparkle:edSignature="${signature}"${extra} />`;

  let deltaXml = '';
  if (delta) {
    const locales = delta.locales ? ` sparkle:deltaFromSparkleLocales="${delta.locales}"` : '';
    const attributes = ` sparkle:deltaFrom="${delta.from}" sparkle:deltaFromSparkleExecutableSize="${delta.sparkleSize}"${locales}`;
    deltaXml = `
      <sparkle:deltas>
        ${enclosure(delta, attributes)}
      </sparkle:deltas>`;
  }
  return `<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>DontsApp macOS 更新</title>
    <link>${releases}</link>
    <item>
      <title>DontsApp ${version}</title>
      <link>${releases}/tag/${tag}</link>
      <sparkle:version>${build}</sparkle:version>
      <sparkle:shortVersionString>${version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>${minimumOS}</sparkle:minimumSystemVersion>${descriptionXml}
      ${enclosure(full)}${deltaXml}
    </item>
  </channel>
</rss>
`;
}

export function prepareAppcast({ archive, previous, notes, signingKey, bin }) {
  const output = dirname(archive);
  const work = mkdtempSync(join(tmpdir(), 'dontsapp-sparkle-'));
  try {
    // Both sides must be the applications distributed inside their final ZIPs.
    const target = unpackRelease(archive, join(work, 'target'));
    const { version, build, info } = target;
    const minimumOS = info.LSMinimumSystemVersion;
    assert.match(minimumOS, /^\d+(?:\.\d+){1,2}$/);
    assert.equal(info.SUEnableAutomaticChecks, true);
    assert.equal(info.SUAllowsAutomaticUpdates, false);

    const signing = signer(bin, signingKey, info.SUPublicEDKey);
    const full = signing.signArchive(archive);
    let delta;
    if (previous) {
      signing.verifyFeed(join(previous, 'appcast.xml'));
      const source = previousRelease(previous, target);
      const candidate =
        source &&
        createDelta({
          source,
          target,
          fullSize: full.length,
          work,
          binaryDelta: join(bin, 'BinaryDelta'),
          verifyArchive: signing.verifyArchive,
        });
      if (candidate) delta = { ...candidate, ...signing.signArchive(candidate.path) };
    }

    const feed = join(work, 'appcast.xml');
    writeFileSync(feed, renderAppcast({ version, build, minimumOS, full, delta, notes }));
    signing.signFeed(feed);
    signing.verifyFeed(feed);
    if (delta) copyFileSync(delta.path, join(output, delta.filename));
    copyFileSync(feed, join(output, 'appcast.xml'));
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const { positionals, values } = parseArgs({
    allowPositionals: true,
    options: { previous: { type: 'string' }, notes: { type: 'string' } },
  });
  assert.ok(
    positionals.length === 1 && values.previous && values.notes,
    'Expected ZIP --previous <release directory> --notes <markdown>',
  );
  prepareAppcast({
    archive: resolve(positionals[0]),
    previous: resolve(values.previous),
    notes: readFileSync(values.notes, 'utf8'),
    signingKey: readFileSync(0),
    bin: fileURLToPath(new URL('../build/macos/SourcePackages/artifacts/sparkle/Sparkle/bin/', import.meta.url)),
  });
}
