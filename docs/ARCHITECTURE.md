# Refract architecture

## Product shape

Refract is a client-side web application built with **Jaspr 0.23** in `client` mode. A small Node server (`server.mjs`) serves the built static files and one serverless proxy route for OpenCode Go. Everything else — projects, compilation, AI calls to ChatGPT/Claude, literature search, zip/share handling — runs in the browser.

```text
┌──────────────────────────── Browser ────────────────────────────┐
│  Jaspr UI (components + pages, SignalState)                     │
│    │                                                            │
│    ├── AppController (signals_core)                             │
│    │     projects · settings · route · toast · settingsOpen     │
│    │     hasProjects = computed(...)                            │
│    │     persists to localStorage: refract.workspace.v1         │
│    │                                                            │
│    ├── domain/* (pure Dart, no Jaspr/web imports)               │
│    │     models, templates, bibtex, literature, highlight,      │
│    │     snippets, share_code, file_utils (zip), ai_prompt,     │
│    │     edit_proposals, local_assistant, ai_providers          │
│    │                                                            │
│    ├── services/* (browser + network)                           │
│    │     compiler_service ──► window.RefractCompiler (bridge.js)│
│    │     ai_service ──► fetch: /api/ai/opencode-go (Go)         │
│    │                       api.openai.com (ChatGPT)             │
│    │                       api.anthropic.com (Claude)           │
│    │     literature_service ──► api.openalex.org / crossref     │
│    │     browser_service, local_store                           │
│    │                                                            │
│    └── BroadcastChannel('refract-live-<projectId>')             │
│          presence · bye · full-project sync between tabs        │
└─────────────────────────────────────────────────────────────────┘
                 │ static files            │ POST /api/ai/opencode-go
                 ▼                         ▼
        server.mjs (Node 22) ──► opencode-go-ai.mjs ──► opencode.ai/inference/go/openai/v1
```

## State management with Signals

