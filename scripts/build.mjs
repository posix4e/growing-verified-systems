import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const DEFAULT_ROOT = path.resolve(__dirname, '..');

function trimBlankEdges(lines) {
  let start = 0;
  let end = lines.length;
  while (start < end && lines[start].trim() === '') start++;
  while (end > start && lines[end - 1].trim() === '') end--;
  return lines.slice(start, end);
}

export function extractRegion(sourceText, regionName, sourcePath = '<unknown>') {
  const lines = sourceText.replace(/\r\n/g, '\n').split('\n');
  const startRe = new RegExp(`^(?:--|//|#)\\s*#region\\s+${escapeRegex(regionName)}\\s*$`);
  const endRe = new RegExp(`^(?:--|//|#)\\s*#endregion\\s+${escapeRegex(regionName)}\\s*$`);

  let startIdx = -1;
  let endIdx = -1;
  for (let i = 0; i < lines.length; i++) {
    const trimmed = lines[i].trim();
    if (startIdx === -1 && startRe.test(trimmed)) {
      startIdx = i + 1;
    } else if (startIdx !== -1 && endRe.test(trimmed)) {
      endIdx = i;
      break;
    }
  }

  if (startIdx === -1) {
    throw new Error(`Missing #region "${regionName}" in ${sourcePath}`);
  }
  if (endIdx === -1) {
    throw new Error(`Missing #endregion "${regionName}" in ${sourcePath}`);
  }

  return trimBlankEdges(lines.slice(startIdx, endIdx)).join('\n');
}

function escapeRegex(str) {
  return str.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function escapeHtml(str) {
  return str
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function slugify(text) {
  return text
    .toLowerCase()
    .replace(/`[^`]+`/g, (m) => m.slice(1, -1))
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
}

export function verifyOrSyncSnippets(markdownText, chapterRelPath, rootDir = DEFAULT_ROOT, { sync = false } = {}) {
  const lines = markdownText.replace(/\r\n/g, '\n').split('\n');
  const markerRe = /^<!--\s*snippet:\s*([^\s#]+)#([^\s]+)\s*-->$/;
  const out = [];
  const errors = [];
  let changed = false;
  let checkedCount = 0;

  let i = 0;
  while (i < lines.length) {
    const line = lines[i];
    const match = line.trim().match(markerRe);
    if (!match) {
      out.push(line);
      i++;
      continue;
    }

    const [, relSource, regionName] = match;
    out.push(line);
    i++;

    while (i < lines.length && lines[i].trim() === '') {
      out.push(lines[i]);
      i++;
    }

    if (i >= lines.length || !lines[i].startsWith('```')) {
      errors.push(`${chapterRelPath}:${i + 1}: snippet "${relSource}#${regionName}" is not followed by a fenced code block`);
      continue;
    }

    const openFence = lines[i];
    i++;
    const blockLines = [];
    let closed = false;
    while (i < lines.length) {
      if (lines[i].trim() === '```') {
        closed = true;
        break;
      }
      blockLines.push(lines[i]);
      i++;
    }

    if (!closed) {
      errors.push(`${chapterRelPath}: unclosed fenced code block after snippet "${relSource}#${regionName}"`);
      out.push(openFence, ...blockLines);
      break;
    }

    const absSource = path.resolve(rootDir, relSource);
    if (!fs.existsSync(absSource)) {
      errors.push(`${chapterRelPath}: referenced snippet source file does not exist: ${relSource}`);
      out.push(openFence, ...blockLines, lines[i]);
      i++;
      continue;
    }

    let expected;
    try {
      const sourceText = fs.readFileSync(absSource, 'utf8');
      expected = extractRegion(sourceText, regionName, relSource);
    } catch (err) {
      errors.push(`${chapterRelPath}: ${err.message}`);
      out.push(openFence, ...blockLines, lines[i]);
      i++;
      continue;
    }

    checkedCount++;
    const actual = trimBlankEdges(blockLines).join('\n');
    if (actual !== expected) {
      if (sync) {
        changed = true;
        out.push(openFence, ...expected.split('\n'), lines[i]);
      } else {
        errors.push(
          `${chapterRelPath}: snippet drift for ${relSource}#${regionName}\n` +
          `--- expected (${relSource}#${regionName}) ---\n${expected}\n` +
          `--- actual (${chapterRelPath}) ---\n${actual}`
        );
        out.push(openFence, ...blockLines, lines[i]);
      }
    } else {
      out.push(openFence, ...blockLines, lines[i]);
    }
    i++;
  }

  return {
    checkedCount,
    changed,
    errors,
    syncedText: out.join('\n'),
  };
}

