#!/usr/bin/env bash
set -euo pipefail

: "${CF_ZONE_ID:?}" "${CF_PURGE_API_KEY:?}"

curl -sSf -X POST "https://api.cloudflare.com/client/v4/zones/$CF_ZONE_ID/purge_cache" \
  -H "Authorization: Bearer $CF_PURGE_API_KEY" \
  -H 'Content-Type: application/json' \
  --data '{"purge_everything":true}' | jq -e '.success' >/dev/null
