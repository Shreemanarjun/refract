import { createServer } from 'node:http';
import { readFile, stat, mkdir, writeFile } from 'node:fs/promises';
import { extname, join, normalize, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import fs from 'node:fs';

const here = fileURLToPath(new URL('.', import.meta.url));
const repoRoot = resolve(here, '../..');
const buildRoot = resolve(repoRoot, 'build/jaspr');
const qaDir = resolve(repoRoot, 'docs/qa');
await mkdir(qaDir, { recursive: true });

let chromium;
try {
  ({ chromium } = await import('playwright'));
} catch {
  const modulePath = process.env.PLAYWRIGHT_MODULE || '/opt/homebrew/lib/node_modules/playwright/index.mjs';
  ({ chromium } = await import(modulePath));
}

// ---------------------------------------------------------------------------
// Static server for build/jaspr
// ---------------------------------------------------------------------------

const mime = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.wasm': 'application/wasm',
  '.txt': 'text/plain; charset=utf-8',
};

const server = createServer(async (req, res) => {
  try {
    const url = new URL(req.url || '/', 'http://127.0.0.1');
    const relative = url.pathname === '/' ? 'index.html' : decodeURIComponent(url.pathname).replace(/^\/+/, '');
    const target = resolve(join(buildRoot, normalize(relative)));
    if (target !== buildRoot && !target.startsWith(buildRoot + sep)) {
      res.writeHead(403);
      res.end('forbidden');
      return;
    }
    const data = await readFile(target);
    res.writeHead(200, { 'Content-Type': mime[extname(target)] || 'application/octet-stream', 'Cache-Control': 'no-store' });
    res.end(data);
  } catch {
    res.writeHead(404, { 'Content-Type': 'text/plain' });
    res.end('not found');
  }
});
await new Promise((resolveListen) => server.listen(0, '127.0.0.1', resolveListen));
const port = server.address().port;
const BASE = `http://127.0.0.1:${port}`;
const CHROME_PATH = process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const browser = await chromium.launch({ headless: true, executablePath: fs.existsSync(CHROME_PATH) ? CHROME_PATH : undefined, channel: fs.existsSync(CHROME_PATH) ? undefined : 'chrome' });

// ---------------------------------------------------------------------------
// Tiny test harness
// ---------------------------------------------------------------------------

const tests = [];
function test(name, fn, { timeout = 120000 } = {}) {
  tests.push({ name, fn, timeout });
}

let activeContexts = [];
let activePages = [];

async function newPage({ viewport = { width: 1440, height: 900 }, permissions = [], baseURL = BASE } = {}) {
  const context = await browser.newContext({ viewport, acceptDownloads: true, baseURL });
  activeContexts.push(context);
  if (permissions.length) await context.grantPermissions(permissions, { origin: BASE });
  const page = await context.newPage();
  page._errors = [];
  page._allowed = [];
  page.allowConsole = (pattern) => page._allowed.push(pattern);
  page.on('console', (msg) => {
    if (msg.type() !== 'error') return;
    const text = msg.text().slice(0, 400);
    if (!page._allowed.some((pattern) => pattern.test(text))) page._errors.push(`console: ${text}`);
  });
  page.on('pageerror', (error) => page._errors.push(`pageerror: ${String(error.message).slice(0, 400)}`));
  activePages.push(page);
  return { context, page };
}

const shot = async (page, name, options = {}) => {
  await page.screenshot({ path: resolve(qaDir, name), ...options });
};

async function waitSaved(page) {
  await page.waitForFunction(() => document.querySelector('[data-testid="save-status"]')?.textContent?.includes('Saved'), null, { timeout: 6000 });
}

async function gotoProjects(page) {
  await page.goto(`${BASE}/#/projects`, { waitUntil: 'load' });
  await page.waitForSelector('[data-testid="project-card"]', { timeout: 15000 });
}

async function openSeed(page) {
  await page.goto(BASE, { waitUntil: 'load' });
  await page.locator('[data-testid="landing-cta-primary"]').click();
  await page.locator('[data-testid="project-open"]').first().click();
  await page.waitForSelector('[data-testid="latex-editor-input"]');
  await page.waitForFunction(() => (document.querySelector('[data-testid="latex-editor-input"]')?.value || '').length > 200);
}

async function useTemplate(page, id) {
  await gotoProjects(page);
  await page.locator(`[data-testid="template-use-${id}"]`).click();
  await page.waitForSelector('[data-testid="latex-editor-input"]');
  await page.waitForFunction(() => (document.querySelector('[data-testid="latex-editor-input"]')?.value || '').length > 20);
}

async function openSettings(page) {
  await page.locator('[data-testid="open-settings"]').first().click();
  await page.waitForSelector('[data-testid="settings-modal"]');
}

async function saveSettings(page) {
  await page.locator('[data-testid="settings-save"]').click();
  await page.waitForSelector('[data-testid="settings-modal"]', { state: 'detached' });
}

async function configureProvider(page, { provider, url, model, key }) {
  await openSettings(page);
  await page.locator(`[data-testid="settings-provider-${provider}"]`).click();
  if (url) await page.locator('#settings-ai-url').fill(url);
  if (model) await page.locator('#settings-ai-model').fill(model);
  if (key !== undefined) await page.locator('#settings-ai-key').fill(key);
  await saveSettings(page);
}

async function compileAndWait(page, timeout = 200000) {
  await page.locator('[data-testid="compile-button"]').click();
  await page.waitForSelector('#pdf-preview, [data-testid="compile-error"]', { timeout });
  return (await page.locator('#pdf-preview').count()) > 0;
}

async function readPdfMeta(page) {
  return page.evaluate(async () => {
    const info = window.__refractLastPdf;
    if (!info) return null;
    const bytes = new Uint8Array(await (await fetch(info.url)).arrayBuffer());
    return { size: bytes.byteLength, head: new TextDecoder().decode(bytes.slice(0, 5)) };
  });
}

async function noOverflow(page) {
  return page.evaluate(() => ({ scrollWidth: document.documentElement.scrollWidth, innerWidth: window.innerWidth }));
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

test('Landing page: content, theme, FAQ, navigation, mobile menu, no errors', async () => {
  const { page, context } = await newPage();
  await page.goto(BASE, { waitUntil: 'networkidle' });
  assert.match(await page.title(), /Refract/);
  assert.match(await page.locator('h1').first().innerText(), /Science writing/);
  assert.equal(await page.locator('[data-testid="landing-cta-primary"]').innerText(), 'Continue writing');
  assert.equal(await page.locator('[data-testid="landing-theme-toggle"]').count(), 1);
  // FAQ copy mentions all three providers and opens one panel at a time.
  const faqText = await page.locator('#landing-faq').innerText();
  for (const name of ['OpenCode Go', 'ChatGPT', 'Claude']) assert.ok(faqText.includes(name), `FAQ should mention ${name}`);
  await page.locator('[data-testid="landing-faq-trigger-0"]').click();
  assert.equal(await page.locator('[data-testid="landing-faq-trigger-0"]').getAttribute('aria-expanded'), 'true');
  await page.locator('[data-testid="landing-faq-trigger-1"]').click();
  assert.equal(await page.locator('[data-testid="landing-faq-trigger-0"]').getAttribute('aria-expanded'), 'false');
  assert.equal(await page.locator('[data-testid="landing-faq-trigger-1"]').getAttribute('aria-expanded'), 'true');
  // In-page navigation scrolls without breaking hash routing.
  await page.locator('[data-testid="landing-nav-templates"]').click();
  await page.waitForFunction(() => window.scrollY > 200);
  assert.ok(!page.url().includes('notFound'));
  assert.match(page.url(), /#\/?$/);
  await page.evaluate(() => window.scrollTo(0, 0));
  // Theme toggle updates the document attribute and persists in storage.
  const lightBg = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);
  await page.locator('[data-testid="landing-theme-toggle"]').click();
  assert.equal(await page.evaluate(() => document.documentElement.getAttribute('data-theme')), 'dark');
  const darkBg = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);
  assert.notEqual(lightBg, darkBg);
  await shot(page, 'landing-dark.png');
  await page.locator('[data-testid="landing-theme-toggle"]').click();
  assert.equal(await page.evaluate(() => document.documentElement.getAttribute('data-theme')), 'light');
  await shot(page, 'landing-light.png');
  // Mobile layout: no horizontal overflow, menu toggles and closes after navigating.
  await page.setViewportSize({ width: 390, height: 844 });
  await page.evaluate(() => window.scrollTo(0, 0));
  const overflow = await noOverflow(page);
  assert.ok(overflow.scrollWidth <= overflow.innerWidth + 1, JSON.stringify(overflow));
  assert.equal(await page.locator('[data-testid="landing-mobile-toggle"]').isVisible(), true);
  assert.equal(await page.locator('.landing-nav-links').isVisible(), false);
  await shot(page, 'landing-mobile.png');
  await page.locator('[data-testid="landing-mobile-toggle"]').click();
  assert.equal(await page.locator('[data-testid="landing-mobile-menu"]').isVisible(), true);
  await page.locator('[data-testid="landing-mobile-features"]').click();
  await page.waitForFunction(() => window.scrollY > 100);
  assert.equal(await page.locator('[data-testid="landing-mobile-menu"]').isVisible(), false);
  await context.close();
});

