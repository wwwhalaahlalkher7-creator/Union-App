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

for pair in \
  FREE_AI_API_KEY \
  MISTRAL_API_KEY \
  GROQ_API_KEY \
  FREE_AI_BASE_URL \
  EINO_EMBEDDING_API_KEY \
  GOOGLE_APPS_SCRIPT_DRIVE_TOKEN \
  GOOGLE_APPS_SCRIPT_GMAIL_TOKEN \
  STAFF_BOOTSTRAP_TOKEN \
  CF_ANALYTICS_API_TOKEN; do
  value="${!pair:-}"
  if [[ -n "$value" ]]; then
    printf '%s' "$value" | npx wrangler secret put "$pair"
  fi
done

# Account ID only scopes the optional analytics query; never pass the deploy
# token to runtime.
printf '%s' "$CLOUDFLARE_ACCOUNT_ID" | npx wrangler secret put CF_ANALYTICS_ACCOUNT_ID

# Explicit --var wins over APP_VERSION in wrangler.toml. This is the key guard
# that keeps routine CI deployments from announcing an unreleased app build.
npx wrangler deploy \
  --var "APP_VERSION:$PRODUCTION_APP_VERSION" \
  --var "GOOGLE_APPS_SCRIPT_DRIVE_URL:$GOOGLE_APPS_SCRIPT_DRIVE_URL" \
  --var "GOOGLE_APPS_SCRIPT_GMAIL_URL:$GOOGLE_APPS_SCRIPT_GMAIL_URL"
