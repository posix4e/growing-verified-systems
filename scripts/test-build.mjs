import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { extractRegion, verifyOrSyncSnippets, renderMarkdown, buildDist } from './build.mjs';

const rootDir = path.resolve(path.dirname(new URL(import.meta.url).pathname), '..');

// 1. Negative control: mutating a single character inside a verified snippet must fail verification.
const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'book-neg-control-'));
try {
  const srcFile = path.join(rootDir, 'code/vouch/Vouch/Policy.lean');
  const expected = extractRegion(fs.readFileSync(srcFile, 'utf8'), 'types', 'code/vouch/Vouch/Policy.lean');
  assert.ok(expected.includes('structure Limits where'), 'expected region to contain Limits structure');

  const driftedChapter = [
    '# Test Chapter',
    '',
    '<!-- snippet: code/vouch/Vouch/Policy.lean#types -->',
    '```lean',
    expected.replace('maxPerRequest : Nat', 'maxPerRequest : Int'),
    '```',
  ].join('\n');

  const result = verifyOrSyncSnippets(driftedChapter, 'tmp/drift.md', rootDir, { sync: false });
  assert.equal(result.checkedCount, 1, 'should check exactly 1 snippet');
  assert.equal(result.errors.length, 1, 'negative control MUST fail when snippet drifts from source');
  assert.match(result.errors[0], /snippet drift/);

  // 2. Positive control: exact match passes cleanly.
  const cleanChapter = [
    '# Test Chapter',
    '',
    '<!-- snippet: code/vouch/Vouch/Policy.lean#types -->',
    '```lean',
    expected,
    '```',
  ].join('\n');

  const cleanResult = verifyOrSyncSnippets(cleanChapter, 'tmp/clean.md', rootDir, { sync: false });
  assert.equal(cleanResult.errors.length, 0, 'matching snippet should produce zero errors');

  // 3. Markdown renderer escapes HTML inside code blocks and formats link labels cleanly.
  const rendered = renderMarkdown('```lean\ndef f (x : Nat) : Bool := x < 10 && x > 0\n```');
  assert.match(rendered, /&lt; 10 &amp;&amp; x &gt; 0/);

  const linked = renderMarkdown('[*GOOS*](https://example.com) and [`LeanNative`](https://example.com)');
  assert.match(linked, /<a href="https:\/\/example\.com"><em>GOOS<\/em><\/a>/);
  assert.match(linked, /<a href="https:\/\/example\.com"><code>LeanNative<\/code><\/a>/);

  // 4. Standalone and inline Markdown images render cleanly and normalize ../media/ paths.
  const figFromChapter = renderMarkdown('![Vouch `02-first-spend-approved` screenshot](../media/02-first-spend-approved.png)');
  assert.equal(
    figFromChapter,
    '<figure><img src="media/02-first-spend-approved.png" alt="Vouch 02-first-spend-approved screenshot" loading="lazy"><figcaption>Vouch <code>02-first-spend-approved</code> screenshot</figcaption></figure>'
  );

  const figDirect = renderMarkdown('![Window burst refused](media/03-window-burst-refused.png)');
  assert.equal(
    figDirect,
    '<figure><img src="media/03-window-burst-refused.png" alt="Window burst refused" loading="lazy"><figcaption>Window burst refused</figcaption></figure>'
  );

  const inlineImg = renderMarkdown('See ![badge](media/icon.png) next to [docs](ROADMAP.md).', {
    mdLinkMap: new Map([['ROADMAP.md', 'roadmap.html']]),
  });
  assert.equal(
    inlineImg,
    '<p>See <img src="media/icon.png" alt="badge" loading="lazy"> next to <a href="roadmap.html">docs</a>.</p>'
  );

  // 5. buildDist copies media/ into dist/media/.
  fs.mkdirSync(path.join(tmpDir, 'scripts'), { recursive: true });
  fs.mkdirSync(path.join(tmpDir, 'media'), { recursive: true });
  fs.writeFileSync(path.join(tmpDir, 'scripts', 'style.css'), 'body{}', 'utf8');
  fs.writeFileSync(path.join(tmpDir, 'media', 'shot.png'), 'PNG', 'utf8');
  fs.writeFileSync(path.join(tmpDir, 'README.md'), '# Mini\n\n![Shot](media/shot.png)\n', 'utf8');
  fs.writeFileSync(
    path.join(tmpDir, 'book.json'),
    JSON.stringify({ title: 'T', subtitle: 'S', project: 'P', chapters: [] }),
    'utf8'
  );
  buildDist(tmpDir);
  assert.equal(fs.readFileSync(path.join(tmpDir, 'dist', 'media', 'shot.png'), 'utf8'), 'PNG');
  assert.match(
    fs.readFileSync(path.join(tmpDir, 'dist', 'index.html'), 'utf8'),
    /<figure><img src="media\/shot\.png" alt="Shot" loading="lazy"><figcaption>Shot<\/figcaption><\/figure>/
  );

  console.log('test-build: negative control and renderer checks passed.');
} finally {
  fs.rmSync(tmpDir, { recursive: true, force: true });
}
