# Refract

**Science writing, refracted through AI.** An open-source, AI-native LaTeX workspace built with [Jaspr](https://jaspr.site) (Dart), positioned as a self-hostable successor to OpenAI's Prism. Prism went offline on January 1, 2027; Refract keeps the core workflow — LaTeX-native editing, in-context assistance, human-approved changes — in a workspace you own.

**Live:** <https://refract.shreeman.dev>

[![CI](https://github.com/Shreemanarjun/refract/actions/workflows/ci.yml/badge.svg)](https://github.com/Shreemanarjun/refract/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-5b4bf5.svg)](LICENSE)

## What it does

- **Real LaTeX, compiled in your browser.** TeX Live 2026 runs in a Web Worker through [Siglum](https://siglum.org) (MIT). `pdfLaTeX`, `XeLaTeX`, BibTeX, uploaded figures, and an on-demand package fallback all happen locally — no build queue, no manuscript upload.
- **Multi-file projects.** A file tree with folders, a main-file picker, rename/delete, binary uploads, syntax highlighting, line numbers, autocomplete for commands/citations/labels, a snippet palette, and LaTeX-aware word counts. Projects persist in `localStorage` and export/import as `.zip`.
- **Five start-ready templates.** Blank article, full research paper (figure, table, math, BibTeX), two-column paper, cover letter, and problem set — plus a multi-file demo paper. Every template compiles.
- **AI with approval.** Proofread, fix compile errors, outline, draft, and refactor with full project context. Three provider integrations ship in Settings:
  - **OpenCode Go** — `glm-5.3`, `kimi-k3.1-pro`, `deepseek-v4-pro`, and other models from a Go subscription, relayed by the bundled serverless proxy so the required `x-opencode-session` header and CORS work.
  - **ChatGPT** — OpenAI API models (`gpt-6.3-astra`, `gpt-6.2-sol`, …) via Chat Completions.
  - **Claude** — Anthropic Messages API models (`claude-sonnet-5-6`, `claude-opus-5-6`, …) with the direct-browser header.
  - No key? A deterministic **offline assistant** still proofreads, fixes common compile errors (missing packages, missing `\end{document}`, asset hints), outlines, and reports stats.
  - Every edit is a structured proposal with a diff, **Apply / Dismiss**, and **Undo** that refuses to overwrite later edits.
- **Literature → BibTeX.** Search OpenAlex (Crossref fallback), inspect authors/year/venue/citations, add entries to `references.bib`, and insert `\cite{…}` at the cursor. A bibliography panel and citation picker read your `.bib` files.
- **Version history.** Manual or `Ctrl/⌘+S` snapshots; restoring keeps a safety snapshot of current files first.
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
| Runtime | Node 22 static server + `/api/ai/opencode-go` proxy (`server.mjs`) in Docker |
| Hosting | Dokploy at <https://dokploy.shreeman.dev>, auto-deploy on `v*` tags → <https://refract.shreeman.dev> |

## Repository layout

```text
lib/
  app.dart                     root SignalState, routing, toasts, settings modal
  main.client.dart             client entrypoint
  components/                  brand, icons, modal shell, settings modal, helpers
  domain/                      pure Dart: models, templates, BibTeX, highlighting,
                               snippets, share code, zip, AI prompts/parsers,
                               local assistant, literature, AI provider presets
  pages/                       landing, projects dashboard, editor, share view
  services/                    compiler bridge, AI HTTP, literature, browser/store helpers
  state/                       AppController (signals) + SignalState base
netlify/functions/             OpenCode Go proxy handler (Web standard Request → Response)
  opencode-go-ai.mjs           shared by Netlify Functions and server.mjs
  opencode-go-ai.test.mjs      node:test unit tests for the proxy
server.mjs                     production static server + same-origin proxy
tool/compiler/                 reproducible build of web/compiler bridge + worker
web/                           index.html, app.css, landing.css, compiler assets
test/                          98 Dart VM unit tests (domain + services)
tool/e2e/                      Playwright end-to-end suite + QA report artifacts
docs/                          architecture, deployment, QA report
.opencode/agents/              refract-implementer.md and refract-qa.md
Dockerfile                     multi-stage Dart build → Node 22 runtime
```

## Run locally

Requires Dart 3.13.x (the pinned AOT builder stack currently tops out at 3.13) and Node 22+.

```sh
dart pub get
jaspr serve                  # http://localhost:8080 (hot reload)
# or production build:
jaspr build                  # output: build/jaspr
python3 -m http.server 8787 --directory build/jaspr
```

The static server alone serves the app; AI calls to ChatGPT/Claude go directly from the browser, while OpenCode Go needs the same-origin proxy. To run the full production server locally:

```sh
ln -sfn build/jaspr public
PORT=3000 node server.mjs     # serves build/jaspr + /api/ai/opencode-go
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
| **OpenCode Go** | `https://opencode.ai/inference/go/openai/v1/chat/completions` via `/api/ai/opencode-go` | `Authorization: Bearer oc_…` | Needs the Node server / Netlify function; request carries a stable `x-opencode-session: ses_<chatId>` per chat thread. |
| **ChatGPT** | `https://api.openai.com/v1/chat/completions` (editable) | `Authorization: Bearer sk-…` | ChatGPT subscriptions are not API keys; create an OpenAI platform key. |
| **Claude** | `https://api.anthropic.com/v1/messages` (editable) | `x-api-key` | Sends `anthropic-version: 2026-10-21` and `anthropic-dangerous-direct-browser-access: true`. |

- Keys live only in this browser's `localStorage` under `refract.workspace.v1`; they are never written to a server, included in `.zip` exports, or encoded into share links.
- Model IDs are editable and come with suggestions (`datalist`). Base URLs are editable for ChatGPT and Claude so a gateway/CORS proxy can be used; OpenCode Go is fixed to the bundled proxy.
- Requests are non-streaming JSON chat completions. The model is asked for a strict `{reply, edits[]}` object; edits are validated against the project (unique search match, no path traversal, file limits) before they become proposals.

## Testing

```sh
dart analyze                               # analyzer + Jaspr lints
dart test                                  # 98 domain/service tests
node --test netlify/functions/*.test.mjs   # 6 OpenCode Go proxy tests
node tool/e2e/run.mjs                      # Playwright E2E against build/jaspr
```

The E2E suite covers landing, dashboard, templates + real compiles, editor operations, local + mocked remote AI (all three providers), literature search, comments, history, share links, live sync, import/export and settings. See [docs/QA-REPORT.md](docs/QA-REPORT.md) for the latest matrix, evidence, and residual risks. Screenshots are written to `docs/qa/`.

## Deployment

Production runs on Dokploy at <https://dokploy.shreeman.dev> as the **Refract** application in project *Shreeman* / environment *production*:

- **Source:** GitHub `Shreemanarjun/refract`, branch `main`.
- **Build:** Dockerfile (`dart:3.13.7` builds the Jaspr site → `node:22-alpine` serves it on port 3000 with the proxy).
- **Domain:** `refract.shreeman.dev` (Traefik + Let's Encrypt, container port 3000).
- **Automatic deploy:** trigger type **Tag** with pattern `v*` and Auto Deploy on. Pushing a release tag rebuilds and redeploys the app. `.github/workflows/ci.yml` runs analysis/tests/build for pull requests and `main`, and creates a GitHub Release for `v*` tags.

```sh
git tag v0.1.0 && git push origin v0.1.0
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
- **AI output is a proposal, not truth.** Local rules are intentionally mechanical; hosted models can be wrong. Every edit requires approval, and citation claims should be verified by the author.
- **No Prism import.** Refract can import an exported LaTeX project as `.zip`, but it cannot read Prism's proprietary export automatically.
- **TeX features.** On-demand package fetching and BibTeX work through Siglum; features needing external tools (shell-escape, Biber, SVG/EPS inclusion) are outside the WASM engine's scope.

## Credits & license

Refract is MIT licensed (see [LICENSE](LICENSE)). TeX Live in the browser is provided by [Siglum](https://github.com/SiglumProject/siglum) (MIT) and its BusyTeX fork. Literature metadata comes from [OpenAlex](https://openalex.org) and [Crossref](https://crossref.org). Fonts (Instrument Serif, Inter, JetBrains Mono) load from Google Fonts under the SIL Open Font License. Refract is independent and not affiliated with OpenAI or Anthropic.