test('Projects: create, duplicate, search, export/import zip, delete, templates', async () => {
  const { page, context } = await newPage();
  await gotoProjects(page);
  assert.equal(await page.locator('[data-testid="project-card"]').count(), 1);
  assert.equal(await page.locator('.template-card').count(), 6);

  await page.locator('[data-testid="project-card"]').first().locator('[data-testid="project-duplicate"]').click();
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="project-card"]').length === 2);
  const names = await page.locator('[data-testid="project-card"] .project-name').allInnerTexts();
  assert.ok(names.includes('Refracting Ideas — Demo Paper copy'));

  await page.locator('#project-search-input').fill('copy');
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="project-card"]').length === 1);
  await page.locator('#project-search-input').fill('zzzz-no-match');
  await page.waitForSelector('.projects-empty');
  assert.match(await page.locator('.projects-empty').innerText(), /No projects match "zzzz-no-match"/);
  await page.locator('[data-testid="project-search-clear"]').click();
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="project-card"]').length === 2);

  const downloadPromise = page.waitForEvent('download');
  await page.locator('[data-testid="project-card"]').first().locator('[data-testid="project-export"]').click();
  const download = await downloadPromise;
  assert.match(download.suggestedFilename(), /\.zip$/);
  const zipPath = '/private/var/folders/8w/_wtn2fjn0vsctgj_68hpbr_00000gn/T/opencode/refract-e2e-export.zip';
  await download.saveAs(zipPath);
  const zipBytes = fs.readFileSync(zipPath);
  assert.equal(zipBytes.subarray(0, 2).toString(), 'PK');
  assert.ok(zipBytes.length > 2000);

  await page.locator('[data-testid="project-import-input"]').setInputFiles(zipPath);
  await page.waitForSelector('[data-testid="latex-editor-input"]', { timeout: 15000 });
  await page.waitForFunction(() => (document.querySelector('[data-testid="latex-editor-input"]')?.value || '').includes('\\documentclass'));
  const importedTitle = await page.locator('.project-title-text').innerText();
  assert.ok(importedTitle.length > 0);
  const importedFiles = await page.locator('[data-testid="file-row"]').evaluateAll((els) => els.map((e) => e.dataset.filePath));
  assert.deepEqual(importedFiles.sort(), ['figures/result.png', 'main.tex', 'references.bib', 'sections/approach.tex']);
  await page.locator('.editor-topbar .brand').click();
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="project-card"]').length === 3);

  // Delete modal: cancel keeps the project, confirm removes it.
  const beforeDelete = await page.locator('[data-testid="project-card"]').count();
  await page.locator('[data-testid="project-card"]').first().locator('[data-testid="project-delete"]').click();
  await page.waitForSelector('[data-testid="delete-project-modal"]');
  assert.match(await page.locator('[data-testid="delete-project-modal"]').innerText(), /cannot be undone/);
  await page.locator('[data-testid="cancel-delete-project"]').click();
  assert.equal(await page.locator('[data-testid="project-card"]').count(), beforeDelete);
  await page.locator('[data-testid="project-card"]').first().locator('[data-testid="project-delete"]').click();
  await page.locator('[data-testid="confirm-delete-project"]').click();
  await page.waitForFunction((count) => document.querySelectorAll('[data-testid="project-card"]').length === count - 1, beforeDelete);

  // Invalid zip produces a friendly error and no project.
  const badZip = resolve(qaDir, 'not-a-zip.tmp');
  fs.writeFileSync(badZip, 'definitely not a zip');
  await page.locator('[data-testid="project-import-input"]').setInputFiles(badZip);
  await page.waitForSelector('[data-testid="toast"]');
  assert.match(await page.locator('[data-testid="toast"]').innerText(), /not a valid \.zip/);
  fs.rmSync(badZip, { force: true });

  // New project button creates a blank article and opens it.
  await page.locator('[data-testid="new-project-button"]').click();
  await page.waitForSelector('[data-testid="latex-editor-input"]');
  assert.equal(await page.locator('.project-title-text').innerText(), 'Untitled project');
  assert.match(await page.locator('[data-testid="active-file-name"]').innerText(), /main\.tex/);
  await context.close();
});

test('Templates: every gallery template compiles to a real PDF', async () => {
  const { page, context } = await newPage();
  const compiled = [];
  for (const id of ['blank', 'research', 'two-column', 'letter', 'problemset', 'resume']) {
    await useTemplate(page, id);
    assert.equal(await page.locator('[data-testid="compile-error"]').count(), 0);
    const ok = await compileAndWait(page);
    assert.equal(ok, true, `${id} should compile`);
    const meta = await readPdfMeta(page);
    assert.equal(meta.head, '%PDF-', `${id} PDF header`);
    assert.ok(meta.size > 8000, `${id} PDF size ${meta.size}`);
    assert.equal(await page.locator('[data-testid="preview-status"]').innerText(), 'Ready');
    compiled.push(`${id}:${meta.size}`);
    if (id === 'research') {
      await page.waitForTimeout(1200);
      await shot(page, 'template-research-compiled.png');
    }
  }
  assert.equal(compiled.length, 5);
  await context.close();
}, { timeout: 480000 });

test('Editor: files, highlighting, snippets, autocomplete, uploads, autosave and reload', async () => {
  const { page, context } = await newPage();
  await useTemplate(page, 'blank');
  assert.equal(await page.locator('.project-title-text').innerText(), 'Blank article');

  // Rename project.
  await page.locator('[data-testid="project-title-button"]').click();
  await page.locator('[data-testid="rename-project-input"]').fill('QA Sandbox Paper');
  await page.locator('[data-testid="rename-project-submit"]').click();
  await page.waitForFunction(() => document.querySelector('.project-title-text')?.textContent === 'QA Sandbox Paper');

  // New file validation + creation.
  await page.locator('[data-testid="new-file-button"]').click();
  await page.locator('[data-testid="new-file-input"]').fill('../escape.tex');
  await page.locator('[data-testid="new-file-submit"]').click();
  await page.waitForSelector('[data-testid="modal-error"]');
  assert.match(await page.locator('[data-testid="modal-error"]').innerText(), /relative path|letters, numbers/i);
  await page.locator('[data-testid="new-file-input"]').fill('sections/extra.tex');
  await page.locator('[data-testid="new-file-submit"]').click();
  await page.waitForSelector('[data-testid="new-file-modal"]', { state: 'detached' });
  await page.waitForFunction(() => document.querySelector('[data-testid="active-file-name"]')?.textContent === 'sections/extra.tex');
  assert.equal(await page.locator('[data-testid="latex-editor-input"]').inputValue(), '');

  // Typing updates highlight, line numbers and word count.
  const extraSource = '\\section{Extra}\nHello $x^2$ % note\n\\textbf{Bold}\n';
  await page.locator('[data-testid="latex-editor-input"]').fill(extraSource);
  await page.waitForFunction(() => document.querySelectorAll('#latex-editor-highlight .tok-math').length > 0);
  const tokenClasses = await page.locator('#latex-editor-highlight span').evaluateAll((els) => [...new Set(els.map((e) => e.className))]);
  for (const cls of ['tok-command', 'tok-brace', 'tok-math', 'tok-comment', 'tok-plain']) assert.ok(tokenClasses.includes(cls), `missing ${cls}`);
  assert.equal(await page.locator('.line-no').count(), 4);
  assert.match(await page.locator('[data-testid="word-count"]').innerText(), /^\d+ words?$/);

  // Snippet palette inserts a full equation environment at the cursor.
  await page.locator('[data-testid="symbols-button"]').click();
  await page.waitForSelector('[data-testid="symbols-popover"]');
  await page.locator('[data-testid="snippet-equation"]').click();
  assert.ok((await page.locator('[data-testid="latex-editor-input"]').inputValue()).includes('\\begin{equation}'));
  await page.locator('[data-testid="toolbar-bold"]').click();
  assert.ok((await page.locator('[data-testid="latex-editor-input"]').inputValue()).includes('\\textbf{}'));

  // Rename file; active file and file tree follow.
  const extraRow = page.locator('[data-testid="file-row"][data-file-path="sections/extra.tex"]');
  await extraRow.locator('[data-testid="file-rename"]').click();
  await page.locator('[data-testid="rename-file-input"]').fill('sections/renamed.tex');
  await page.locator('[data-testid="rename-file-submit"]').click();
  await page.waitForSelector('[data-testid="file-row"][data-file-path="sections/renamed.tex"]');
  assert.equal(await page.locator('[data-testid="active-file-name"]').innerText(), 'sections/renamed.tex');

  // Main-file switching and switching it back.
  await page.locator('[data-testid="file-row"][data-file-path="sections/renamed.tex"] [data-testid="file-set-main"]').click();
  await page.waitForFunction(() => document.querySelector('.files-footer')?.textContent?.includes('sections/renamed.tex'));
  await page.locator('[data-testid="file-row"][data-file-path="main.tex"] [data-testid="file-set-main"]').click();
  await page.waitForFunction(() => document.querySelector('.files-footer')?.textContent?.includes('main.tex'));

  // Delete a non-main file; main cannot be deleted when it would leave no .tex file.
  await page.locator('[data-testid="file-row"][data-file-path="references.bib"] [data-testid="file-delete"]').click();
  await page.locator('[data-testid="delete-file-confirm"]').click();
  await page.waitForFunction(() => !document.querySelector('[data-testid="file-row"][data-file-path="references.bib"]'));

  // Upload a binary asset and view it.
  const pngBuffer = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==', 'base64');
  await page.locator('[data-testid="file-upload-input"]').setInputFiles({ name: 'plot.png', mimeType: 'image/png', buffer: pngBuffer });
  await page.waitForSelector('[data-testid="file-row"][data-file-path="plot.png"]');
  await page.waitForSelector('[data-testid="binary-pane"]');
  assert.equal(await page.locator('[data-testid="binary-pane"] img').count(), 1);
  await page.locator('[data-testid="file-row"][data-file-path="main.tex"] [data-testid="file-open"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="active-file-name"]')?.textContent === 'main.tex');

  // Recreate a bib file to exercise citation autocomplete.
  await page.locator('[data-testid="new-file-button"]').click();
  await page.locator('[data-testid="new-file-input"]').fill('references.bib');
  await page.locator('[data-testid="new-file-submit"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="active-file-name"]')?.textContent === 'references.bib');
  await page.locator('[data-testid="latex-editor-input"]').fill('@article{knuth1984, title={Literate Programming}, year={1984}}\n');
  await waitSaved(page);
  await page.locator('[data-testid="file-row"][data-file-path="main.tex"] [data-testid="file-open"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="active-file-name"]')?.textContent === 'main.tex');
  const mainBefore = await page.locator('[data-testid="latex-editor-input"]').inputValue();
  await page.locator('[data-testid="latex-editor-input"]').fill(mainBefore.replace('\\end{document}', '\\cite{knu\n\\end{document}'));
  await page.waitForSelector('[data-testid="autocomplete-menu"]');
  const citeItem = page.locator('[data-testid="autocomplete-item"][data-label="knuth1984"]');
  await citeItem.waitFor();
  await citeItem.click();
  assert.ok((await page.locator('[data-testid="latex-editor-input"]').inputValue()).includes('\\cite{knuth1984}'));

  // Command autocomplete via keyboard: type "\sec", accept the first suggestion with Enter.
  await page.locator('[data-testid="latex-editor-input"]').fill('\\sec');
  await page.waitForSelector('[data-testid="autocomplete-menu"]');
  assert.match(await page.locator('[data-testid="autocomplete-item"]').first().getAttribute('data-label'), /^\\sec/);
  await page.locator('[data-testid="latex-editor-input"]').press('Enter');
  assert.ok((await page.locator('[data-testid="latex-editor-input"]').inputValue()).startsWith('\\section{}'));

  // Tab inserts two spaces instead of moving focus.
  await page.locator('[data-testid="latex-editor-input"]').fill('abc');
  await page.locator('[data-testid="latex-editor-input"]').press('Tab');
  assert.equal(await page.locator('[data-testid="latex-editor-input"]').inputValue(), 'abc  ');

  // Autosave, persistence and reload.
  await page.locator('[data-testid="latex-editor-input"]').fill(`${extraSource}\n% persisted marker\n`);
  await waitSaved(page);
  const persisted = await page.evaluate(() => {
    const state = JSON.parse(localStorage.getItem('refract.workspace.v1'));
    return state.projects.some((p) => p.name === 'QA Sandbox Paper' && p.files.some((f) => f.path === 'main.tex' && f.content.includes('persisted marker')));
  });
  assert.equal(persisted, true);
  await page.reload({ waitUntil: 'load' });
  await page.waitForSelector('[data-testid="latex-editor-input"]');
  await page.waitForFunction(() => (document.querySelector('[data-testid="latex-editor-input"]')?.value || '').includes('persisted marker'));
  assert.equal(await page.locator('[data-testid="active-file-name"]').innerText(), 'main.tex');
  const filesAfterReload = await page.locator('[data-testid="file-row"]').evaluateAll((els) => els.map((e) => e.dataset.filePath));
  assert.ok(filesAfterReload.includes('plot.png') && filesAfterReload.includes('sections/renamed.tex'));
  await context.close();
});