All mutable state is held in [`signals_core`](https://pub.dev/packages/signals_core) signals. No app component calls `setState`.

- **`lib/state/signal_state.dart`** defines `SignalState<T extends StatefulComponent>`, a thin Jaspr `State` adapter. It:
  1. calls `initSignalState()` for one-time setup,
  2. starts one `effect()` that calls `trackSignals()` and, on subsequent invalidations, calls `setState(() {})` purely to schedule a rebuild,
  3. disposes the effect and calls `disposeSignalState()` on teardown.
- **`AppController`** owns shared signals: `projects`, `settings`, `route`, `toast`, `settingsOpen`, and a `hasProjects` computed. The root `App` tracks them and re-renders the active page. Route navigation writes both the signal and `window.location.hash`; a `hashchange` subscription feeds browser back/forward into the route signal.
- **Pages** keep local UI state in signals (`_layout`, `_sidebarOpen`, `_completion`, `_project`, etc.). The editor groups batched writes in `_update(() => batch(...))`; `batch` is provided by Signals. DOM-only concerns (textarea value/caret, scroll sync, focus) are synchronized imperatively in microtasks after the signal update so the Signal state stays the source of truth without fighting the browser's native undo stack.
- **Editor autosave** is a debounced timer writing the current project signal into `AppController.saveProjectSilently`, which updates `projects` and persistence without triggering a root-level rebuild.
- **Forms** that should not re-render per keystroke (settings, modal inputs, literature query, comment text) store drafts in signals that are intentionally not read by `trackSignals`. Signals that affect rendering (provider selection, error, theme, loading) are tracked.
- **Presence** is an immutable map signal; every peer update assigns a new map so subscribers are notified.

## Domain layer

Pure Dart, VM-testable (`dart test`):

| File | Responsibility |
| --- | --- |
| `models.dart` | `Project`, `ProjectFile`, `ChatThread`, `ChatMessage`, `EditProposal` (with undo snapshots), `ProjectComment`, `ProjectVersion`, `AppSettings`; file-path validation; JSON codecs |
| `ai_providers.dart` | Provider presets for OpenCode Go / ChatGPT / Claude (base URL, default + suggested models, protocol, key hints) |
| `templates.dart` | Five gallery templates + demo seed; all compile; optimized base64 figure in `figure_asset.dart` |
| `bibtex.dart` | Balanced-brace BibTeX parser, formatter, citation-key generator, display helpers |
| `literature.dart` | OpenAlex + Crossref response parsers, `Paper → BibEntry`, BibTeX append |
| `highlight.dart` | LaTeX tokenizer (comments, commands, environments, math, citations, refs) that preserves source text exactly |
| `snippets.dart` | Snippet palette, command catalog, completion context calculation, caret-aware insertion |
| `share_code.dart` | gzip + base64url snapshot encoding/decoding with size and validation limits |
| `file_utils.dart` | Text/binary classification, UTF-8/base64 conversion, zip export/import with root-folder stripping, size caps, main-file detection |
| `ai_prompt.dart` | System prompt + full-project context builder (files, active file, compile error + log tail) |
| `edit_proposals.dart` | Parse `{reply, edits[]}`, validate/apply/dismiss/undo with last-write protection |
| `local_assistant.dart` | Deterministic proofreading rules, compile-fix heuristics, outline, stats, offline fallback |
| `workspace_codec.dart`, `routing.dart`, `text_stats.dart` | Persistence JSON, hash routes, word/line/time formatting |

## Compiler pipeline

1. `tool/compiler/bridge-entry.js` bundles `@siglum/engine` (esbuild, IIFE) into `web/compiler/bridge.js`; `web/compiler/worker.js` is copied from the package. The bridge exposes `window.RefractCompiler.compile(requestJson, onEvent)` and `reset()`.
2. `lib/services/compiler_service.dart` calls it through `dart:js_interop` with `{mainFile, engine, files: {path: {text} | {base64}}}`.
3. The bridge resolves the hosted TeX Live 2026 runtime via Siglum's signed manifest (`packages.siglum.org`), mounts project files into the WASM VFS, compiles with pdfLaTeX/XeLaTeX (auto-detected), runs BibTeX when requested, and returns a Blob URL + log + byte count.
4. The PDF URL is shown in a native browser PDF iframe; no PDF leaves the machine. Output and logs are cached by Siglum's OPFS/IndexedDB layer for subsequent compiles.
5. First compile downloads runtime assets; UI shows live progress events. Errors surface the message + log tail with **Fix with AI** and **Retry**.

## AI integrations

`buildAiHttpRequest(settings, messages, sessionId, proxyOrigin)` is a pure function returning URL, headers, and JSON body; `requestAiCompletion` executes it with `http`.

| Provider | Protocol | Request | Response parser |
| --- | --- | --- | --- |
| OpenCode Go | OpenAI-compatible via same-origin proxy | `POST {origin}/api/ai/opencode-go`; headers `Authorization: Bearer`, `x-opencode-session: ses_<threadId>`; body `{model, messages, session}` | OpenAI `choices[0].message.content` |
| ChatGPT | OpenAI Chat Completions | `POST {base}/chat/completions`; `Authorization: Bearer`; body `{model, messages}` | Same as above |
| Claude | Anthropic Messages | `POST {base}/messages`; `x-api-key`, `anthropic-version: 2026-10-21`, `anthropic-dangerous-direct-browser-access: true`; system extracted; `max_tokens: 4096` | Concatenate `content[]` blocks of type `text` |

Sampling parameters (`temperature`) are omitted for compatibility with reasoning/newer models.

### OpenCode Go proxy

OpenCode Go does not answer browser CORS preflights and requires a stable `x-opencode-session` header. `netlify/functions/opencode-go-ai.mjs` is a Web-standard `Request → Response` handler that:

- accepts `POST` only; requires a bearer key of at least 8 characters;
- rejects malformed JSON, missing `model`/`messages`, and bodies over 1.5 MB;
- validates or generates a `ses_…` session ID;
- forwards only `{model, messages, temperature?}` to the fixed upstream `https://opencode.ai/inference/go/openai/v1/chat/completions`;
- relays upstream status/body/content-type with `Cache-Control: no-store`;
- maps network failures to a 502 JSON error.

`server.mjs` (production) and Netlify Functions both call the same handler. Keys are forwarded per request and never stored server-side. The static frontend CSS/HTML/JS and health endpoint are also served by `server.mjs` with path traversal protection.

## Sync, sharing, comments

- **Live tabs:** each editor opens `BroadcastChannel('refract-live-<projectId>')`, announces presence, replies to new peers, heartbeats every 3 s, prunes peers unseen for 30 s, and posts a `bye` on dispose. Edits are debounced (90 ms) into full-project `sync` messages; last write wins. Receiving a sync replaces local project state, persists silently, and re-syncs the textarea DOM without rebroadcasting.
- **Snapshots:** `encodeShareCode` gzips `{v:1, name, mainFile, templateId, files}` + base64url. Files only — settings, API keys, chats, comments and versions are excluded. Links over 20,000 characters show a truncation warning.
- **Comments:** notes anchor to file + line + optional selected quote; they live in project state so autosave, snapshots, exports and live sync include them.

## Security & privacy

- No analytics, telemetry, accounts, or backend database.
- API keys are stored only in `localStorage`; exports/share codes exclude them. The proxy never persists them.
- File paths are validated for UI/import; zip imports enforce count/size caps and skip unsafe or unsupported names. Static server rejects traversal.
- Zip/share decompression is bounded (3 MB payload, 4 MB project, 3 MB/file, 200 files). Share payloads are re-validated after decode.
- Rendered LaTeX is never injected into the app DOM: the editor renders text nodes only; PDFs run inside the browser's PDF viewer iframe.
- External links opened from literature results use `noopener,noreferrer`.

## Known limits

- Single-browser live collaboration only; cross-device realtime needs a relay/CRDT layer (not in this build).
- `localStorage` capacity bounds project size; heavy binary uploads should use small figures.
- Static deployment targets that do not run the Node server cannot use OpenCode Go (ChatGPT/Claude and everything else still work).
- TeX Live runtime assets are fetched from Siglum's public package service on first use; a fully offline first run is not possible.