export function verifyBook(rootDir = DEFAULT_ROOT, { sync = false } = {}) {
  const bookPath = path.join(rootDir, 'book.json');
  const book = JSON.parse(fs.readFileSync(bookPath, 'utf8'));
  const files = new Set(book.chapters.map((c) => c.file));
  if (fs.existsSync(path.join(rootDir, 'OUTLINE.md'))) {
    files.add('OUTLINE.md');
  }

  const allErrors = [];
  let totalSnippets = 0;
  const syncedFiles = [];

  for (const relFile of files) {
    const absFile = path.join(rootDir, relFile);
    if (!fs.existsSync(absFile)) {
      allErrors.push(`Missing chapter file listed in book.json: ${relFile}`);
      continue;
    }
    const text = fs.readFileSync(absFile, 'utf8');
    const res = verifyOrSyncSnippets(text, relFile, rootDir, { sync });
    totalSnippets += res.checkedCount;
    allErrors.push(...res.errors);
    if (sync && res.changed) {
      fs.writeFileSync(absFile, res.syncedText, 'utf8');
      syncedFiles.push(relFile);
    }
  }

  return { book, totalSnippets, errors: allErrors, syncedFiles };
}

function normalizeMediaSrc(src) {
  const trimmed = src.trim();
  if (/^(?:\.\.\/)+media\//.test(trimmed)) {
    return trimmed.replace(/^(?:\.\.\/)+/, '');
  }
  if (trimmed.startsWith('./media/')) {
    return trimmed.slice(2);
  }
  return trimmed;
}

