# Refract architecture

## Product shape

Refract is a **Dart-only** full-stack web application: the client is built with **Jaspr 0.23** in `client` mode, and the server is a Dart **Dox** app (`bin/server.dart`, `dox_core 3.3.3`) compiled with `dox build` into a native bundle. Dox serves the static client, `/healthz`, and one relay route for OpenCode Go. Everything else — projects, compilation, AI calls to ChatGPT/Claude, literature search, zip/share handling, encrypted chat storage — runs in the browser.

```text
┌──────────────────────────── Browser ────────────────────────────┐
│  Jaspr UI (components + pages, SignalState)                     │
│    │                                                            │
│    ├── AppController (signals_core)                             │
│    │     projects · settings · route · toast · settingsOpen     │
│    │     ready · hasProjects = computed(...)                    │
│    │     serialized async saves to localStorage                 │
│    │     chats encrypted AES-256-GCM (ChatCipher, IndexedDB key)│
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
│    │                       live model lists per provider        │
│    │     chat_crypto ──► Web Crypto AES-256-GCM + IndexedDB key │
│    │     literature_service ──► api.openalex.org / crossref     │
│    │     browser_service, local_store                           │
│    │                                                            │
│    └── BroadcastChannel('refract-live-<projectId>')             │
│          presence · bye · full-project sync between tabs        │
└─────────────────────────────────────────────────────────────────┘
                 │ static files            │ POST /api/ai/opencode-go
                 ▼                         ▼
        bin/server.dart (Dox) ──► lib/server/opencode_proxy.dart ──► opencode.ai/inference/go/openai/v1
```

## State management with Signals

