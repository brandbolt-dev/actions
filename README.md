# brandbolt-dev/actions

Shared GitHub Actions steps for BrandBolt repos.

| Action | Does |
| --- | --- |
| `vercel-deploy` | Prebuilt Vercel deploy: prod on `main`, `dev.<apex>` on `dev`, `pr-N.dev.<apex>` per PR linked in a PR comment, preview teardown when the PR closes. Fails if source maps land in public output. Optional `packages-token` (reads `@brandbolt-dev` packages from GitHub Packages) and `sentry-auth-token` (source-map upload during the build) |
| `purge-cloudflare-cache` | Purges a whole Cloudflare zone |

## Usage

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

## Releasing

Callers pin `@v1`, a tag that moves with every non-breaking release. Breaking input or behavior changes go to `v2`.

```sh
git tag v1.2.0 && git tag -f v1
git push origin v1.2.0 && git push -f origin v1
```

## Access

The repo is private. Settings → Actions → General → Access must be set to "Accessible from repositories in the brandbolt-dev organization", or callers fail with "repository not found".
