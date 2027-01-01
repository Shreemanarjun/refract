# Deployment

## Production

| Item | Value |
| --- | --- |
| URL | <https://refract.shreeman.dev> |
| Platform | [Dokploy](https://dokploy.shreeman.dev/home) — project **Shreeman**, environment **production**, application **Refract** |
| Application ID | `v_KHZGP1OqhTK1JGyEqni` |
| Source | GitHub `Shreemanarjun/refract`, branch `main` |
| Build | Dockerfile (Dart 3.13.7 build stage → Node 22 Alpine runtime) |
| Container port | `3000` |
| Domain | `refract.shreeman.dev`, HTTPS via Traefik + Let's Encrypt |
| Health check | `GET /healthz` → `{"ok":true,"service":"refract"}` |
| Auto deploy | **On Tag**, patterns `v*`, Auto Deploy enabled |

DNS needs no extra records: the existing proxied wildcard `*.shreeman.dev → 189.72.188.58` covers `refract.shreeman.dev`.

## Automatic release-tag deploys

Dokploy is configured with trigger type **On Tag**, tag pattern `v*`, and Auto Deploy on. Pushing a tag that matches `v*` makes Dokploy pull the tagged commit, build the Dockerfile, and roll the container.

```sh
git tag v0.1.0
git push origin v0.1.0
```

`.github/workflows/ci.yml` runs on pull requests, pushes to `main`, and tags:

1. `dart analyze` (fails on analyzer errors; currently infos are non-blocking — run `dart analyze` locally for the clean list),
2. `dart test` (domain + services),
3. `node --test netlify/functions/opencode-go-ai.test.mjs`,
4. `jaspr build` with Dart 3.13.7,
5. for `v*` tags: creates a GitHub Release with generated notes (`softprops/action-gh-release`).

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
jaspr build
docker build -t refract .
docker run --rm -p 3000:3000 refract
curl -s http://127.0.0.1:3000/healthz
```

`server.mjs` expects the built site at `./public` inside the runtime image; for local testing without Docker, symlink `ln -sfn build/jaspr public` first.

## Environment variables

The Node runtime needs none. Optional:

| Variable | Default | Purpose |
| --- | --- | --- |
| `PORT` | `3000` | Listen port inside the container |
| `HOST` | `0.0.0.0` | Bind address |

AI keys are **user-supplied at runtime** in the browser and are never configured on the server.

## Alternative: Netlify / static host

Everything except OpenCode Go works from a plain static build (`build/jaspr`). To keep OpenCode Go on Netlify, deploy with `netlify/functions/opencode-go-ai.mjs` and a redirect from `/api/ai/opencode-go` to `/.netlify/functions/opencode-go-ai` (200). Without the proxy, OpenCode Go shows a clear 404 message in the AI panel; ChatGPT, Claude, and the offline assistant are unaffected.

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

- `GET /healthz` → 200 JSON.
- `POST /api/ai/opencode-go` without a key → 401 JSON from the proxy (proves the function is live).
- `POST /api/ai/opencode-go` with a fake key → 401 JSON from OpenCode upstream (`Invalid credential`), proving proxy→upstream connectivity without needing a real subscription.
- Open the site in a fresh browser: compile the seeded demo paper; set a real key in Settings to exercise a live provider.
