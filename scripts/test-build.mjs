import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { extractRegion, verifyOrSyncSnippets, renderMarkdown } from './build.mjs';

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

  console.log('test-build: negative control and renderer checks passed.');
} finally {
  fs.rmSync(tmpDir, { recursive: true, force: true });
}
