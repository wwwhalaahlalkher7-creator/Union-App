#!/usr/bin/env bash
set -euo pipefail

# Deploy the Worker and its database migrations while explicitly pinning the
# app version to the approved production release supplied by the caller.
# Always run Wrangler from the API directory, regardless of the workflow's cwd.
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR/services/api"

: "${CLOUDFLARE_API_TOKEN:?Missing CLOUDFLARE_API_TOKEN}"
: "${CLOUDFLARE_ACCOUNT_ID:?Missing CLOUDFLARE_ACCOUNT_ID}"
: "${GOOGLE_APPS_SCRIPT_DRIVE_URL:?Missing GOOGLE_APPS_SCRIPT_DRIVE_URL}"
: "${GOOGLE_APPS_SCRIPT_GMAIL_URL:?Missing GOOGLE_APPS_SCRIPT_GMAIL_URL}"
: "${GOOGLE_APPS_SCRIPT_DRIVE_TOKEN:?Missing GOOGLE_APPS_SCRIPT_DRIVE_TOKEN}"
: "${GOOGLE_APPS_SCRIPT_GMAIL_TOKEN:?Missing GOOGLE_APPS_SCRIPT_GMAIL_TOKEN}"
: "${PRODUCTION_APP_VERSION:?Missing PRODUCTION_APP_VERSION}"

if [[ ! "$PRODUCTION_APP_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Invalid production app version: $PRODUCTION_APP_VERSION" >&2
  exit 1
fi

npx wrangler d1 migrations apply leo-association-db --remote

# Synchronize only the explicitly allowlisted runtime secrets.
bash "$ROOT_DIR/ci/sync_cloudflare_secrets.sh"

# Account ID only scopes the optional analytics query; never pass the deploy
# token to runtime.
printf '%s' "$CLOUDFLARE_ACCOUNT_ID" | npx wrangler secret put CF_ANALYTICS_ACCOUNT_ID

# Explicit --var wins over APP_VERSION in wrangler.toml. This is the key guard
# that keeps routine CI deployments from announcing an unreleased app build.
npx wrangler deploy \
  --var "APP_VERSION:$PRODUCTION_APP_VERSION" \
  --var "GOOGLE_APPS_SCRIPT_DRIVE_URL:$GOOGLE_APPS_SCRIPT_DRIVE_URL" \
  --var "GOOGLE_APPS_SCRIPT_GMAIL_URL:$GOOGLE_APPS_SCRIPT_GMAIL_URL"

# Remove the legacy Mistral credential from the deployed Worker. The provider
# adapter and all runtime references have been removed from this release.
if npx wrangler secret list 2>/dev/null | grep -q 'MISTRAL_API_KEY'; then
  printf 'y\n' | npx wrangler secret delete MISTRAL_API_KEY
  echo "Removed legacy MISTRAL_API_KEY Worker secret."
fi