test('Compile: real PDF, download, error log, local AI fix and recompile', async () => {
  const { page, context } = await newPage();
  await openSeed(page);
  assert.equal(await page.locator('[data-testid="preview-status"]').innerText(), 'Not compiled');
  const ok = await compileAndWait(page);
  assert.equal(ok, true);
  const meta = await readPdfMeta(page);
  assert.equal(meta.head, '%PDF-');
  assert.ok(meta.size > 50000, `expected multi-page PDF, got ${meta.size}`);
  assert.equal(await page.locator('[data-testid="preview-status"]').innerText(), 'Ready');
  assert.match(await page.locator('#pdf-preview').getAttribute('src'), /^blob:/);
  await page.waitForTimeout(1500);
  await shot(page, 'editor-compiled.png');

  const downloadPromise = page.waitForEvent('download');
  await page.locator('[data-testid="download-pdf"]').click();
  const download = await downloadPromise;
  assert.match(download.suggestedFilename(), /\.pdf$/);
  const pdfPath = resolve(qaDir, 'refract-demo.pdf');
  await download.saveAs(pdfPath);
  assert.equal(fs.readFileSync(pdfPath).subarray(0, 5).toString(), '%PDF-');

  // Break the document by removing \end{document}; engine must report an error and log.
  const broken = (await page.locator('[data-testid="latex-editor-input"]').inputValue()).replace('\\end{document}', '');
  await page.locator('[data-testid="latex-editor-input"]').fill(broken);
  const failed = await compileAndWait(page);
  assert.equal(failed, false);
  assert.match(await page.locator('[data-testid="preview-status"]').innerText(), /Error/);
  assert.ok((await page.locator('[data-testid="compile-error-message"]').innerText()).length > 5);
  const log = await page.locator('[data-testid="compile-log"]').innerText();
  assert.ok(log.length > 50);
  await shot(page, 'editor-compile-error.png');

  await page.locator('[data-testid="fix-with-ai"]').click();
  const fixCard = page.locator('[data-testid="proposal-card"]', { hasText: 'missing' }).last();
  await fixCard.waitFor({ timeout: 15000 });
  assert.match(await fixCard.innerText(), /\\end\{document\}/);
  await fixCard.locator('[data-testid="proposal-apply"]').click();
  await page.waitForFunction(() => (document.querySelector('[data-testid="latex-editor-input"]')?.value || '').includes('\\end{document}'));
  const fixed = await compileAndWait(page);
  assert.equal(fixed, true);
  assert.equal((await readPdfMeta(page)).head, '%PDF-');
  await context.close();
}, { timeout: 300000 });

test('AI (offline): proofread proposals apply/undo/dismiss, outline, stats, multiple chats', async () => {
  const { page, context } = await newPage();
  await openSeed(page);
  await page.locator('[data-testid="ai-suggestion-0"]').click();
  await page.waitForSelector('[data-testid="chat-message-assistant"]');
  const cards = page.locator('[data-testid="proposal-card"]');
  await cards.first().waitFor();
  assert.equal(await cards.count(), 2);
  assert.equal(await cards.first().getAttribute('data-status'), 'pending');
  assert.match(await cards.first().locator('.proposal-summary').innerText(), /in order to/i);
  assert.match(await cards.first().locator('.diff-before').innerText(), /In order to keep manuscripts/);
  assert.match(await cards.first().locator('.diff-after').innerText(), /To keep manuscripts/);
  assert.match(await page.locator('[data-testid="chat-message-assistant"]').last().innerText(), /Offline assistant/);
  await shot(page, 'editor-ai-proposal.png');

  const original = await page.locator('[data-testid="latex-editor-input"]').inputValue();
  await cards.first().locator('[data-testid="proposal-apply"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="latex-editor-input"]')?.value.includes('editor uses WebAssembly'));
  assert.equal(await cards.first().getAttribute('data-status'), 'applied');
  await cards.first().locator('[data-testid="proposal-undo"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="latex-editor-input"]')?.value.includes('In order to keep manuscripts'));
  assert.equal(await cards.first().getAttribute('data-status'), 'pending');
  assert.equal(await page.locator('[data-testid="latex-editor-input"]').inputValue(), original);
  await cards.first().locator('[data-testid="proposal-dismiss"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="proposal-card"]')?.dataset.status === 'dismissed');
  assert.equal(await cards.first().locator('[data-testid="proposal-apply"]').count(), 0);
  assert.equal(await page.locator('[data-testid="ai-context"]').innerText(), 'Full project in context · 4 files · 703 words');

  // New chat -> outline suggestion.
  await page.locator('[data-testid="ai-new-chat"]').click();
  await page.waitForSelector('.ai-onboarding');
  await page.locator('[data-testid="ai-suggestion-2"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="chat-message-assistant"]')?.innerText.includes('Outline of main.tex'));
  const outlineText = await page.locator('[data-testid="chat-message-assistant"]').last().innerText();
  assert.match(outlineText, /Introduction/);
  assert.match(outlineText, /Conclusion/);
  assert.match(outlineText, /line \d+/);
  assert.equal(await page.locator('#ai-thread-select option').count(), 3);

  // Stats + offline fallback in the same thread.
  await page.locator('#ai-input').fill('Show stats for this paper');
  await page.locator('#ai-input').press('Enter');
  await page.waitForFunction(() => document.querySelector('[data-testid="chat-message-assistant"]:last-of-type')?.innerText.includes('bibliography entries'));
  const statsText = await page.locator('[data-testid="chat-message-assistant"]').last().innerText();
  assert.match(statsText, /\d+ words/);
  assert.match(statsText, /3 bibliography entries/);
  await page.locator('#ai-input').fill('Draft a brand new introduction for me');
  await page.locator('#ai-send').click();
  await page.waitForFunction(() => [...document.querySelectorAll('[data-testid="chat-message-assistant"]')].pop()?.innerText.includes('offline assistant'));
  assert.match(await page.locator('[data-testid="chat-message-assistant"]').last().innerText(), /Settings/);

  // Switch back to the first thread, then delete the active thread.
  const options = await page.locator('#ai-thread-select option').evaluateAll((els) => els.map((e) => ({ value: e.value, text: e.textContent })));
  const proofreadOption = options.find((o) => o.text.includes('Proofread'));
  assert.ok(proofreadOption);
  await page.locator('#ai-thread-select').selectOption(proofreadOption.value);
  await page.waitForFunction(() => document.querySelector('[data-testid="chat-message-assistant"]')?.innerText.includes('suggested revisions'));
  await page.locator('[data-testid="ai-delete-chat"]').click();
  await page.waitForFunction(() => document.querySelectorAll('#ai-thread-select option').length === 2);
  await page.locator('[data-testid="ai-close"]').click();
  assert.equal(await page.locator('[data-testid="ai-panel"]').count(), 0);
  await page.locator('[data-testid="toggle-ai"]').click();
  await page.waitForSelector('[data-testid="ai-panel"]');
  await context.close();
});

