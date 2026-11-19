# brandbolt-dev/actions

Shared GitHub Actions steps for BrandBolt repos.

| Action | Does |
| --- | --- |
| `vercel-deploy` | Prebuilt Vercel deploy: prod on `main`, `dev.<apex>` on `dev`, `pr-N.dev.<apex>` per PR linked in a PR comment, preview teardown when the PR closes. Fails if source maps land in public output. Optional `packages-token` (reads `@brandbolt-dev` packages from GitHub Packages) and `sentry-auth-token` (source-map upload during the build) |
| `purge-cloudflare-cache` | Purges the given URLs (`files`), or the whole zone when `files` is empty. A missing token fails the step, so callers who want best-effort set `continue-on-error: true` |
| `vps-compose-deploy` | Ships `deploy/docker-compose.prod.yml`, `deploy/deploy.sh` and any extra `files` to `~/app` on a VPS over SSH, then runs `deploy.sh` with a registry token on stdin |
| `cloud-sql-proxy` | Starts a checksum-verified Cloud SQL Auth Proxy on `127.0.0.1` and, given a `database`, exports `DATABASE_URL`. `google-github-actions/auth` and `setup-gcloud` must run first |
| `cloud-run-preview` | Per-PR `pr-N` Cloud Run revision with zero traffic, a sticky PR comment, and tag removal when the PR closes. Does its own auth, build and push |

## Usage

### Vercel site

```yaml
name: Deploy

on:
  push:
    branches: [main]
  pull_request:
    types: [opened, synchronize, reopened, ready_for_review, closed]
  workflow_dispatch:

permissions:
  contents: read
  pull-requests: write

concurrency:
  group: deploy-${{ github.event.pull_request.number || github.ref }}
  cancel-in-progress: ${{ github.ref != 'refs/heads/main' }}

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: brandbolt-dev/actions/vercel-deploy@v1
        with:
          apex: cellamd.com
          vercel-token: ${{ secrets.VERCEL_TOKEN }}
          vercel-org-id: ${{ secrets.VERCEL_ORG_ID }}
          vercel-project-id: ${{ secrets.VERCEL_PROJECT_ID }}
      - uses: brandbolt-dev/actions/purge-cloudflare-cache@v1
        if: github.ref == 'refs/heads/main' && github.event.action != 'closed'
        with:
          token: ${{ secrets.CF_PURGE_API_KEY }}
          zone-id: ${{ vars.CF_ZONE_ID }}
```

- The PR comment carries only the preview URL, so a protected preview still asks for a Vercel login.

### Purge Cloudflare cache

```yaml
name: Purge Cloudflare cache

on:
  workflow_dispatch:

permissions:
  contents: read

jobs:
  purge:
    runs-on: ubuntu-latest
    steps:
      - uses: brandbolt-dev/actions/purge-cloudflare-cache@v1
        with:
          token: ${{ secrets.CF_PURGE_API_KEY }}
          zone-id: ${{ vars.CF_ZONE_ID }}
```

Add `files` (whitespace-separated URLs) to purge only those.

### VPS Compose deploy

Run it after the job that pushes `image`.

```yaml
jobs:
  deploy:
    needs: build
    runs-on: ubuntu-latest
    permissions:
      contents: read
      packages: read
    steps:
      - uses: brandbolt-dev/actions/vps-compose-deploy@v1
        with:
          host: ${{ secrets.VPS_HOST }}
          user: deploy
          ssh-key: ${{ secrets.VPS_SSH_KEY }}
          known-hosts: ${{ secrets.VPS_KNOWN_HOSTS }}
          image: ghcr.io/brandbolt-dev/app:${{ github.sha }}
          files: |
            deploy/Caddyfile
            deploy/config
```

- The repo needs `deploy/docker-compose.prod.yml` (shipped as `app/docker-compose.yml`) and `deploy/deploy.sh`.
- `files` land in `~/app` next to `deploy.sh`. A directory replaces its remote copy.
- Only the host keys in `known-hosts` are trusted, there is no `ssh-keyscan` fallback.
- `packages: read` is for the default `registry-token` (`github.token`), which `deploy.sh` gets on stdin to pull `image`.

### Cloud SQL Auth Proxy

```yaml
jobs:
  migrate:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      id-token: write
    steps:
      - uses: google-github-actions/auth@v3
        with:
          workload_identity_provider: ${{ vars.GCP_WIF_PROVIDER }}
          service_account: ${{ vars.GCP_SERVICE_ACCOUNT }}
      - uses: google-github-actions/setup-gcloud@v3
      - uses: brandbolt-dev/actions/cloud-sql-proxy@v1
        with:
          instance: my-project:us-central1:my-instance
          database: app
          user: app
          password-secret: app-db-password
      - run: psql "$DATABASE_URL" -c 'select 1'
```

- `DATABASE_URL` reaches the job's later steps only when `database` is set, and `user` is then required.
- If you change `version`, change `sha256` too. Take it from the `cloud-sql-proxy.linux.amd64` row of the release notes' digest table and confirm it with `shasum -a 256`.
- Prod callers should pin `version` and `sha256` explicitly.

### Cloud Run preview

```yaml
name: PR preview

on:
  pull_request:
    types: [opened, synchronize, reopened, closed]

concurrency:
  group: preview-${{ github.event.pull_request.number }}
  cancel-in-progress: true

permissions:
  contents: read
  id-token: write
  pull-requests: write

jobs:
  preview:
    runs-on: ubuntu-latest
    concurrency:
      group: cloudrun-my-app-dev
      cancel-in-progress: false
    steps:
      - uses: brandbolt-dev/actions/cloud-run-preview@v1
        with:
          workload-identity-provider: ${{ vars.GCP_WIF_PROVIDER }}
          service-account: ${{ vars.GCP_SERVICE_ACCOUNT }}
          project: my-project
          service: my-app-dev
          image: us-central1-docker.pkg.dev/my-project/my-repo/my-app
          dockerfile: apps/api/Dockerfile
          build-args: |
            APP_ENV=preview
          preview-domain: dev.example.com
```

- Never point `service` at production: the preview inherits its env vars and secrets.
- The job's `concurrency.group` must be the same one used by the job that deploys that service, since both rewrite its traffic.
- Previews pin the serving revision by name, so the service's own deploy must run `gcloud run services update-traffic <service> --to-latest`.
- `deploy-flags` must not contain `--region` or `--project`, use the inputs.
- Add `gha-creds-*.json` to `.dockerignore`, the build context is the repo root and the auth step writes its credentials file there.

## Releasing

Callers pin `@v1`, a tag that moves with every non-breaking release. Breaking input or behavior changes go to `v2`.

New actions or new optional inputs are a minor bump (`v1.x.0`): tag it and move `v1`.

```sh
git tag v1.2.0 && git tag -f v1
git push origin v1.2.0 && git push -f origin v1
```

Callers that hold production credentials may pin a full SHA instead of `@v1`, with the release in a comment:

```yaml
- uses: brandbolt-dev/actions/vps-compose-deploy@<full-sha> # v1.x.y
```

## Access

The repo is private. Settings → Actions → General → Access must be set to "Accessible from repositories in the brandbolt-dev organization", or callers fail with "repository not found".
