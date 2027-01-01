![Refract — Science writing, refracted through AI](docs/screenshots/banner.jpg)

# Refract

**Science writing, refracted through AI.** An open-source, AI-native LaTeX workspace built with [Jaspr](https://jaspr.site) (Dart), positioned as a self-hostable successor to OpenAI's Prism. Prism went offline on January 1, 2027; Refract keeps the core workflow — LaTeX-native editing, in-context assistance, human-approved changes — in a workspace you own.

**Live:** <https://refract.shreeman.dev>

[![CI](https://github.com/Shreemanarjun/refract/actions/workflows/ci.yml/badge.svg)](https://github.com/Shreemanarjun/refract/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-5b4bf5.svg)](LICENSE)

## Screenshots

| Landing page | In-browser LaTeX + live PDF preview |
| --- | --- |
| ![Refract landing page](docs/screenshots/landing.png) | ![Refract editor with compiled PDF preview](docs/screenshots/editor-compiled.png) |

| Dark mode | AI edit proposals with diff review |
| --- | --- |
| ![Refract editor in dark mode](docs/screenshots/editor-dark.png) | ![Refract AI assistant showing a proposed diff alongside the compiled PDF](docs/screenshots/editor-ai-proposal.png) |

| Literature search → BibTeX (OpenAlex) | ATS resume template & live score check |
| --- | --- |
| ![Refract Sources tab searching OpenAlex alongside the editor and PDF](docs/screenshots/sources.png) | ![Refract ATS resume template with live 100/100 score panel](docs/screenshots/ats-resume.png) |

| Workspace dashboard & templates | AI provider & engine settings |
| --- | --- |
| ![Refract projects dashboard and templates](docs/screenshots/projects.png) | ![Refract settings modal with OpenCode Go, ChatGPT, and Claude](docs/screenshots/settings.png) |

## What it does

- **Real LaTeX, compiled in your browser.** TeX Live 2026 runs in a Web Worker through [Siglum](https://siglum.org) (MIT). `pdfLaTeX`, `XeLaTeX`, BibTeX, uploaded figures, and an on-demand package fallback all happen locally — no build queue, no manuscript upload. Auto compatibility adapts XeLaTeX-only font/babel setup, injects Latin Modern for T1/textcomp/elsarticle documents, substitutes Latin Modern for font packages missing from the browser bundle (mathptmx, newtx, helvet, mathpazo, …), and maps default itemize bullets. When a document still cannot compile, the error card shows a **How to fix it** diagnosis with concrete steps (for example minted → listings, biblatex → BibTeX, Beamer → article).
- **Multi-file projects.** A file tree with folders, a main-file picker, rename/delete, binary uploads, syntax highlighting, line numbers, autocomplete for commands/citations/labels, a snippet palette, and LaTeX-aware word counts. Every edit autosaves continuously, with multilevel **Undo/Redo** (`Ctrl/⌘+Z`, `Ctrl/Shift/⌘+Z`, toolbar buttons) covering typing, file operations, AI edits, and restores. Projects export/import as `.zip`.
- **Six start-ready templates.** Blank article, full research paper (figure, table, math, BibTeX), two-column paper, cover letter, problem set, and an ATS-optimized resume (100/100 score) — plus a multi-file demo paper. Every template compiles.
- **Built-in ATS score check.** The sidebar **ATS** tab checks LaTeX resumes live for Unicode glyph mapping, icon-font glyphs, single-column reading order, tables/images, hyphenation, contact details, standard headings, consistent dates, action verbs, and quantified impact.
- **AI with approval or auto-apply.** The transcript scrolls straight to the newest message after a refresh or thread switch, the system prompt enforces strict JSON, uses the live workspace files as the source of truth (never stale pasted text), and supports coordinated multi-file edits with compile-aware fixes. Proofread, fix compile errors, outline, draft, and refactor with full project context. Three provider integrations ship in Settings:
  - **OpenCode Go** — `gpt-6-luna`, `gpt-5.6-luna`, `gemini-4-argon`, `qwen3.8-max`, and other models from a Go subscription, relayed by the Dart server proxy so the required `x-opencode-session` header and CORS work. If a selected model returns a transient upstream 5xx (OpenCode Go's `server_error`), the proxy automatically retries with a healthy fallback model and the chat labels the fallback.
  - **ChatGPT** — OpenAI API models (`gpt-6.3-astra`, `gpt-6.2-sol`, …) via Chat Completions.
  - **Claude** — Anthropic Messages API models (`claude-sonnet-5-6`, `claude-opus-5-6`, …) with the direct-browser header.
  - **Live model lists** — each provider has a **Fetch models** button that calls its models endpoint and fills a live dropdown (manual model IDs still accepted).
  - **Streaming replies** — OpenAI/OpenCode Go and Claude responses stream token-by-token; the reply prose appears progressively in the chat bubble while edits are parsed when the response completes. Non-streaming JSON responses still work as a fallback.
  - No key? A deterministic **offline assistant** still proofreads, fixes common compile errors (missing packages, missing `\end{document}`, asset hints), outlines, and reports stats.
  - Every edit is a structured proposal with a diff, **Apply / Dismiss**, and **Undo** that refuses to overwrite later edits. Toggle **Auto-apply** in the AI panel to write accepted AI edits straight into live files (recorded in Undo history). Auto-apply only edits the active file or files the prompt names explicitly — cross-file proposals are held for manual review so the wrong file is never changed silently. Every proposed edit is validated against the current workspace files before display: exact unique `search` text, valid paths, file limits. Invalid edits trigger one automatic repair turn with the validation errors; anything still invalid is skipped with a clear note. Replies have **Copy** and **Regenerate** actions, failed requests show **Retry** and **Settings** buttons, and OpenCode Go model outages fall back automatically and switch to the working model. Applying AI edits (manual or auto) saves a pre-edit History snapshot automatically and re-runs the last compile when the project has been compiled, so compile fixes verify themselves in the PDF preview. The AI can update several files in one response (for example a section file, `main.tex`, and `references.bib` together) and is instructed to keep cross-file labels, citations, and inputs consistent.
- **Encrypted chat history.** AI conversations persist across reloads and sessions, encrypted in the browser with **AES-256-GCM**. A random device key lives in IndexedDB (`refract-vault`), separate from workspace data in `localStorage`; plaintext chat titles and messages are never written to storage. Legacy plaintext chats migrate on first save.
- **Literature → BibTeX.** Search OpenAlex (Crossref fallback), inspect authors/year/venue/citations, add entries to `references.bib`, and insert `\cite{…}` at the cursor. A bibliography panel and citation picker read your `.bib` files.
  - **Version history.** Manual or `Ctrl/⌘+S` snapshots, plus automatic pre-edit snapshots (`Before AI edit · <path>`) whenever an AI suggestion is applied, so History → Restore reverts the change (manual Apply or Auto-apply); restoring keeps a safety snapshot of current files first.
- **Sharing and local live co-editing.** Snapshot links carry a compressed read-only copy of the project that imports as an editable project; malformed links fail politely. Open tabs in the same browser sync edits, comments, and presence over `BroadcastChannel`.
- **Review notes.** Comment on a selection or line, jump back to it, resolve/reopen, delete — synced with live tabs.
- **Editor quality of life.** Light/dark themes, split/editor/PDF layouts, compile log viewer, “Fix with AI” from a failed build, PDF download, keyboard shortcuts (`Ctrl/⌘+S`, `Ctrl/⌘+Enter`), responsive layouts down to phones.

## Stack

| Layer | Choice |
| --- | --- |
| UI | [Jaspr 0.23](https://jaspr.site) client mode, hand-written CSS design system (no Tailwind) |
| State | **Signals** — [`signals_core`](https://pub.dev/packages/signals_core) signals, computed values, and effects via `SignalState`; no `setState` in app code |
| LaTeX | [`@siglum/engine`](https://www.npmjs.com/package/@siglum/engine) 0.2.2 (TeX Live 2026 WASM) wrapped by `web/compiler/bridge.js` |
| Sharing/zip | `archive` (gzip + zip), URL-safe base64 |
| AI | `http` against OpenCode Go proxy, OpenAI Chat Completions, Anthropic Messages |
| Server | Dart [`dox_core`](https://pub.dev/packages/dox_core) 3.3.3 — `bin/server.dart` serves the client, `/healthz`, and the `/api/ai/opencode-go` relay; compiled with `dox build` into a native bundle for Docker |
| Hosting | Dokploy at <https://dokploy.shreeman.dev>, auto-deploy on `v*` tags → <https://refract.shreeman.dev> |
| Version | Current release shown as a clickable badge (`v0.1.7`) on landing, workspace, editor, share and settings; `/healthz` returns `{"ok":true,"service":"refract","version":"0.1.7"}` |

## Repository layout

```text
lib/
  app.dart                     root SignalState, routing, toasts, settings modal
  main.client.dart             client entrypoint
  components/                  brand, icons, modal shell, settings modal, helpers
  domain/                      pure Dart: models, edit_history, latex_compat,
                               templates, BibTeX, highlighting, snippets,
                               share code, zip, AI prompts/parsers, local
                               assistant, literature, AI provider presets, codec
  pages/                       landing, projects dashboard, editor, share view
  services/                    compiler bridge, AI HTTP, chat_crypto (AES-256-GCM),
                               literature, browser/store helpers
  server/opencode_proxy.dart   pure-Dart OpenCode Go relay (validated, testable)
  state/                       AppController (signals, encrypted async persistence)
bin/server.dart                Dox server: static client, /healthz, AI relay
tool/compiler/                 reproducible build of web/compiler bridge + worker
web/                           index.html, app.css, landing.css, compiler assets
test/                          199 Dart VM tests (domain, AI validation/streaming, crypto codec, proxy, history, diagnostics)
tool/e2e/                      Playwright end-to-end suite + QA artifacts
docs/                          architecture, deployment, QA report
.opencode/agents/              refract-implementer.md and refract-qa.md
Dockerfile                     Dart build (Jaspr + dox build) → Debian slim runtime
```

## Run locally

Requires Dart 3.13.x (pinned: the Jaspr builder stack currently tops out at 3.13). No Node runtime is needed for the app or server.

```sh
dart pub get
jaspr serve                  # http://localhost:8080 (hot reload)
# or production build:
jaspr build                  # output: build/jaspr
python3 -m http.server 8787 --directory build/jaspr
```

The static server alone serves the app; AI calls to ChatGPT/Claude go directly from the browser, while OpenCode Go needs the same-origin proxy. To run the full Dart server locally:

```sh
jaspr build
PORT=3000 dart run bin/server.dart   # serves build/jaspr + /healthz + /api/ai/opencode-go
```

For a production-style native bundle (`dox build` replaces `build/`):

```sh
jaspr build && cp -r build/jaspr public
dart pub global activate dox 3.3.0
dox build
cp -r public build/bundle/public
cd build/bundle && PORT=3000 ./bin/server
```

Or use Docker:

```sh
docker build -t refract .
docker run --rm -p 3000:3000 refract
```

### Rebuilding the LaTeX compiler bridge

`web/compiler/bridge.js` and `web/compiler/worker.js` are committed so neither Docker nor CI needs npm. To rebuild after upgrading `@siglum/engine`:

```sh
cd tool/compiler
npm install
npm run build                # writes web/compiler/bridge.js + worker.js
```

## AI provider setup

Open **Settings** (gear icon) in the workspace and pick a provider card:

| Provider | Endpoint | Auth | Notes |
| --- | --- | --- | --- |
| **OpenCode Go** | `https://opencode.ai/inference/go/openai/v1/chat/completions` via `/api/ai/opencode-go` | `Authorization: Bearer oc_…` | Served by the Dart Dox server; request carries a stable `x-opencode-session: ses_<threadId>`. Model list is fetched directly from `https://opencode.ai/inference/go/v1/models` (chat models only). Transient 5xx responses fall back automatically to a working model. |
| **ChatGPT** | `https://api.openai.com/v1/chat/completions` (editable) | `Authorization: Bearer sk-…` | ChatGPT subscriptions are not API keys; create an OpenAI platform key. |
| **Claude** | `https://api.anthropic.com/v1/messages` (editable) | `x-api-key` | Sends `anthropic-version: 2026-10-21` and `anthropic-dangerous-direct-browser-access: true`. |

- Keys live only in this browser's `localStorage` under `refract.workspace.v1`; they are never written to a server, included in `.zip` exports, or encoded into share links.
- **Fetch models** calls the live models endpoint for the selected provider (`GET /models` with the same key) and fills a dropdown; model IDs remain editable. Base URLs are editable for ChatGPT and Claude so a gateway/CORS proxy can be used; OpenCode Go is fixed to the bundled proxy.
- Requests stream server-sent events (SSE) when the provider supports it (OpenAI/OpenCode Go and Claude), with JSON responses handled as a fallback. The model is asked for a strict `{reply, edits[]}` object; the chat bubble shows the `reply` prose progressively while streaming, then edits are validated against the project (unique search match, no path traversal, file limits) before they become proposals. **Auto-apply** writes proposals to live files only when they target the active file or a file named in the prompt; other-file proposals are held for review.
- Chat threads are encrypted at rest with AES-256-GCM using a per-browser device key; they survive reloads and continue where you left off.

## Testing

```sh
dart analyze                               # analyzer + Jaspr lints
dart test                                  # 199 unit tests (domain, AI validation/streaming, codec, crypto, proxy, history)
node tool/e2e/run.mjs                      # Playwright E2E against build/jaspr
```

The E2E suite covers landing, dashboard, templates + real compiles, editor operations, local + mocked remote AI (all three providers), literature search, comments, history, share links, live sync, import/export and settings. See [docs/QA-REPORT.md](docs/QA-REPORT.md) for the latest matrix, evidence, and residual risks. Screenshots are written to `docs/qa/`.

## Deployment

Production runs on Dokploy at <https://dokploy.shreeman.dev> as the **Refract** application in project *Shreeman* / environment *production*:

- **Source:** GitHub `Shreemanarjun/refract`, branch `main`.
- **Build:** Dockerfile (`dart:3.13.7` builds the Jaspr client and runs `dox build` for the native Dart server → `debian:bookworm-slim` serves it on port 3000 with CA certs, non-root user, and a `/healthz` healthcheck).
- **Domain:** `refract.shreeman.dev` (Traefik + Let's Encrypt, container port 3000).
- **Automatic deploy:** trigger type **Tag** with pattern `v*` and Auto Deploy on. Pushing a release tag rebuilds and redeploys the app. `.github/workflows/ci.yml` runs analysis/tests/build for pull requests and `main`, and creates a GitHub Release for `v*` tags.

```sh
# Bump lib/domain/version.dart and pubspec.yaml together first (checked by test/version_test.dart)
git tag v0.1.7 && git push origin v0.1.6
```

Full runbook, manual redeploy steps, and troubleshooting: [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md).

## Agents

Two project-scoped OpenCode agents live in [`.opencode/agents/`](.opencode/agents):

- **[refract-implementer](.opencode/agents/refract-implementer.md)** — feature slices in Jaspr/Dart, domain logic, and UI with verification.
- **[refract-qa](.opencode/agents/refract-qa.md)** — independent QA: analyzer, unit tests, Playwright E2E, mocked provider matrices, visual review, and severity-ranked findings. QA never edits production code.

See [docs/AGENTS.md](docs/AGENTS.md) for the workflow and hand-off contract.

## Honest limits

- **Collaboration is local-browser.** Live sync uses `BroadcastChannel` across tabs in the same browser profile; share links send a static compressed snapshot, not real-time cross-device sync.
- **Storage is bounded by the browser.** Projects, binary assets, chats, snapshots, and keys live in `localStorage` (about 4 MB of project content is enforced in-app). Export `.zip` for backups.
- **Share links carry the project.** Text compresses well; image-heavy projects exceed 20,000 characters and the UI warns that chat apps may truncate the link. Prefer `.zip` for large papers.
- **AI output is a proposal, not truth.** Local rules are intentionally mechanical; hosted models can be wrong, so edits are validated against the live project files, repaired once when possible, and proposed rather than silently trusted. By default every edit requires approval (Auto-apply can be enabled per browser), cross-file auto-applies are held for review, failed requests offer Retry/Settings, and citation claims should be verified by the author.
- **No Prism import.** Refract can import an exported LaTeX project as `.zip`, but it cannot read Prism's proprietary export automatically.
- **TeX features.** On-demand package fetching and BibTeX work through Siglum; features needing external tools (shell-escape, Biber, SVG/EPS inclusion) are outside the WASM engine's scope. The browser XeLaTeX build currently cannot start (its font database fails); Auto uses pdfLaTeX and adapts XeLaTeX-only font setup, while an explicit XeLaTeX run automatically falls back to pdfLaTeX with a visible notice. Some font families and classes (for example Beamer, acmart, minted, biblatex/Biber) are incomplete in the hosted TeX Live bundle; Refract substitutes Latin Modern where possible and explains remaining failures with actionable steps.

## Credits & license

Refract is MIT licensed (see [LICENSE](LICENSE)). TeX Live in the browser is provided by [Siglum](https://github.com/SiglumProject/siglum) (MIT) and its BusyTeX fork. Literature metadata comes from [OpenAlex](https://openalex.org) and [Crossref](https://crossref.org). Fonts (Instrument Serif, Inter, JetBrains Mono) load from Google Fonts under the SIL Open Font License. Refract is independent and not affiliated with OpenAI or Anthropic.