test('AI (ChatGPT): request shape, apply/undo, 401 handling and error-free history', async () => {
  const { page, context } = await newPage();
  await openSeed(page);
  await configureProvider(page, { provider: 'chatgpt', url: `${BASE}/mock/openai/v1`, model: 'gpt-6.2-sol', key: 'sk-test-123' });
  assert.equal(await page.locator('[data-testid="ai-mode"]').innerText(), 'gpt-6.2-sol');
  const requests = [];
  let status = 200;
  await page.route('**/mock/openai/v1/chat/completions', async (route) => {
    const request = route.request();
    requests.push({ headers: request.headers(), body: request.postDataJSON() });
    if (status !== 200) {
      await route.fulfill({ status, contentType: 'application/json', body: JSON.stringify({ error: { message: 'Incorrect API key provided.' } }) });
      return;
    }
    const reply = {
      reply: 'Tightened the conclusion.',
      edits: [{ path: 'main.tex', search: 'The result is a writing environment that is fast, transparent, and portable.', replace: 'The result is a fast, transparent, and portable writing environment.', summary: 'Tighten conclusion' }],
    };
    await route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ choices: [{ message: { role: 'assistant', content: JSON.stringify(reply) } }] }) });
  });
  await page.locator('#ai-input').fill('Tighten my conclusion.');
  await page.locator('#ai-send').click();
  await page.waitForSelector('[data-testid="proposal-card"]');
  assert.equal(requests.length, 1);
  assert.equal(requests[0].headers.authorization, 'Bearer sk-test-123');
  assert.equal(requests[0].body.model, 'gpt-6.2-sol');
  assert.equal('temperature' in requests[0].body, false);
  assert.equal(requests[0].body.messages[0].role, 'system');
  assert.match(requests[0].body.messages[0].content, /PROJECT: Refracting Ideas/);
  assert.match(requests[0].body.messages[0].content, /\\end\{document\}/);
  assert.deepEqual(requests[0].body.messages.map((m) => m.role), ['system', 'user']);
  const card = page.locator('[data-testid="proposal-card"]').last();
  await card.locator('[data-testid="proposal-apply"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="latex-editor-input"]')?.value.includes('The result is a fast, transparent, and portable writing environment.'));
  await card.locator('[data-testid="proposal-undo"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="latex-editor-input"]')?.value.includes('The result is a writing environment that is fast, transparent, and portable.'));

  // Provider error: 401 becomes an error bubble and is not sent back as context.
  page.allowConsole(/status of 401/);
  status = 401;
  await page.locator('#ai-input').fill('Try again with a bad key');
  await page.locator('#ai-send').click();
  await page.waitForFunction(() => [...document.querySelectorAll('[data-testid="chat-message-assistant"]')].pop()?.innerText.includes('ChatGPT rejected the API key (401)'));
  assert.equal(await page.locator('.msg-bubble.error').count(), 1);
  status = 200;
  await page.locator('#ai-input').fill('Now try again');
  await page.locator('#ai-send').click();
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="chat-message-assistant"]').length === 4);
  assert.equal(requests.length, 3);
  assert.equal(requests[2].body.messages.some((m) => m.content.includes('rejected the API key')), false);
  assert.deepEqual(requests[2].body.messages.map((m) => m.role), ['system', 'user', 'assistant', 'user']);
  await context.close();
});

test('AI (Claude): Anthropic Messages API defaults, headers, body and proposal undo', async () => {
  const { page, context } = await newPage();
  await openSeed(page);
  await openSettings(page);
  await page.locator('[data-testid="settings-provider-claude"]').click();
  await page.waitForFunction(() => document.querySelector('#settings-ai-url')?.value === 'https://api.anthropic.com/v1');
  assert.equal(await page.locator('#settings-ai-model').inputValue(), 'claude-sonnet-5-6');
  assert.equal(await page.locator('#settings-ai-url').getAttribute('readonly'), null);
  assert.deepEqual(await page.locator('#ai-model-options option').evaluateAll((els) => els.map((e) => e.value)), ['claude-sonnet-5-6', 'claude-opus-5-6', 'claude-fable-5-2', 'claude-haiku-5-5', 'claude-opus-4-8']);
  await page.locator('#settings-ai-url').fill(`${BASE}/mock/anthropic/v1`);
  await page.locator('#settings-ai-key').fill('sk-ant-test');
  await saveSettings(page);
  assert.equal(await page.locator('[data-testid="ai-mode"]').innerText(), 'claude-sonnet-5-6');
  let captured = null;
  await page.route('**/mock/anthropic/v1/messages', async (route) => {
    const request = route.request();
    captured = { headers: request.headers(), body: request.postDataJSON() };
    const reply = { reply: 'I tightened the opening sentence.', edits: [{ path: 'main.tex', search: 'In order to keep manuscripts private by default', replace: 'To keep manuscripts private by default', summary: 'Tighten opening phrase' }] };
    await route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ content: [{ type: 'thinking', thinking: 'hidden' }, { type: 'text', text: JSON.stringify(reply) }] }) });
  });
  await page.locator('#ai-input').fill('Tighten my abstract opening.');
  await page.locator('#ai-send').click();
  await page.waitForSelector('[data-testid="proposal-card"]');
  assert.equal(captured.headers['x-api-key'], 'sk-ant-test');
  assert.equal(captured.headers.authorization, undefined);
  assert.equal(captured.headers['anthropic-version'], '2026-10-21');
  assert.equal(captured.headers['anthropic-dangerous-direct-browser-access'], 'true');
  assert.deepEqual(Object.keys(captured.body).sort(), ['max_tokens', 'messages', 'model', 'system']);
  assert.equal(captured.body.max_tokens, 4096);
  assert.equal(captured.body.model, 'claude-sonnet-5-6');
  assert.match(captured.body.system, /single JSON object/);
  assert.match(captured.body.system, /PROJECT: Refracting Ideas/);
  assert.deepEqual(captured.body.messages.map((m) => m.role), ['user']);
  const card = page.locator('[data-testid="proposal-card"]').last();
  await card.locator('[data-testid="proposal-apply"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="latex-editor-input"]')?.value.includes('To keep manuscripts private by default'));
  await card.locator('[data-testid="proposal-undo"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="latex-editor-input"]')?.value.includes('In order to keep manuscripts private by default'));
  await context.close();
});

test('AI (OpenCode Go): proxy request, stable session header per thread, new chat rotates session', async () => {
  const { page, context } = await newPage();
  await openSeed(page);
  await openSettings(page);
  await page.locator('[data-testid="settings-provider-opencode-go"]').click();
  await page.waitForFunction(() => document.querySelector('#settings-ai-url')?.value === 'https://opencode.ai/inference/go/openai/v1');
  assert.equal(await page.locator('#settings-ai-url').getAttribute('readonly'), 'readonly');
  assert.equal(await page.locator('#settings-ai-model').inputValue(), 'glm-5.3');
  assert.ok((await page.locator('#ai-model-options option').evaluateAll((els) => els.map((e) => e.value))).includes('kimi-k3.1-pro'));
  assert.match(await page.locator('[data-testid="settings-key-hint"]').innerText(), /opencode-session|proxy/i);
  await page.locator('#settings-ai-key').fill('oc_test_key_123');
  await saveSettings(page);
  assert.equal(await page.locator('[data-testid="ai-mode"]').innerText(), 'glm-5.3');
  const requests = [];
  await page.route('**/api/ai/opencode-go', async (route) => {
    const request = route.request();
    requests.push({ url: request.url(), headers: request.headers(), body: request.postDataJSON() });
    const reply = { reply: 'Added a concrete sentence.', edits: [{ path: 'main.tex', search: 'Three principles guide the workspace.', replace: 'Three principles guide the workspace and its review loop.', summary: 'Clarify the design principles' }] };
    await route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ choices: [{ message: { content: JSON.stringify(reply) } }] }) });
  });
  await page.locator('[data-testid="ai-new-chat"]').click();
  await page.locator('#ai-input').fill('Polish the design principles paragraph.');
  await page.locator('#ai-send').click();
  await page.waitForSelector('[data-testid="proposal-card"]');
  assert.equal(requests.length, 1);
  assert.equal(requests[0].url, `${BASE}/api/ai/opencode-go`);
  assert.equal(requests[0].headers.authorization, 'Bearer oc_test_key_123');
  assert.match(requests[0].headers['x-opencode-session'], /^ses_chat_[a-f0-9]+$/);
  assert.equal(requests[0].body.session, requests[0].headers['x-opencode-session']);
  assert.equal(requests[0].body.model, 'glm-5.3');
  assert.equal(requests[0].body.messages.length, 2);
  const firstSession = requests[0].headers['x-opencode-session'];
  await page.locator('#ai-input').fill('Make it even clearer.');
  await page.locator('#ai-send').click();
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="chat-message-assistant"]').length === 2);
  assert.equal(requests.length, 2);
  assert.equal(requests[1].headers['x-opencode-session'], firstSession);
  assert.equal(requests[1].body.messages.length, 4);
  // Apply the proposal once.
  await page.locator('[data-testid="proposal-card"]').last().locator('[data-testid="proposal-apply"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="latex-editor-input"]')?.value.includes('Three principles guide the workspace and its review loop.'));
  // New chat gets a fresh session id.
  await page.locator('[data-testid="ai-new-chat"]').click();
  await page.locator('#ai-input').fill('Start a separate task.');
  await page.locator('#ai-send').click();
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="chat-message-assistant"]').length === 3);
  assert.equal(requests.length, 3);
  assert.notEqual(requests[2].headers['x-opencode-session'], firstSession);
  assert.equal(requests[2].body.messages.length, 2);
  await context.close();
});