function rewriteHref(href, mdLinkMap) {
  if (!mdLinkMap) return href;
  const trimmed = href.trim();
  if (/^(?:https?:|mailto:|#)/i.test(trimmed)) return trimmed;
  const hashIdx = trimmed.indexOf('#');
  const rawPath = hashIdx === -1 ? trimmed : trimmed.slice(0, hashIdx);
  const hash = hashIdx === -1 ? '' : trimmed.slice(hashIdx);
  const normalized = rawPath.replace(/^(?:\.\.?\/)+/, '');
  const mapped = mdLinkMap.get(rawPath) ?? mdLinkMap.get(normalized);
  return mapped ? `${mapped}${hash}` : trimmed;
}

function formatEmphasis(escaped) {
  return escaped
    .replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
    .replace(/(^|[^*])\*([^*\n]+)\*/g, '$1<em>$2</em>');
}

function renderInline(text, options = {}) {
  const codeSpans = [];
  let tokenized = text.replace(/`([^`]+)`/g, (_, code) => {
    const idx = codeSpans.length;
    codeSpans.push(`<code>${escapeHtml(code)}</code>`);
    return `\u0000CODE${idx}\u0000`;
  });

  const images = [];
  tokenized = tokenized.replace(/!\[([^\]]*)\]\(([^)]+)\)/g, (_, alt, src) => {
    const idx = images.length;
    const resolvedSrc = normalizeMediaSrc(src);
    images.push(`<img src="${escapeHtml(resolvedSrc)}" alt="${escapeHtml(alt)}" loading="lazy">`);
    return `\u0000IMG${idx}\u0000`;
  });

  const links = [];
  tokenized = tokenized.replace(/\[([^\]]+)\]\(([^)]+)\)/g, (_, label, href) => {
    const idx = links.length;
    const resolvedHref = rewriteHref(href, options.mdLinkMap);
    links.push(`<a href="${escapeHtml(resolvedHref)}">${formatEmphasis(escapeHtml(label))}</a>`);
    return `\u0000LINK${idx}\u0000`;
  });

  let escaped = formatEmphasis(escapeHtml(tokenized));

  escaped = escaped.replace(/\u0000LINK(\d+)\u0000/g, (_, idx) => links[Number(idx)]);
  escaped = escaped.replace(/\u0000IMG(\d+)\u0000/g, (_, idx) => images[Number(idx)]);
  escaped = escaped.replace(/\u0000CODE(\d+)\u0000/g, (_, idx) => codeSpans[Number(idx)]);
  return escaped;
}

function isTableSeparator(line) {
  return /^\s*\|?(\s*:?-+:?\s*\|)+\s*:?-+:?\s*\|?\s*$/.test(line);
}

function splitTableRow(line) {
  const trimmed = line.trim().replace(/^\|/, '').replace(/\|$/, '');
  return trimmed.split('|').map((cell) => cell.trim());
}

const STANDALONE_IMAGE_RE = /^!\[([^\]]*)\]\(([^)]+)\)$/;

function renderFigure(alt, src, options = {}) {
  const resolvedSrc = normalizeMediaSrc(src);
  const plainAlt = alt.replace(/`([^`]+)`/g, '$1').replace(/\*\*([^*]+)\*\*/g, '$1').replace(/\*([^*]+)\*/g, '$1');
  const caption = alt.trim() ? `<figcaption>${renderInline(alt, options)}</figcaption>` : '';
  return `<figure><img src="${escapeHtml(resolvedSrc)}" alt="${escapeHtml(plainAlt)}" loading="lazy">${caption}</figure>`;
}

export function renderMarkdown(md, options = {}) {
  const lines = md.replace(/\r\n/g, '\n').split('\n');
  const html = [];
  let i = 0;

  while (i < lines.length) {
    const line = lines[i];

    if (line.trim() === '' || /^<!--.*-->$/.test(line.trim())) {
      i++;
      continue;
    }

    if (line.startsWith('```')) {
      const lang = line.slice(3).trim();
      i++;
      const code = [];
      while (i < lines.length && lines[i].trim() !== '```') {
        code.push(lines[i]);
        i++;
      }
      i++;
      const cls = lang ? ` class="language-${escapeHtml(lang)}"` : '';
      html.push(`<pre><code${cls}>${escapeHtml(code.join('\n'))}</code></pre>`);
      continue;
    }

    const headingMatch = line.match(/^(#{1,4})\s+(.+)$/);
    if (headingMatch) {
      const level = headingMatch[1].length;
      const content = headingMatch[2].trim();
      const id = slugify(content);
      html.push(`<h${level} id="${id}">${renderInline(content, options)}</h${level}>`);
      i++;
      continue;
    }

    if (/^---+$/.test(line.trim())) {
      html.push('<hr>');
      i++;
      continue;
    }

    if (STANDALONE_IMAGE_RE.test(line.trim())) {
      const figures = [];
      while (i < lines.length && STANDALONE_IMAGE_RE.test(lines[i].trim())) {
        const [, alt, src] = lines[i].trim().match(STANDALONE_IMAGE_RE);
        figures.push(renderFigure(alt, src, options));
        i++;
      }
      if (figures.length === 1) {
        html.push(figures[0]);
      } else {
        html.push(`<div class="figure-row">${figures.join('')}</div>`);
      }
      continue;
    }

    if (line.startsWith('>')) {
      const quoteLines = [];
      while (i < lines.length && lines[i].startsWith('>')) {
        quoteLines.push(lines[i].replace(/^>\s?/, ''));
        i++;
      }
      html.push(`<blockquote>${renderMarkdown(quoteLines.join('\n'), options)}</blockquote>`);
      continue;
    }

    if (line.includes('|') && i + 1 < lines.length && isTableSeparator(lines[i + 1])) {
      const headers = splitTableRow(line);
      i += 2;
      const rows = [];
      while (i < lines.length && lines[i].includes('|') && lines[i].trim() !== '') {
        rows.push(splitTableRow(lines[i]));
        i++;
      }
      const ths = headers.map((h) => `<th>${renderInline(h, options)}</th>`).join('');
      const trs = rows
        .map((r) => `<tr>${r.map((c) => `<td>${renderInline(c, options)}</td>`).join('')}</tr>`)
        .join('');
      html.push(`<table><thead><tr>${ths}</tr></thead><tbody>${trs}</tbody></table>`);
      continue;
    }

    if (/^[-*]\s+/.test(line)) {
      const items = [];
      while (i < lines.length && /^[-*]\s+/.test(lines[i])) {
        const itemLines = [lines[i].replace(/^[-*]\s+/, '')];
        i++;
        while (i < lines.length && /^\s{2,}[^-*]/.test(lines[i]) && lines[i].trim() !== '') {
          itemLines.push(lines[i].trim());
          i++;
        }
        items.push(`<li>${renderInline(itemLines.join(' '), options)}</li>`);
      }
      html.push(`<ul>${items.join('')}</ul>`);
      continue;
    }

    if (/^\d+\.\s+/.test(line)) {
      const items = [];
      while (i < lines.length && /^\d+\.\s+/.test(lines[i])) {
        const itemLines = [lines[i].replace(/^\d+\.\s+/, '')];
        i++;
        while (i < lines.length && /^\s{2,}[^\d]/.test(lines[i]) && lines[i].trim() !== '') {
          itemLines.push(lines[i].trim());
          i++;
        }
        items.push(`<li>${renderInline(itemLines.join(' '), options)}</li>`);
      }
      html.push(`<ol>${items.join('')}</ol>`);
      continue;
    }

    const para = [];
    while (
      i < lines.length &&
      lines[i].trim() !== '' &&
      !lines[i].startsWith('```') &&
      !/^#{1,4}\s+/.test(lines[i]) &&
      !lines[i].startsWith('>') &&
      !/^---+$/.test(lines[i].trim()) &&
      !STANDALONE_IMAGE_RE.test(lines[i].trim()) &&
      !/^[-*]\s+/.test(lines[i]) &&
      !/^\d+\.\s+/.test(lines[i]) &&
      !/^<!--.*-->$/.test(lines[i].trim()) &&
      !(lines[i].includes('|') && i + 1 < lines.length && isTableSeparator(lines[i + 1]))
    ) {
      para.push(lines[i].trim());
      i++;
    }
    html.push(`<p>${renderInline(para.join(' '), options)}</p>`);
  }

  return html.join('\n');
}

function pageShell({ book, activeSlug, title, bodyHtml, prev, next }) {
  const navItems = [
    `<li><a href="index.html"${activeSlug === 'index' ? ' class="active"' : ''}>Home</a></li>`,
    ...book.chapters.map(
      (c) =>
        `<li><a href="${c.slug}.html"${activeSlug === c.slug ? ' class="active"' : ''}>${escapeHtml(c.title)}</a></li>`
    ),
  ].join('\n          ');

  const prevLink = prev ? `<a href="${prev.slug}.html">&larr; ${escapeHtml(prev.title)}</a>` : '<span></span>';
  const nextLink = next ? `<a href="${next.slug}.html">${escapeHtml(next.title)} &rarr;</a>` : '<span></span>';

  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${escapeHtml(title)} — ${escapeHtml(book.title)}</title>
  <link rel="stylesheet" href="style.css">
</head>
<body>
  <div class="layout">
    <aside class="sidebar">
      <a class="brand" href="index.html">${escapeHtml(book.title)}</a>
      <div class="subtitle-small">${escapeHtml(book.subtitle)}</div>
      <div class="nav-label">Contents</div>
      <ul>
          ${navItems}
      </ul>
    </aside>
    <main class="main">
      <article class="content">
        ${bodyHtml}
        <nav class="chapter-nav">
          ${prevLink}
          ${nextLink}
        </nav>
      </article>
    </main>
  </div>
</body>
</html>
`;
}

export function buildDist(rootDir = DEFAULT_ROOT) {
  const check = verifyBook(rootDir, { sync: false });
  if (check.errors.length > 0) {
    throw new Error(check.errors.join('\n\n'));
  }

  const { book } = check;
  const distDir = path.join(rootDir, 'dist');
  fs.mkdirSync(distDir, { recursive: true });
  fs.copyFileSync(path.join(rootDir, 'scripts', 'style.css'), path.join(distDir, 'style.css'));

  const mediaDir = path.join(rootDir, 'media');
  const distMediaDir = path.join(distDir, 'media');
  if (fs.existsSync(mediaDir)) {
    fs.rmSync(distMediaDir, { recursive: true, force: true });
    fs.cpSync(mediaDir, distMediaDir, { recursive: true });
  }

  const mdLinkMap = new Map([['README.md', 'index.html']]);
  for (const ch of book.chapters) {
    mdLinkMap.set(ch.file, `${ch.slug}.html`);
  }
  const renderOpts = { mdLinkMap };

  const pages = [
    { slug: 'index', title: 'Home' },
    ...book.chapters.map((c) => ({ slug: c.slug, title: c.title })),
  ];

  const readmeMd = fs.readFileSync(path.join(rootDir, 'README.md'), 'utf8');
  const landingBody = `
    <span class="pill">Companion Code Verified &middot; ${check.totalSnippets} Snippet(s) Checked</span>
    ${renderMarkdown(readmeMd, renderOpts)}
    <h2>Chapters</h2>
    <ul>
      ${book.chapters.map((c) => `<li><a href="${c.slug}.html">${escapeHtml(c.title)}</a></li>`).join('\n')}
    </ul>
  `;

  fs.writeFileSync(
    path.join(distDir, 'index.html'),
    pageShell({
      book,
      activeSlug: 'index',
      title: book.title,
      bodyHtml: landingBody,
      prev: null,
      next: pages[1] ?? null,
    }),
    'utf8'
  );

  for (let idx = 0; idx < book.chapters.length; idx++) {
    const ch = book.chapters[idx];
    const md = fs.readFileSync(path.join(rootDir, ch.file), 'utf8');
    const pageIdx = idx + 1;
    fs.writeFileSync(
      path.join(distDir, `${ch.slug}.html`),
      pageShell({
        book,
        activeSlug: ch.slug,
        title: ch.title,
        bodyHtml: renderMarkdown(md, renderOpts),
        prev: pages[pageIdx - 1] ?? null,
        next: pages[pageIdx + 1] ?? null,
      }),
      'utf8'
    );
  }

  return check;
}

if (process.argv[1] && path.resolve(process.argv[1]) === __filename) {
  const args = new Set(process.argv.slice(2));
  if (args.has('--sync')) {
    const res = verifyBook(DEFAULT_ROOT, { sync: true });
    if (res.errors.length > 0) {
      console.error(res.errors.join('\n\n'));
      process.exit(1);
    }
    console.log(`Synced ${res.totalSnippets} snippet(s); updated ${res.syncedFiles.length} file(s).`);
  } else if (args.has('--check')) {
    const res = verifyBook(DEFAULT_ROOT, { sync: false });
    if (res.errors.length > 0) {
      console.error(res.errors.join('\n\n'));
      process.exit(1);
    }
    console.log(`Snippet check passed (${res.totalSnippets} snippet(s) verified).`);
  } else {
    try {
      const res = buildDist(DEFAULT_ROOT);
      console.log(`Built dist/ (${res.book.chapters.length} chapter page(s), ${res.totalSnippets} snippet(s) verified).`);
    } catch (err) {
      console.error(err.message);
      process.exit(1);
    }
  }
}