All mutable state is held in [`signals_core`](https://pub.dev/packages/signals_core) signals. No app component calls `setState`.

- **`lib/state/signal_state.dart`** defines `SignalState<T extends StatefulComponent>`, a thin Jaspr `State` adapter. It:
  1. calls `initSignalState()` for one-time setup,
  2. starts one `effect()` that calls `trackSignals()` and, on subsequent invalidations, calls `setState(() {})` purely to schedule a rebuild,
  3. disposes the effect and calls `disposeSignalState()` on teardown.
- **`AppController`** owns shared signals: `projects`, `settings`, `route`, `toast`, `settingsOpen`, `ready`, and a `hasProjects` computed. `init()` loads the encrypted workspace (showing a boot state until `ready`), then the root `App` re-renders the active page. Route navigation writes both the signal and `window.location.hash`; a `hashchange` subscription feeds browser back/forward into the route signal. Workspace writes go through a single serialized async queue so rapid saves cannot reorder older state over newer state.
- **Pages** keep local UI state in signals (`_layout`, `_sidebarOpen`, `_completion`, `_project`, etc.). The editor groups batched writes in `_update(() => batch(...))`; `batch` is provided by Signals. DOM-only concerns (textarea value/caret, scroll sync, focus) are synchronized imperatively in microtasks after the signal update so the Signal state stays the source of truth without fighting the browser's native undo stack.
- **Editor autosave** is a debounced timer writing the current project signal into `AppController.saveProjectSilently`, which updates `projects` and awaits encrypted persistence without triggering a root-level rebuild. **Undo/Redo** (`lib/domain/edit_history.dart`) keeps bounded `EditSnapshot` stacks in the project: typing bursts coalesce (same key within 3 s), every discrete edit (file operations, AI edits, restores) adds a snapshot, undo pushes the current files to redo, and new edits clear redo. Stacks persist with the project and restore the main-file pointer.
- **Forms** that should not re-render per keystroke (settings, modal inputs, literature query, comment text) store drafts in signals that are intentionally not read by `trackSignals`. Signals that affect rendering (provider selection, error, theme, loading) are tracked.
- **Presence** is an immutable map signal; every peer update assigns a new map so subscribers are notified.

## Domain layer

Pure Dart, VM-testable (`dart test`):

| File | Responsibility |
| --- | --- |
| `models.dart` | `Project`, `ProjectFile`, `ChatThread`, `ChatMessage`, `EditProposal`, `EditSnapshot`, `ProjectComment`, `ProjectVersion`, `AppSettings`; file-path validation; JSON codecs |
| `edit_history.dart` | Bounded undo/redo stacks (`pushUndo`, `undoProject`, `redoProject`) with typing coalescing and main-file safety |
| `latex_compat.dart` | XeLaTeX/pdfLaTeX compatibility shim: strips XeLaTeX-only packages/commands, sanitizes babel `bidi=` options, maps Unicode symbols, injects `lmodern` for T1/`fontenc`/`textcomp`/elsarticle and substitutes Latin Modern for font packages whose Type 1/TFM files are absent from the browser bundle, maps default itemize bullets to math symbols, recognises repairable font failures |
| `compile_diagnostics.dart` | Turns raw compile errors and logs into a plain-language summary plus concrete next steps (missing package, missing font, missing asset, XeLaTeX-only command, minted/biblatex/Beamer guidance, syntax/capacity errors, generic fallback) |
| `ai_stream.dart` | SSE decoder, OpenAI/Claude stream delta extraction, and incremental `reply` string decoding (`streamingReplyText`) for the live chat bubble |
| `edit_targets.dart` | Auto-apply target guard: detects files named in the prompt and allows auto-apply only to named files or the active file, holding cross-file proposals for review |
| `ai_providers.dart` | Provider presets for OpenCode Go / ChatGPT / Claude (base URL, default + suggested models, protocol, key hints) |
| `templates.dart` | Five gallery templates + demo seed; all compile; optimized base64 figure in `figure_asset.dart` |
| `bibtex.dart` | Balanced-brace BibTeX parser, formatter, citation-key generator, display helpers |
| `literature.dart` | OpenAlex + Crossref response parsers, `Paper → BibEntry`, BibTeX append |
| `highlight.dart` | LaTeX tokenizer (comments, commands, environments, math, citations, refs) that preserves source text exactly |
| `snippets.dart` | Snippet palette, command catalog, completion context calculation, caret-aware insertion |
| `share_code.dart` | gzip + base64url snapshot encoding/decoding with size and validation limits |
| `file_utils.dart` | Text/binary classification, UTF-8/base64 conversion, zip export/import with root-folder stripping, size caps, main-file detection |
| `ai_prompt.dart` | System prompt + full-project context builder (files, active file, compile error + log tail) |
| `edit_proposals.dart` | Parse `{reply, edits[]}`, validate/apply/dismiss/undo with last-write protection; `validateAiProposal`, `checkAiResponse` and `buildEditRepairPrompt` power the pre-display validation and one-turn self-repair loop |
| `version.dart` | Single source of the app version (`kAppVersion`, label, GitHub release URL), kept in sync with `pubspec.yaml` by `test/version_test.dart` and exposed by `/healthz` and the `VersionBadge` component |
| `local_assistant.dart` | Deterministic proofreading rules, compile-fix heuristics, outline, stats, offline fallback |
| `workspace_codec.dart`, `routing.dart`, `text_stats.dart` | Plain JSON codec plus async encrypted codec (`encodeWorkspaceEncrypted`/`decodeWorkspaceEncrypted`) with legacy plaintext migration, hash routes, word/line/time formatting |
| `services/chat_crypto.dart` | `ChatCipher`: Web Crypto AES-256-GCM, 96-bit nonce per save, project id as additional authenticated data, device key in IndexedDB (`refract-vault/keys`) with localStorage fallback |

## Compiler pipeline

1. `tool/compiler/bridge-entry.js` bundles `@siglum/engine` (esbuild, IIFE) into `web/compiler/bridge.js`; `web/compiler/worker.js` is copied from the package. The bridge exposes `window.RefractCompiler.compile(requestJson, onEvent)` and `reset()`.
2. `lib/services/compiler_service.dart` calls it through `dart:js_interop` with `{mainFile, engine, files: {path: {text} | {base64}}}`.
3. The bridge resolves the hosted TeX Live 2026 runtime via Siglum's signed manifest (`packages.siglum.org`), mounts project files into the WASM VFS, compiles, runs BibTeX when requested, and returns a Blob URL + log + byte count.
   - **Auto** uses pdfLaTeX and runs `makePdfLatexCompatible` first. It drops XeLaTeX-only packages/commands (`fontspec`, `unicode-math`, `polyglossia`, `babelprovide`, `babelfont`, etc.), removes `bidi=` options from `babel` (pdfLaTeX only supports `bidi=default`), maps Greek/math/typography Unicode to LaTeX, and maps default `itemize` bullet labels to math symbols because the bundled pdfLaTeX fonts omit the Text Companion (`tcrm*`) font that default bullets request. Any change is compiled with pdfLaTeX and shown as a visible compatibility notice; unchanged documents compile raw.
   - **Font fallback:** Siglum's browser bundle lacks several Type 1/TFM font sets and EC/TS1 fonts. The shim strips unsupported font packages (mathptmx, mathpazo, times, helvet, newtx/newpx, txfonts/pxfonts, XCharter/charter, fourier, utopia, bookman, newcent, cmbright, common OpenType-style packages, …) and injects `\usepackage{lmodern}` when T1 `fontenc`, `textcomp`, `elsarticle`, or a stripped font package is detected. Bundled packages that already work (lmodern, TeX Gyre `tg*`, libertine/libertinus, ebgaramond, kpfonts, stix2, mlmodern, courier, fontawesome5, pifont) are preserved. Any change is compiled with pdfLaTeX and shown as a visible compatibility notice; unchanged documents compile raw.
   - **Diagnostics:** when compilation still fails, `diagnoseCompileFailure` classifies the error/log into a summary and ordered steps shown in the error card as **How to fix it** (`[data-testid="compile-guidance"]`): minted → listings, biblatex → BibTeX, Beamer → article, missing package/asset, font advice, XeLaTeX-only commands, syntax/capacity errors, and a generic Fix with AI / Undo / Retry fallback.
   - **Explicit XeLaTeX** is attempted first; the Siglum browser build currently fails to initialize XeTeX's font database (`cannot read font names`, exit 3). Refract detects that exact failure, retries with pdfLaTeX (with the compatibility shim), and reports the fallback. Real XeLaTeX syntax errors are returned as-is.
   - **Explicit pdfLaTeX** compiles raw first and retries with the shim only for the known missing Text Companion font failure.
4. The PDF URL is shown in a native browser PDF iframe; no PDF leaves the machine. Output and logs are cached by Siglum's OPFS/IndexedDB layer for subsequent compiles.
5. First compile downloads runtime assets; UI shows live progress events. Errors surface the message + log tail with **Fix with AI** and **Retry**.

## AI integrations

`buildAiHttpRequest(settings, messages, sessionId, proxyOrigin)` is a pure function returning URL, headers, and JSON body; `requestAiCompletion` executes it with `http`.

| Provider | Protocol | Request | Response parser |
| --- | --- | --- | --- |
| OpenCode Go | OpenAI-compatible via same-origin Dox proxy | `POST {origin}/api/ai/opencode-go`; headers `Authorization: Bearer`, `x-opencode-session: ses_<threadId>`; body `{model, messages}` | OpenAI `choices[0].message.content` |
| ChatGPT | OpenAI Chat Completions | `POST {base}/chat/completions`; `Authorization: Bearer`; body `{model, messages}` | Same as above |
| Claude | Anthropic Messages | `POST {base}/messages`; `x-api-key`, `anthropic-version: 2026-10-21`, `anthropic-dangerous-direct-browser-access: true`; system extracted; `max_tokens: 4096` | Concatenate `content[]` blocks of type `text` |

Sampling parameters (`temperature`) are omitted for compatibility with reasoning/newer models.

**Streaming:** `buildAiHttpRequest(..., stream: true)` adds `stream: true` plus `Accept: text/event-stream` for all three providers, and OpenCode Go forwards `stream: true` through the proxy. `requestAiCompletionDetailed` uses `http.Client.send` (browser `fetch` with a `ReadableStream` reader on web), decodes SSE with `SseDecoder` (`lib/domain/ai_stream.dart`), extracts OpenAI `choices[0].delta.content` or Claude `content_block_delta.text_delta` chunks, and invokes `onDelta` per chunk. Because the model emits `{reply, edits}` JSON, `streamingReplyText` incrementally decodes just the top-level `reply` string (escapes, `\uXXXX`, surrogate pairs) for the live chat bubble; when the stream finishes, `parseAiResponse` parses the full payload for proposals. JSON responses to a streaming request are still decoded in one pass. The Dox proxy relays upstream SSE bytes as a `Stream<List<int>>` without buffering once fallback checks pass. Because `DoxResponse(Stream)` on Dox's native server buffers until 64 KiB or close, the proxy handler calls `req.takeOverResponse()`, sets `bufferOutput = false`, flushes headers immediately, and writes/flushes every upstream chunk directly to `req.httpRequest.response`.

**Live model lists:** `buildModelListRequest` / `parseModelList` / `listAiModels` support all three providers. OpenCode Go calls `GET https://opencode.ai/inference/go/v1/models` directly (CORS is allowed; filters to `type == "chat"`), ChatGPT calls `GET {base}/models`, Claude calls `GET {base}/models?limit=100`. Settings fetches on demand (or on open when a key exists) and offers a select of returned IDs alongside the editable model field.

**Auto-apply with file-target guard:** when `AppSettings.autoApplyAiEdits` is on (AI panel checkbox), proposals are written to the live project after a single Undo snapshot only if `edit_targets.dart` allows them: files explicitly named in the prompt (by path or basename) or the active file when no file is named. Proposals that target another file stay pending for manual Apply/Dismiss, and the toast names the edited files and any held edits. The system prompt also states `ACTIVE FILE`/`DEFAULT EDIT TARGET` and forbids silently redirecting edits to another file.

**AI prompt and transcript:** `aiSystemPrompt` is a structured prompt with strict JSON output rules, workspace-truth and verbatim-`search` rules, multi-file/compile-safety guidance, reply-quality rules, and three compact examples; `buildProjectContext` adds a `FILE INDEX` plus active/default edit target and file sections. The chat transcript uses `_scrollChatSoon`, which retries on animation frames so opening an editor after refresh, switching threads, opening the AI panel, sending, streaming, or retrying always lands on the newest message.

**AI panel streaming UI:** while a turn is in flight, `_aiStreamingText` renders an `[data-testid="ai-streaming"]` bubble with the partial reply and a blinking caret; once the full reply arrives, the stream state clears and the normal persisted `ChatMessage` (with model/fallback metadata) is appended. Offline replies and JSON-fallback responses show the existing thinking indicator until they complete.

**Validation and self-repair:** after a response parses, `checkAiResponse` validates each proposed edit against the live project (`validateAiProposal`): canonical path casing, missing paths, missing/ambiguous `search` strings, binary files, file/project limits. If any edit fails, Refract sends one repair turn containing the previous response plus `buildEditRepairPrompt` with the exact validation errors; if the repaired response has fewer invalid edits it replaces the first. Remaining invalid edits are dropped and the reply ends with a short note naming the skipped paths. Valid proposals are auto-applied or shown as proposal cards. The system prompt also tells every provider that the workspace files are the source of truth, that `search` text must be copied verbatim from the current file (never from pasted text or memory), that edits must not be claimed as applied, and to stay concise and preserve LaTeX/citations.

**Multi-file edits and compile verification:** the system prompt explicitly lets the model edit several project files in one response (preamble + section, label + ref, citation + `.bib` entry, creating a referenced file) with exact paths, one edit per change, and warns against duplicate labels/citation keys. `checkAiResponse` validates proposals sequentially against a shadow project (`_applyProposalToShadow`), so later edits are checked against the state earlier edits produce. After applying edits, if the author had already compiled the project, the editor automatically re-runs `_compile()` so a successful AI compile fix produces a fresh PDF and any new error is shown immediately.

**Response actions and snapshots:** assistant replies show **Copy** and **Regenerate** actions (the last reply; regenerating removes it and reruns the previous user prompt). Applying an AI edit — manual Apply or Auto-apply — automatically appends a pre-edit `ProjectVersion` snapshot (`withVersionSnapshot`, label `Before AI edit · <path>`) to History so History → Restore reverts the change.

**Failure retry:** provider/network errors become an error bubble with **Retry** and **Settings** buttons. Retrying removes the failed bubble, looks up the preceding user prompt in that thread, and re-runs the request with the current settings (so a fixed key/base URL takes effect immediately) without duplicating the user's message. OpenCode Go 5xx responses map to an explanatory message pointing at Retry or trying another model; when the proxy's fallback model answered, the message stores the actual model (`ChatMessage.model`) and the requested one (`fallbackFrom`), shows a `FALLBACK` badge, and raises a toast. The default OpenCode Go model is `gpt-6-luna` rather than the frequently failing `glm-5.3`.

### OpenCode Go proxy (Dart / Dox)

OpenCode Go does not answer browser CORS preflights and requires a stable `x-opencode-session` header. The relay is implemented in Dart:

- `lib/server/opencode_proxy.dart` — pure function `proxyOpenCodeGo(...)` with an injectable `http.Client`:
  - requires a bearer key of at least 8 characters (otherwise 401);
  - rejects missing `model`/`messages` (400) and encoded bodies over 1.5 MB (413);
  - validates or generates a `ses_<32 hex>` session ID;
  - forwards only `{model, messages, temperature?, stream?}` to the fixed upstream `https://opencode.ai/inference/go/openai/v1/chat/completions`;
  - **model fallback:** if the requested model returns a transient upstream error (500/502/503/504, or the 400 "hosted outside Europe" restriction), the proxy tries `openCodeGoFallbackModels` in order (`gpt-6-luna`, `gpt-5.6-luna`, `gemini-4-argon`, `claude-haiku-5-5`, `grok-4.7`). Live checks in January 2027 showed `glm-5.3`, `kimi-k3.1-pro`, `glm-5.4` and `deepseek-v4.1-flash` intermittently failing with OpenCode Go's `{"code":"server_error","message":"Server Error"}`, while those fallback models answered reliably with full project context. Auth, quota and rate-limit responses are never retried.
  - relays upstream status/body/content-type with `Cache-Control: no-store` and adds `x-refract-model` (actual model) plus `x-refract-fallback: true` / `x-refract-requested-model` when a fallback answered; maps timeouts/network failures to 502 JSON.
- `bin/server.dart` — Dox app with `RefractRouter`: `Route.staticFiles('/', staticDir)`, `GET /` + `/index.html` (no-cache), `GET /healthz` (returns `{ok, service, version}`), and `POST /api/ai/opencode-go` (other methods → 405 JSON with `Allow: POST`). Memory cache, single isolate, random 32-char `APP_KEY` per boot (or `APP_KEY` env). Static directory resolves `REFRACT_STATIC_DIR` → `public/` → `build/jaspr/`. Dox rejects path traversal in static routes.
- The Docker build runs `jaspr build`, copies the client to `public/`, runs `dox build` (which wipes `build/` and emits `build/bundle` with the native server plus TLS/HTTP/conversion assets), and copies `public/` beside the bundle.
- **Cache busting:** Jaspr filenames are not content-hashed (`main.client.dart.js`, `app.css`, `compiler/worker.js`), so Cloudflare's default JS/CSS edge TTL once served stale clients for hours after a deploy. `bin/server.dart` now serves static files with `Cache-Control: public, max-age=0` (ETag/Last-Modified revalidation), computes a build id from static asset stats, appends `?v=<buildId>` to local JS/CSS URLs in `index.html`, and exposes `window.REFRACT_BUILD` so `bridge.js` requests `compiler/worker.js?v=<buildId>` too. `index.html` stays `no-cache`.

Keys are forwarded per request and never stored server-side.

## Sync, sharing, comments

- **Live tabs:** each editor opens `BroadcastChannel('refract-live-<projectId>')`, announces presence, replies to new peers, heartbeats every 3 s, prunes peers unseen for 30 s, and posts a `bye` on dispose. Edits are debounced (90 ms) into full-project `sync` messages; last write wins. Receiving a sync replaces local project state, persists silently, and re-syncs the textarea DOM without rebroadcasting.
- **Version badge:** `VersionBadge` renders `v<kAppVersion>` on the landing nav/footer, projects topbar, editor topbar, share topbar, settings footer and boot splash, linking to the matching GitHub release. Release checklist: bump `lib/domain/version.dart` and `pubspec.yaml` together, then push the matching `v<version>` tag.
- **Snapshots:** `encodeShareCode` gzips `{v:1, name, mainFile, templateId, files}` + base64url. Files only — settings, API keys, chats, comments and versions are excluded. Links over 20,000 characters show a truncation warning.
- **Comments:** notes anchor to file + line + optional selected quote; they live in project state so autosave, snapshots, exports and live sync include them.

## Security & privacy

- No analytics, telemetry, accounts, or backend database.
- API keys and app settings are stored only in this browser's `localStorage`; exports/share codes exclude them. The proxy never persists them.
- **Chat encryption at rest:** every project's `threads` are serialized to JSON, encrypted with AES-256-GCM (fresh 12-byte IV per save, project id as AAD), and stored as `encryptedThreads: "v1:<base64url>"`; the plaintext `threads` key is removed before writing. The 256-bit device key is generated once with Web Crypto and stored in IndexedDB database `refract-vault`, store `keys`, id `chat-device-key-v1` (localStorage fallback). If decryption fails for one project (different key/corrupt blob), files and settings still load and only that project's chats are dropped. Legacy plaintext workspaces are read once and rewritten encrypted on the next save. If Web Crypto/IndexedDB are unavailable the app stays usable and persists files/settings without chats rather than writing plaintext.
- File paths are validated for UI/import; zip imports enforce count/size caps and skip unsafe or unsupported names. Static server rejects traversal.
- Zip/share decompression is bounded (3 MB payload, 4 MB project, 3 MB/file, 200 files). Share payloads are re-validated after decode.
- Rendered LaTeX is never injected into the app DOM: the editor renders text nodes only; PDFs run inside the browser's PDF viewer iframe.
- External links opened from literature results use `noopener,noreferrer`.

## Known limits

- Single-browser live collaboration only; cross-device realtime needs a relay/CRDT layer (not in this build).
- `localStorage` capacity bounds project size; heavy binary uploads should use small figures.
- Static deployment targets that do not run the Dart Dox server cannot use OpenCode Go (ChatGPT/Claude and everything else still work).
- The Siglum browser XeLaTeX engine cannot start in this build (font database failure); Auto and explicit XeLaTeX use pdfLaTeX with a compatibility shim, so genuinely XeLaTeX-only glyph shaping/CJK font rendering is approximated rather than native.
- TeX Live runtime assets are fetched from Siglum's public package service on first use; a fully offline first run is not possible.
