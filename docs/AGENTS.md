# Agents

Refract ships with two project-scoped OpenCode agents in `.opencode/agents/`. Both are Markdown agents (`mode: subagent`) with V2 `permissions`; the body is the system prompt.

## Implementation agent — `refract-implementer`

File: [`.opencode/agents/refract-implementer.md`](../.opencode/agents/refract-implementer.md)

- Owns feature slices: Jaspr pages/components, Signals state, pure Dart domain logic, browser services, CSS.
- Guardrails: domain stays free of Jaspr/`package:web`; browser code lives in `services/` or stateful pages; landing page keeps its `landing-` class prefix and `web/landing.css`; every action needs an accessible name and a `data-testid` in primary flows; no dependency added without need.
- Must run `dart analyze` on touched files, relevant unit/E2E tests, and report exactly what was verified.
- Landing-page slice in this repo was implemented and independently browser-checked through this agent (responsive 320–1440 px, theme toggle, mobile menu, FAQ accordion, no console errors).

## QA agent — `refract-qa`

File: [`.opencode/agents/refract-qa.md`](../.opencode/agents/refract-qa.md)

- Read-only with respect to production code. Write permission is limited to `docs/**`, `test/**`, `tool/e2e/**`.
- Independently exercises every user-facing feature: landing, projects, templates, editor (autosave, undo/redo), real compiler with pdfLaTeX/XeLaTeX fallback and error guidance, local and mocked remote AI (streaming, validation + repair turn, copy/regenerate, auto-apply file-target guard, automatic History snapshots, live model listing), encrypted chat persistence across reloads, the persistent version badge, literature, version history, share links, live sync, comments, settings, themes, persistence.
- Uses Playwright with installed Chrome against the production build; mocks external AI and literature endpoints for deterministic runs and records a separate real-network smoke.
- Writes `docs/QA-REPORT.md` (feature matrix, evidence, counts, console errors, screenshots, findings ordered by severity) and artifacts under `docs/qa/`.
- Files findings as `QA-###` with severity, steps, expected vs actual, evidence path. Re-runs affected checks after fixes; never downgrades a failure to a pass.

## Hand-off contract

1. **Implementer** makes a scoped change and runs analyzer + relevant tests.
2. **QA** runs `dart analyze` (must report zero issues), `dart test` (199 tests including AI validation/streaming, proxy, encryption codec, history), `node tool/e2e/run.mjs`, and a visual/console pass.
3. Findings go back to the implementer (or orchestrator) as `QA-###`. Fixes are verified by a fresh QA pass.
4. Release only after QA's matrix has no open blocker/high findings; tag `v*` to trigger Dokploy.

## Running an agent

From OpenCode inside the repository:

```text
Use the refract-implementer subagent to add <feature>.
Use the refract-qa subagent to run a full QA pass and update docs/QA-REPORT.md.
```

The orchestrator can also delegate to the matching prompt manually when a harness does not load project agents; the same rules and report formats apply.