test('Sources: OpenAlex results, BibTeX append, cite insertion, citation picker and errors', async () => {
  const { page, context } = await newPage();
  let openAlexUrl = '';
  let fail = false;
  await page.route('https://api.openalex.org/works**', async (route) => {
    openAlexUrl = route.request().url();
    if (fail) {
      await route.fulfill({ status: 500, contentType: 'application/json', headers: { 'access-control-allow-origin': '*' }, body: '{"error":"down"}' });
      return;
    }
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      headers: { 'access-control-allow-origin': '*' },
      body: JSON.stringify({
        results: [
          {
            id: 'https://openalex.org/W1', doi: 'https://doi.org/10.48550/arXiv.1706.03762', title: 'Attention Is All You Need', publication_year: 2017, cited_by_count: 123456,
            authorships: [{ author: { display_name: 'Ashish Vaswani' } }, { author: { display_name: 'Noam Shazeer' } }, { author: { display_name: 'Niki Parmar' } }, { author: { display_name: 'Jakob Uszkoreit' } }],
            primary_location: { landing_page_url: 'https://example.org/a', source: { display_name: 'NeurIPS' } }, open_access: { oa_url: 'https://arxiv.org/pdf/1706.03762' },
          },
          {
            id: 'https://openalex.org/W2', doi: null, title: 'A Survey of Retrieval Methods', publication_year: 2024, cited_by_count: 42,
            authorships: [{ author: { display_name: 'Jane Doe' } }], primary_location: { source: null },
          },
        ],
      }),
    });
  });
  await openSeed(page);
  await page.locator('[data-testid="sidebar-tab-sources"]').click();
  assert.equal(await page.locator('[data-testid="bib-entry"]').count(), 3);
  await page.locator('#lit-search-input').fill('attention');
  await page.locator('[data-testid="lit-search-button"]').click();
  await page.waitForSelector('[data-testid="lit-result"]');
  assert.match(openAlexUrl, /search=attention/);
  assert.match(openAlexUrl, /per-page=8/);
  assert.equal(await page.locator('[data-testid="lit-result"]').count(), 2);
  assert.match(await page.locator('.lit-source').innerText(), /2 RESULTS FROM OPENALEX/i);
  // Existing seed entry is detected as already in the bibliography.
  const first = page.locator('[data-testid="lit-result"]').first();
  assert.match(await first.innerText(), /In bibliography/);
  assert.equal(await first.locator('[data-testid="lit-add-cite"]').count(), 0);
  // Put the cursor at the end of main.tex and add the second paper with a citation.
  await page.locator('[data-testid="latex-editor-input"]').evaluate((el) => { el.focus(); el.setSelectionRange(el.value.length, el.value.length); });
  await page.locator('[data-testid="lit-result"]').nth(1).locator('[data-testid="lit-add-cite"]').click();
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="bib-entry"]').length === 4);
  const keys = await page.locator('[data-testid="bib-entry"]').evaluateAll((els) => els.map((e) => e.dataset.bibKey));
  assert.ok(keys.includes('doe2024survey'));
  assert.ok((await page.locator('[data-testid="latex-editor-input"]').inputValue()).endsWith('\\cite{doe2024survey}'));
  const bibContent = await page.evaluate(() => JSON.parse(localStorage.getItem('refract.workspace.v1')).projects[0].files.find((f) => f.path === 'references.bib').content);
  assert.ok((await page.locator('[data-testid="bib-entry"]').count()) === 4);
  // Wait for save and verify BibTeX was persisted.
  await waitSaved(page);
  const savedBib = await page.evaluate(() => JSON.parse(localStorage.getItem('refract.workspace.v1')).projects[0].files.find((f) => f.path === 'references.bib').content);
  assert.match(savedBib, /@misc\{doe2024survey,/);
  assert.match(savedBib, /title = \{\{A Survey of Retrieval Methods\}\}/);
  // Cite button on the new bibliography card inserts another citation.
  await page.locator('[data-testid="bib-entry"][data-bib-key="doe2024survey"] [data-testid="bib-cite-button"]').click();
  assert.ok((await page.locator('[data-testid="latex-editor-input"]').inputValue()).includes('\\cite{doe2024survey}\\cite{doe2024survey}'));
  // Citation picker lists all entries and inserts at the cursor.
  await page.locator('[data-testid="toolbar-cite"]').click();
  await page.waitForSelector('[data-testid="citation-modal"]');
  assert.equal(await page.locator('.citation-option').count(), 4);
  await page.locator('.citation-option').first().click();
  await page.waitForSelector('[data-testid="citation-modal"]', { state: 'detached' });
  assert.ok((await page.locator('[data-testid="latex-editor-input"]').inputValue()).endsWith('\\cite{shannon1948mathematical}'));
  await page.locator('.sidebar-content').evaluate((el) => { el.scrollTop = 0; });
  await shot(page, 'sources.png');

  // Failure path: OpenAlex 500 + Crossref 503 -> inline error.
  page.allowConsole(/status of (500|503)/);
  await page.route('https://api.crossref.org/works**', (route) => route.fulfill({ status: 503, contentType: 'text/plain', headers: { 'access-control-allow-origin': '*' }, body: 'down' }));
  fail = true;
  await page.locator('#lit-search-input').fill('quantum gravity');
  await page.locator('[data-testid="lit-search-button"]').click();
  await page.waitForSelector('[data-testid="lit-error"]', { timeout: 15000 });
  assert.match(await page.locator('[data-testid="lit-error"]').innerText(), /unavailable right now/);
  assert.equal(await page.locator('[data-testid="lit-result"]').count(), 0);
  await context.close();
});

test('Review notes and version history: comment lifecycle, snapshots, safety restore, delete', async () => {
  const { page, context } = await newPage();
  await useTemplate(page, 'blank');
  await page.locator('[data-testid="latex-editor-input"]').evaluate((el) => {
    el.focus();
    const start = el.value.indexOf('Begin writing here.');
    el.setSelectionRange(start, start + 'Begin writing here.'.length);
    el.dispatchEvent(new Event('select', { bubbles: true }));
  });
  await page.locator('[data-testid="sidebar-tab-comments"]').click();
  await page.locator('[data-testid="new-comment-button"]').click();
  const quote = await page.locator('.comment-composer .comment-quote').innerText();
  assert.match(quote, /main\.tex:\d+/);
  assert.match(quote, /Begin writing here\./);
  await page.locator('[data-testid="comment-body-input"]').fill('Can we make this claim more specific?');
  await page.locator('[data-testid="comment-post"]').click();
  await page.waitForSelector('[data-testid="comment-card"]');
  const cardText = await page.locator('[data-testid="comment-card"]').innerText();
  assert.match(cardText, /Researcher/);
  assert.match(cardText, /Can we make this claim more specific\?/);
  assert.match(cardText, /Begin writing here\./);
  await page.locator('[data-testid="comment-resolve"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="comment-card"]')?.classList.contains('resolved'));
  assert.match(await page.locator('[data-testid="comment-resolve"]').innerText(), /Reopen/);
  await page.locator('[data-testid="comment-resolve"]').click();
  await page.waitForFunction(() => !document.querySelector('[data-testid="comment-card"]')?.classList.contains('resolved'));
  await page.locator('[data-testid="comment-jump"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="latex-editor-input"]')?.value.slice(document.querySelector('[data-testid="latex-editor-input"]').selectionStart, document.querySelector('[data-testid="latex-editor-input"]').selectionEnd) === 'Begin writing here.');

  // Snapshot through the modal.
  await page.locator('[data-testid="open-history"]').click();
  await page.waitForSelector('[data-testid="history-modal"]');
  await page.locator('[data-testid="history-snapshot"]').click();
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="version-row"]').length === 1);
  await page.locator('[data-testid="history-modal"] .modal-head .icon-btn').click();
  await shot(page, 'history-after-snapshot.png').catch(() => {});

  // Edit then snapshot with Ctrl/⌘+S.
  const baseSource = await page.locator('[data-testid="latex-editor-input"]').inputValue();
  await page.locator('[data-testid="latex-editor-input"]').fill(`${baseSource}\n% CHANGE_ONE\n`);
  await waitSaved(page);
  await page.keyboard.press('Meta+s');
  await page.waitForSelector('[data-testid="toast"]');
  assert.match(await page.locator('[data-testid="toast"]').innerText(), /Snapshot saved/);
  await page.locator('[data-testid="open-history"]').click();
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="version-row"]').length === 2);
  await page.locator('[data-testid="history-modal"] .modal-head .icon-btn').click();

  // Change again, then restore the newest snapshot (which still has CHANGE_ONE).
  await page.locator('[data-testid="latex-editor-input"]').fill(`${baseSource}\n% CHANGE_ONE\n% CHANGE_TWO\n`);
  await waitSaved(page);
  await page.locator('[data-testid="open-history"]').click();
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="version-row"]').length === 2);
  await page.locator('[data-testid="version-restore"]').first().click();
  await page.waitForFunction(() => {
    const value = document.querySelector('[data-testid="latex-editor-input"]')?.value || '';
    return value.includes('CHANGE_ONE') && !value.includes('CHANGE_TWO');
  });
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="version-row"]').length === 3);
  assert.match(await page.locator('[data-testid="version-row"]').last().innerText(), /Before restoring/);
  await shot(page, 'history-modal.png');
  // Delete the oldest snapshot.
  await page.locator('[data-testid="version-row"]').last().locator('[data-testid="version-delete"]').click();
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="version-row"]').length === 2);
  await page.locator('[data-testid="history-modal"] .modal-head .icon-btn').click();

  // Comment survives reload.
  await waitSaved(page);
  await page.reload({ waitUntil: 'load' });
  await page.waitForSelector('[data-testid="latex-editor-input"]');
  await page.locator('[data-testid="sidebar-tab-comments"]').click();
  assert.equal(await page.locator('[data-testid="comment-card"]').count(), 1);
  await page.locator('[data-testid="comment-delete"]').click();
  await page.waitForFunction(() => document.querySelectorAll('[data-testid="comment-card"]').length === 0);
  await context.close();
});

