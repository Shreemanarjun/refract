# Deployment

## Production

| Item | Value |
| --- | --- |
| URL | <https://refract.shreeman.dev> |
| Platform | [Dokploy](https://dokploy.shreeman.dev/home) — project **Shreeman**, environment **production**, application **Refract** |
| Application ID | `v_KHZGP1OqhTK1JGyEqni` |
| Source | GitHub `Shreemanarjun/refract`, branch `main` |
| Build | Dockerfile (Dart 3.13.7: `jaspr build` + `dox build` native bundle → Debian Bookworm slim runtime, non-root, port 3000) |
| Container port | `3000` |
| Domain | `refract.shreeman.dev`, HTTPS via Traefik + Let's Encrypt |
| Health check | `GET /healthz` → `{"ok":true,"service":"refract","version":"0.1.8"}` |
| Auto deploy | **On Tag**, patterns `v*`, Auto Deploy enabled |

DNS needs no extra records: the existing proxied wildcard `*.shreeman.dev → 189.72.188.58` covers `refract.shreeman.dev`.

## Automatic release-tag deploys

Dokploy is configured with trigger type **On Tag**, tag pattern `v*`, and Auto Deploy on. Pushing a tag that matches `v*` makes Dokploy pull the tagged commit, build the Dockerfile, and roll the container.

```sh
# 1. Bump the version in lib/domain/version.dart and pubspec.yaml together
#    (test/version_test.dart fails CI if they drift).
git tag v0.1.8
git push origin v0.1.6
```

`.github/workflows/ci.yml` runs on pull requests, pushes to `main`, and tags:

1. `dart analyze` (fails on analyzer errors; currently infos are non-blocking — run `dart analyze` locally for the clean list),
2. `dart test` (202 domain/service tests, including AI validation/streaming, font compatibility, proxy and crypto codec),
3. `jaspr build` with Dart 3.13.7,
4. for `v*` tags: creates a GitHub Release with generated notes (`softprops/action-gh-release`).

Dokploy's tag trigger runs independently of GitHub Actions, so the site is redeployed directly from the tag. Wait for both the Actions run and the Dokploy deployment to finish before verifying.

> Why Dart 3.13.7 and not `dart:stable`? On Dart 3.14, `jaspr_builder 0.23.4` (analyzer ^12) conflicts with `build_web_compilers` (analyzer ≥13.3). Pin 3.13.7 until the builder stack is upgraded together.

## Manual redeploy / rollback

- **Dokploy UI:** open <https://dokploy.shreeman.dev/home> → project *Shreeman* → application *Refract* → **Deploy** → **Confirm**. Watch the deployment log under **Deployments**.
- **Read state (browser session cookie):**

  ```js
  await fetch('/api/trpc/application.one?input=' + encodeURIComponent(JSON.stringify({json:{applicationId:'v_KHZGP1OqhTK1JGyEqni'}})), {credentials:'include'}).then(r=>r.json())
  ```

  Relevant fields: `buildType`, `dockerfile`, `dockerContextPath`, `autoDeploy`, `triggerType`, `triggerTags`, `domains[]`, `applicationStatus`.
- **Rollback:** pick a previous successful deployment in the Dokploy **Deployments** tab and redeploy that commit (or `git revert` and tag a new patch release).

## Local container run

```sh
docker build -t refract .
docker run --rm -p 3000:3000 refract
curl -s http://127.0.0.1:3000/healthz
```

Without Docker, run the Dart server directly after building the client:

```sh
jaspr build
PORT=3000 dart run bin/server.dart   # serves build/jaspr + /api/ai/opencode-go
```

`bin/server.dart` resolves static files from `REFRACT_STATIC_DIR`, then `public/`, then `build/jaspr/` (whichever contains `index.html`). The Docker build stages the client in `public/` before `dox build` (which replaces `build/`) and copies both the bundle and `public/` into the runtime image.

Cache busting: static files are served with `Cache-Control: public, max-age=0` (ETag revalidation) and `index.html` (served `no-cache`) rewrites local JS/CSS URLs to `?v=<buildId>`, where `buildId` is a hash of the client asset sizes/timestamps computed at server start. This avoids Cloudflare's default 4-hour JS/CSS edge cache serving a previous deploy after a release; `window.REFRACT_BUILD` also versions `compiler/worker.js`.

The OpenCode Go relay lives in `lib/server/opencode_proxy.dart` (pure Dart, injectable HTTP client) and is unit-tested by `dart test`; `bin/server.dart` wires it to `POST /api/ai/opencode-go` (other methods → 405).

## Environment variables

The runtime needs none. Optional:

| Variable | Default | Purpose |
| --- | --- | --- |
| `PORT` | `3000` | Listen port inside the container |
| `HOST` | `0.0.0.0` | Bind address |
| `APP_KEY` | random per boot | 32-char Dox cookie key; set it to keep cookies valid across restarts |
| `REFRACT_STATIC_DIR` | `public` (or `build/jaspr`) | Override the static client directory |

AI keys are **user-supplied at runtime** in the browser and are never configured on the server.

## Alternative: static host

Everything except OpenCode Go works from a plain static build (`build/jaspr`). A static host has no `/api/ai/opencode-go` relay, so OpenCode Go shows a clear 404 message in the AI panel; ChatGPT, Claude, fetched model lists for those providers, and the offline assistant are unaffected. There is no Node/Netlify function anymore — the relay is the Dart Dox server.

## Verification

After each deploy run:

```sh
/Users/shreemanarjunsahu/.config/opencode/skills/fast-deploy/scripts/verify.sh https://refract.shreeman.dev/ \
  --title-substr "Refract" \
  --asset /app.css --asset /landing.css --asset /compiler/bridge.js \
  --asset /compiler/worker.js \
  --origin 189.72.188.58
```

Manual spot checks:

- `GET /healthz` → 200 JSON including the deployed `version` (matches the visible version badge).
- `POST /api/ai/opencode-go` without a key → 401 JSON from the proxy (proves the function is live).
- `POST /api/ai/opencode-go` with a fake key → 401 JSON from OpenCode upstream (`Invalid credential`), proving proxy→upstream connectivity without needing a real subscription.
- Open the site in a fresh browser: compile the seeded demo paper; set a real key in Settings to exercise a live provider.