test('Share links: copy, round-trip in fresh browser, import copy, read-only preview and bad links', async () => {
  const { page, context } = await newPage({ permissions: ['clipboard-read', 'clipboard-write'] });
  await useTemplate(page, 'letter');
  const source = await page.locator('[data-testid="latex-editor-input"]').inputValue();
  await page.locator('[data-testid="latex-editor-input"]').fill(`${source}\n% shared-marker-42\n`);
  await waitSaved(page);
  // A configured key must never leak into the share link.
  await configureProvider(page, { provider: 'chatgpt', key: 'sk-secret-share-test' });
  await page.locator('[data-testid="open-share"]').click();
  await page.waitForSelector('[data-testid="share-modal"]');
  const link = await page.locator('#share-link-input').inputValue();
  assert.ok(link.startsWith(`${BASE}/#/share/`));
  assert.ok(link.length < 20000, `letter share link length ${link.length}`);
  assert.equal(link.includes('sk-secret-share-test'), false);
  assert.match(await page.locator('[data-testid="share-length"]').innerText(), /characters/);
  await page.locator('[data-testid="share-copy-link"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="toast"]')?.textContent?.includes('copied'));
  const clipboard = await page.evaluate(() => navigator.clipboard.readText());
  assert.equal(clipboard, link);
  await shot(page, 'share-modal.png');
  await page.locator('[data-testid="share-modal"] .modal-head .icon-btn').click();

  // Fresh browser context: no shared storage.
  const second = await newPage();
  const page2 = second.page;
  await page2.goto(link, { waitUntil: 'load' });
  await page2.waitForSelector('[data-testid="share-import"]');
  assert.equal(await page2.locator('h1').innerText(), 'Cover letter');
  assert.match(await page2.locator('.share-hero .hero-sub').innerText(), /1 file/);
  assert.match(await page2.locator('.readonly-code').innerText(), /shared-marker-42/);
  assert.equal(await page2.locator('[data-testid="latex-editor-input"]').count(), 0);
  await shot(page2, 'share-preview.png');
  await page2.locator('[data-testid="share-import"]').click();
  await page2.waitForSelector('[data-testid="latex-editor-input"]');
  await page2.waitForFunction(() => (document.querySelector('[data-testid="latex-editor-input"]')?.value || '').includes('shared-marker-42'));
  assert.equal(await page2.locator('.project-title-text').innerText(), 'Cover letter');
  assert.equal(await page2.locator('[data-testid="file-row"]').count(), 1);
  // The imported copy is editable in the new browser.
  const imported = await page2.locator('[data-testid="latex-editor-input"]').inputValue();
  await page2.locator('[data-testid="latex-editor-input"]').fill(`${imported}\n% edited-after-import\n`);
  await waitSaved(page2);
  assert.equal(await page2.evaluate(() => JSON.parse(localStorage.getItem('refract.workspace.v1')).projects.some((p) => p.name === 'Cover letter' && p.files.some((f) => f.content.includes('edited-after-import')))), true);
  await second.context.close();

  // Malformed share code shows a helpful error, not a crash.
  const broken = await newPage();
  await broken.page.goto(`${BASE}/#/share/not-a-valid-code`, { waitUntil: 'load' });
  await broken.page.waitForSelector('[data-testid="share-error"]');
  assert.match(await broken.page.locator('[data-testid="share-error"]').innerText(), /not readable|not valid/i);
  await broken.page.locator('[data-testid="share-error-home"]').click();
  await broken.page.waitForSelector('[data-testid="landing-cta-primary"]');
  // Unknown project + unknown route states.
  await broken.page.goto(`${BASE}/#/project/prj_missing`, { waitUntil: 'load' });
  await broken.page.waitForSelector('[data-testid="project-not-found"]');
  await broken.page.goto(`${BASE}/#/nope`, { waitUntil: 'load' });
  await broken.page.waitForSelector('.notfound-card');
  await broken.page.locator('.notfound-card button', { hasText: 'Open workspace' }).click();
  await broken.page.waitForSelector('[data-testid="project-card"]');
  await broken.context.close();
});

test('Live co-editing: presence, bidirectional edits, synced comments and clean leave', async () => {
  const first = await newPage();
  const page = first.page;
  await openSeed(page);
  const projectUrl = page.url();
  const second = await newPage({ viewport: { width: 1440, height: 900 } });
  const page2 = second.page;
  await page2.goto(projectUrl, { waitUntil: 'load' });
  await page2.waitForSelector('[data-testid="latex-editor-input"]');
  await page.waitForFunction(() => document.querySelector('[data-testid="presence"]')?.dataset.peers === '1', null, { timeout: 8000 });
  await page2.waitForFunction(() => document.querySelector('[data-testid="presence"]')?.dataset.peers === '1', null, { timeout: 8000 });
  assert.match(await page.locator('[data-testid="presence"]').innerText(), /2 live/);
  assert.match(await page2.locator('[data-testid="presence"]').innerText(), /2 live/);

  const original = await page.locator('[data-testid="latex-editor-input"]').inputValue();
  await page.locator('[data-testid="latex-editor-input"]').fill(`${original}\n% live-from-tab-one\n`);
  await page2.waitForFunction(() => (document.querySelector('[data-testid="latex-editor-input"]')?.value || '').includes('live-from-tab-one'));
  const fromTwo = await page2.locator('[data-testid="latex-editor-input"]').inputValue();
  await page2.locator('[data-testid="latex-editor-input"]').fill(fromTwo.replace('live-from-tab-one', 'live-from-tab-two'));
  await page.waitForFunction(() => (document.querySelector('[data-testid="latex-editor-input"]')?.value || '').includes('live-from-tab-two'));

  await page.locator('[data-testid="sidebar-tab-comments"]').click();
  await page.locator('[data-testid="new-comment-button"]').click();
  await page.locator('[data-testid="comment-body-input"]').fill('Synced review note');
  await page.locator('[data-testid="comment-post"]').click();
  await page2.locator('[data-testid="sidebar-tab-comments"]').click();
  await page2.waitForFunction(() => [...document.querySelectorAll('[data-testid="comment-card"]')].some((el) => el.textContent.includes('Synced review note')));

  await second.context.close();
  await page.waitForFunction(() => document.querySelector('[data-testid="presence"]')?.dataset.peers === '0', null, { timeout: 6000 });
  assert.match(await page.locator('[data-testid="presence"]').innerText(), /1 live/);
  await waitSaved(page);
  await page.reload({ waitUntil: 'load' });
  await page.waitForSelector('[data-testid="latex-editor-input"]');
  await page.waitForFunction(() => (document.querySelector('[data-testid="latex-editor-input"]')?.value || '').includes('live-from-tab-two'));
  await page.locator('[data-testid="sidebar-tab-comments"]').click();
  assert.equal(await page.locator('[data-testid="comment-card"]').count(), 1);
  await first.context.close();
});

test('Settings and theme: providers, validation, author, engine, dark mode persistence', async () => {
  const { page, context } = await newPage();
  await gotoProjects(page);
  await openSettings(page);
  assert.deepEqual(await page.locator('.provider-card').evaluateAll((els) => els.map((e) => e.dataset.testid)), ['settings-provider-opencode-go', 'settings-provider-chatgpt', 'settings-provider-claude']);
  assert.equal(await page.locator('.provider-card.active').getAttribute('data-testid'), 'settings-provider-chatgpt');
  assert.equal(await page.locator('#settings-ai-url').inputValue(), 'https://api.openai.com/v1');
  assert.equal(await page.locator('#settings-ai-model').inputValue(), 'gpt-6.3-astra');
  assert.match(await page.locator('[data-testid="settings-ai-status"]').innerText(), /Offline assistant only/);
  await shot(page, 'settings-providers.png');

  // OpenCode Go selection: fixed URL, default model, key cleared, proxy note.
  await page.locator('#settings-ai-key').fill('sk-old-key');
  await page.locator('[data-testid="settings-provider-opencode-go"]').click();
  await page.waitForFunction(() => document.querySelector('#settings-ai-url')?.value === 'https://opencode.ai/inference/go/openai/v1');
  assert.equal(await page.locator('#settings-ai-model').inputValue(), 'glm-5.3');
  assert.equal(await page.locator('#settings-ai-key').inputValue(), '');
  assert.equal(await page.locator('#settings-ai-url').getAttribute('readonly'), 'readonly');
  assert.match(await page.locator('[data-testid="settings-key-hint"]').innerText(), /x-opencode-session/);

  // Claude selection + invalid URL validation.
  await page.locator('[data-testid="settings-provider-claude"]').click();
  await page.waitForFunction(() => document.querySelector('#settings-ai-url')?.value === 'https://api.anthropic.com/v1');
  await page.locator('#settings-ai-url').fill('not a url');
  await page.locator('#settings-ai-key').fill('sk-ant-test');
  await page.locator('[data-testid="settings-save"]').click();
  await page.waitForSelector('[data-testid="settings-error"]');
  assert.match(await page.locator('[data-testid="settings-error"]').innerText(), /valid http\(s\) base URL/);
  // Fix URL, change profile/theme/engine and save.
  await page.locator('#settings-ai-url').fill('https://api.anthropic.com/v1');
  await page.locator('#settings-author').fill('Ada Lovelace');
  await page.locator('[data-testid="settings-theme-dark"]').click();
  await page.locator('#settings-engine').selectOption('pdflatex');
  await saveSettings(page);
  assert.equal(await page.evaluate(() => document.documentElement.getAttribute('data-theme')), 'dark');
  assert.equal(await page.evaluate(() => JSON.parse(localStorage.getItem('refract.workspace.v1')).settings.aiProvider), 'claude');
  assert.equal(await page.evaluate(() => JSON.parse(localStorage.getItem('refract.workspace.v1')).settings.aiApiKey), 'sk-ant-test');
  assert.equal(await page.evaluate(() => JSON.parse(localStorage.getItem('refract.workspace.v1')).settings.compileEngine), 'pdflatex');
  assert.equal(await page.evaluate(() => JSON.parse(localStorage.getItem('refract.workspace.v1')).settings.authorName), 'Ada Lovelace');
  await shot(page, 'dashboard-dark.png');

  // Persistence across reload, and editor picks up the configured provider + author.
  await page.reload({ waitUntil: 'load' });
  await page.waitForSelector('[data-testid="project-card"]');
  assert.equal(await page.evaluate(() => document.documentElement.getAttribute('data-theme')), 'dark');
  await openSettings(page);
  assert.equal(await page.locator('.provider-card.active').getAttribute('data-testid'), 'settings-provider-claude');
  assert.equal(await page.locator('#settings-author').inputValue(), 'Ada Lovelace');
  assert.equal(await page.locator('#settings-ai-model').inputValue(), 'claude-sonnet-5-6');
  assert.equal(await page.locator('#settings-engine').inputValue(), 'pdflatex');
  assert.match(await page.locator('[data-testid="settings-ai-status"]').innerText(), /Claude configured/);
  await page.locator('[data-testid="settings-cancel"]').click();

  await page.locator('[data-testid="project-open"]').first().click();
  await page.waitForSelector('[data-testid="latex-editor-input"]');
  assert.equal(await page.locator('[data-testid="ai-mode"]').innerText(), 'claude-sonnet-5-6');
  assert.match(await page.locator('.ai-connect-note').innerText(), /Using Claude · claude-sonnet-5-6/);
  await page.locator('[data-testid="sidebar-tab-comments"]').click();
  await page.locator('[data-testid="new-comment-button"]').click();
  await page.locator('[data-testid="comment-body-input"]').fill('Dark mode author check');
  await page.locator('[data-testid="comment-post"]').click();
  await page.waitForSelector('[data-testid="comment-card"]');
  assert.match(await page.locator('[data-testid="comment-card"]').innerText(), /Ada Lovelace/);
  await page.waitForTimeout(1000);
  await shot(page, 'editor-dark.png');

  // Toggle back to light with the topbar button; reset AI key so later tests stay offline.
  await page.locator('[data-testid="theme-toggle"]').click();
  assert.equal(await page.evaluate(() => document.documentElement.getAttribute('data-theme')), 'light');
  await context.close();
});

test('Mobile: landing, dashboard and editor remain usable at 390×844', async () => {
  const { page, context } = await newPage({ viewport: { width: 390, height: 844 } });
  await page.goto(BASE, { waitUntil: 'load' });
  await page.waitForSelector('[data-testid="landing-cta-primary"]');
  let overflow = await noOverflow(page);
  assert.ok(overflow.scrollWidth <= overflow.innerWidth + 1, `landing ${JSON.stringify(overflow)}`);
  await page.locator('[data-testid="landing-cta-primary"]').click();
  await page.waitForSelector('[data-testid="project-card"]');
  overflow = await noOverflow(page);
  assert.ok(overflow.scrollWidth <= overflow.innerWidth + 1, `dashboard ${JSON.stringify(overflow)}`);
  await shot(page, 'dashboard-mobile.png');
  await page.locator('[data-testid="project-open"]').first().click();
  await page.waitForSelector('[data-testid="latex-editor-input"]');
  await page.waitForFunction(() => (document.querySelector('[data-testid="latex-editor-input"]')?.value || '').length > 200);
  // Sidebar and AI panel start closed on phones; every essential topbar control is visible.
  assert.equal(await page.locator('[data-testid="sidebar"]').count(), 0);
  assert.equal(await page.locator('[data-testid="ai-panel"]').count(), 0);
  for (const id of ['toggle-sidebar', 'open-history', 'open-share', 'open-settings', 'toggle-ai', 'compile-button']) {
    const box = await page.locator(`[data-testid="${id}"]`).boundingBox();
    assert.ok(box && box.width > 0 && box.x >= 0 && box.x + box.width <= 391, `${id} box ${JSON.stringify(box)}`);
  }
  overflow = await noOverflow(page);
  assert.ok(overflow.scrollWidth <= overflow.innerWidth + 1, `editor ${JSON.stringify(overflow)}`);
  // AI overlay works: open, run a local proofread, see proposals, close.
  await page.locator('[data-testid="toggle-ai"]').click();
  await page.waitForSelector('[data-testid="ai-panel"]');
  const panelBox = await page.locator('[data-testid="ai-panel"]').boundingBox();
  assert.ok(panelBox.x >= 0 && panelBox.x + panelBox.width <= 391);
  await page.locator('[data-testid="ai-suggestion-0"]').click();
  await page.waitForSelector('[data-testid="proposal-card"]');
  await shot(page, 'editor-mobile-ai.png');
  await page.locator('[data-testid="ai-close"]').click();
  // Sidebar overlay works: open, switch to notes, close.
  await page.locator('[data-testid="toggle-sidebar"]').click();
  await page.waitForSelector('[data-testid="sidebar"]');
  await page.locator('[data-testid="sidebar-tab-comments"]').click();
  assert.equal(await page.locator('[data-testid="new-comment-button"]').isVisible(), true);
  await page.waitForTimeout(400);
  await shot(page, 'editor-mobile.png');
  await page.locator('[data-testid="collapse-sidebar"]').click();
  assert.equal(await page.locator('[data-testid="sidebar"]').count(), 0);
  // Share and history dialogs fit the phone viewport.
  await page.locator('[data-testid="open-share"]').click();
  await page.waitForSelector('[data-testid="share-modal"]');
  const shareBox = await page.locator('[data-testid="share-modal"]').boundingBox();
  assert.ok(shareBox.x >= 0 && shareBox.x + shareBox.width <= 391);
  await page.locator('[data-testid="share-modal"] .modal-head .icon-btn').click();
  await page.locator('[data-testid="open-history"]').click();
  await page.waitForSelector('[data-testid="history-modal"]');
  await page.locator('[data-testid="history-modal"] .modal-head .icon-btn').click();
  await context.close();
});

test('Accessibility and visual tour: names, labels, dialogs, duplicate ids, screenshots', async () => {
  const { page, context } = await newPage();
  const audit = async (label, { dialogOpen = false } = {}) => {
    const result = await page.evaluate(() => {
      const violations = [];
      const visible = (el) => {
        const rect = el.getBoundingClientRect();
        const style = getComputedStyle(el);
        return rect.width > 0 && rect.height > 0 && style.visibility !== 'hidden' && style.display !== 'none';
      };
      for (const el of document.querySelectorAll('button')) {
        if (!visible(el)) continue;
        const name = (el.getAttribute('aria-label') || el.innerText || el.getAttribute('title') || '').trim();
        if (!name) violations.push(`button without name: ${el.outerHTML.slice(0, 140)}`);
      }
      for (const el of document.querySelectorAll('input, textarea, select')) {
        if (!visible(el)) continue;
        if (el.type === 'hidden') continue;
        const hasLabel = el.getAttribute('aria-label') || el.closest('label') || (el.id && document.querySelector(`label[for="${el.id}"]`));
        if (!hasLabel) violations.push(`form control without label: ${el.outerHTML.slice(0, 140)}`);
      }
      for (const el of document.querySelectorAll('img')) {
        if (!el.hasAttribute('alt')) violations.push(`img without alt: ${el.outerHTML.slice(0, 100)}`);
      }
      const ids = [...document.querySelectorAll('[id]')].map((el) => el.id);
      const duplicates = [...new Set(ids.filter((id, index) => ids.indexOf(id) !== index))];
      if (duplicates.length) violations.push(`duplicate ids: ${duplicates.join(', ')}`);
      if (dialogOpen) {
        const dialogs = [...document.querySelectorAll('[role="dialog"]')];
        if (!dialogs.length) violations.push('expected an open dialog with role="dialog"');
        for (const dialog of dialogs) if (dialog.getAttribute('aria-modal') !== 'true') violations.push('dialog missing aria-modal="true"');
      }
      return { violations, headings: [...document.querySelectorAll('h1')].length };
    });
    assert.deepEqual(result.violations, [], `${label} accessibility violations`);
  };

  await page.goto(BASE, { waitUntil: 'networkidle' });
  await audit('landing');
  await shot(page, 'landing-full.png', { fullPage: true });
  await page.locator('[data-testid="landing-cta-primary"]').click();
  await page.waitForSelector('[data-testid="project-card"]');
  await audit('dashboard');
  await shot(page, 'dashboard-light.png');
  await page.locator('[data-testid="theme-toggle"]').click();
  await page.waitForFunction(() => document.documentElement.getAttribute('data-theme') === 'dark');
  await shot(page, 'dashboard-dark.png');
  await page.locator('[data-testid="theme-toggle"]').click();
  await page.locator('[data-testid="open-settings"]').click();
  await page.waitForSelector('[data-testid="settings-modal"]');
  await audit('settings dialog', { dialogOpen: true });
  await page.locator('[data-testid="settings-cancel"]').click();
  await page.locator('[data-testid="project-open"]').first().click();
  await page.waitForSelector('[data-testid="latex-editor-input"]');
  await page.waitForFunction(() => (document.querySelector('[data-testid="latex-editor-input"]')?.value || '').length > 200);
  await audit('editor');
  await page.locator('[data-testid="open-history"]').click();
  await page.waitForSelector('[data-testid="history-modal"]');
  await audit('history dialog', { dialogOpen: true });
  await page.locator('[data-testid="history-modal"] .modal-head .icon-btn').click();
  await page.locator('[data-testid="open-share"]').click();
  await page.waitForSelector('[data-testid="share-modal"]');
  await audit('share dialog', { dialogOpen: true });
  await page.locator('[data-testid="share-modal"] .modal-head .icon-btn').click();
  await context.close();
});

test('Model listing: fetch live catalogs for ChatGPT, Claude and OpenCode Go in Settings', async () => {
  const { page, context } = await newPage();
  await gotoProjects(page);
  await openSettings(page);

  // No key yet: fetch for ChatGPT asks for a key.
  await page.locator('[data-testid="settings-fetch-models"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="settings-models-status"]')?.textContent?.includes('Enter an API key first'));
  assert.match(await page.locator('[data-testid="settings-models-status"]').innerText(), /API key first/);

  // ChatGPT: mock same-origin /models, non-chat families filtered out, dropdown applies choice.
  await page.locator('#settings-ai-url').fill(`${BASE}/mock/openai/v1`);
  await page.locator('#settings-ai-key').fill('sk-live-models');
  await page.route('**/mock/openai/v1/models', async (route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({ object: 'list', data: [{ id: 'gpt-6.3-astra' }, { id: 'gpt-6.2-sol' }, { id: 'text-embedding-3-large' }, { id: 'whisper-1' }, { id: 'dall-e-3' }] }),
    });
  });
  await page.locator('[data-testid="settings-fetch-models"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="settings-models-status"]')?.textContent?.includes('2 models available from ChatGPT'));
  assert.equal(await page.locator('#settings-model-select').isVisible(), true);
  assert.deepEqual(await page.locator('#settings-model-select option').evaluateAll((els) => els.map((e) => e.value)), ['gpt-6.3-astra', 'gpt-6.2-sol']);
  assert.deepEqual(await page.locator('#ai-model-options option').evaluateAll((els) => els.map((e) => e.value)), ['gpt-6.3-astra', 'gpt-6.2-sol']);
  await page.locator('#settings-model-select').selectOption('gpt-6.2-sol');
  assert.equal(await page.locator('#settings-ai-model').inputValue(), 'gpt-6.2-sol');
  await saveSettings(page);
  assert.equal(await page.locator('[data-testid="ai-mode"]').innerText(), 'gpt-6.2-sol');

  // Reopening with a saved key auto-fetches the catalog.
  await openSettings(page);
  await page.waitForFunction(() => document.querySelector('[data-testid="settings-models-status"]')?.textContent?.includes('2 models available from ChatGPT'));
  assert.equal(await page.locator('#settings-model-select').inputValue(), 'gpt-6.2-sol');

  // Claude: switch provider, mock Anthropic /models with the browser header.
  await page.locator('[data-testid="settings-provider-claude"]').click();
  await page.waitForFunction(() => document.querySelector('#settings-ai-url')?.value === 'https://api.anthropic.com/v1');
  assert.equal(await page.locator('#settings-models-status').count(), 0);
  await page.locator('#settings-ai-url').fill(`${BASE}/mock/anthropic/v1`);
  await page.locator('#settings-ai-key').fill('sk-ant-models');
  let claudeListRequest = null;
  await page.route('**/mock/anthropic/v1/models**', async (route) => {
    claudeListRequest = { url: route.request().url(), headers: route.request().headers() };
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({ data: [{ id: 'claude-sonnet-5-6', display_name: 'Claude Sonnet 5.6' }, { id: 'claude-opus-5-6', display_name: 'Claude Opus 5.6' }, { id: 'claude-haiku-5-5' }], has_more: false }),
    });
  });
  await page.locator('[data-testid="settings-fetch-models"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="settings-models-status"]')?.textContent?.includes('3 models available from Claude'));
  assert.match(claudeListRequest.url, /\/mock\/anthropic\/v1\/models\?limit=100$/);
  assert.equal(claudeListRequest.headers['x-api-key'], 'sk-ant-models');
  assert.equal(claudeListRequest.headers['anthropic-version'], '2026-10-21');
  assert.equal(claudeListRequest.headers['anthropic-dangerous-direct-browser-access'], 'true');
  assert.deepEqual(await page.locator('#settings-model-select option').evaluateAll((els) => els.map((e) => e.value)), ['claude-sonnet-5-6', 'claude-opus-5-6', 'claude-haiku-5-5']);
  await page.locator('#settings-model-select').selectOption('claude-opus-5-6');
  assert.equal(await page.locator('#settings-ai-model').inputValue(), 'claude-opus-5-6');

  // Claude error state: 401 becomes a readable status.
  page.allowConsole(/status of 401/);
  await page.unroute('**/mock/anthropic/v1/models**');
  await page.route('**/mock/anthropic/v1/models**', (route) => route.fulfill({ status: 401, contentType: 'application/json', body: JSON.stringify({ error: { message: 'invalid x-api-key' } }) }));
  await page.locator('[data-testid="settings-fetch-models"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="settings-models-status"]')?.textContent?.includes('Claude rejected the API key (401)'));
  assert.match(await page.locator('[data-testid="settings-models-status"]').getAttribute('class'), /field-hint-warn/);
  await page.unroute('**/mock/anthropic/v1/models**');

  // OpenCode Go: public catalog endpoint, only chat models kept, CORS preflight handled by the mock.
  await page.locator('[data-testid="settings-provider-opencode-go"]').click();
  await page.waitForFunction(() => document.querySelector('#settings-ai-url')?.value === 'https://opencode.ai/inference/go/openai/v1');
  await page.locator('#settings-ai-key').fill('oc_models_key_123');
  let goListHeaders = null;
  await page.route('https://opencode.ai/inference/go/v1/models', async (route) => {
    const request = route.request();
    const cors = {
      'access-control-allow-origin': '*',
      'access-control-allow-headers': 'authorization, content-type',
      'access-control-allow-methods': 'GET, OPTIONS',
    };
    if (request.method() === 'OPTIONS') {
      await route.fulfill({ status: 204, headers: cors, body: '' });
      return;
    }
    goListHeaders = request.headers();
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      headers: cors,
      body: JSON.stringify({
        object: 'list',
        data: [
          { id: 'deepseek-v4.1-flash', type: 'chat' },
          { id: 'glm-5.3', type: 'chat' },
          { id: 'kimi-k3.1-pro', type: 'chat' },
          { id: 'text-embedding-3-small', type: 'embedding' },
          { id: 'gemini-decision-1', type: 'decision' },
        ],
      }),
    });
  });
  await page.locator('[data-testid="settings-fetch-models"]').click();
  await page.waitForFunction(() => document.querySelector('[data-testid="settings-models-status"]')?.textContent?.includes('3 models available from OpenCode Go'));
  assert.equal(goListHeaders.authorization, 'Bearer oc_models_key_123');
  assert.deepEqual(await page.locator('#settings-model-select option').evaluateAll((els) => els.map((e) => e.value)), ['deepseek-v4.1-flash', 'glm-5.3', 'kimi-k3.1-pro']);
  await page.locator('#settings-model-select').selectOption('kimi-k3.1-pro');
  assert.equal(await page.locator('#settings-ai-model').inputValue(), 'kimi-k3.1-pro');
  await shot(page, 'settings-models-fetched.png');
  await saveSettings(page);
  assert.equal(await page.locator('[data-testid="ai-mode"]').innerText(), 'kimi-k3.1-pro');
  const stored = await page.evaluate(() => JSON.parse(localStorage.getItem('refract.workspace.v1')).settings);
  assert.equal(stored.aiProvider, 'opencode-go');
  assert.equal(stored.aiModel, 'kimi-k3.1-pro');
  await context.close();
});

// ---------------------------------------------------------------------------
// Run
// ---------------------------------------------------------------------------

const results = [];
let failed = 0;
console.log(`Refract E2E — ${tests.length} tests against ${BASE} (build: ${buildRoot})`);
for (const item of tests) {
  activeContexts = [];
  activePages = [];
  const started = Date.now();
  let error = null;
  let timer;
  try {
    await Promise.race([
      item.fn(),
      new Promise((_, reject) => {
        timer = setTimeout(() => reject(new Error(`test timed out after ${item.timeout} ms`)), item.timeout);
      }),
    ]);
    for (const page of activePages) {
      if (page._errors.length) throw new Error(`Console/page errors:\n${page._errors.join('\n')}`);
    }
  } catch (caught) {
    error = caught;
    failed += 1;
    console.error(`✗ ${item.name} (${((Date.now() - started) / 1000).toFixed(1)}s)\n  ${String(caught.stack || caught).split('\n').slice(0, 7).join('\n  ')}`);
    for (const page of activePages) {
      try {
        await page.screenshot({ path: resolve(qaDir, `failure-${results.length + 1}.png`) });
        const pageErrors = page._errors || [];
        if (pageErrors.length) console.error(`  page errors: ${pageErrors.join(' | ')}`);
      } catch {}
    }
  } finally {
    clearTimeout(timer);
    for (const context of activeContexts) {
      try {
        await context.close();
      } catch {}
    }
  }
  const durationMs = Date.now() - started;
  if (!error) console.log(`✓ ${item.name} (${(durationMs / 1000).toFixed(1)}s)`);
  results.push({ name: item.name, ok: !error, durationMs, error: error ? String(error.message || error).slice(0, 1200) : null });
}

await browser.close();
await new Promise((resolveClose) => server.close(resolveClose));
const summary = {
  date: new Date().toISOString(),
  node: process.version,
  baseUrl: BASE,
  buildDir: buildRoot,
  total: tests.length,
  passed: tests.length - failed,
  failed,
  durationMs: results.reduce((sum, r) => sum + r.durationMs, 0),
  tests: results,
};
await writeFile(resolve(qaDir, 'results.json'), JSON.stringify(summary, null, 2));
console.log(`\n${summary.passed}/${summary.total} passed in ${(summary.durationMs / 1000).toFixed(1)}s — results: docs/qa/results.json`);
process.exit(failed ? 1 : 0);
