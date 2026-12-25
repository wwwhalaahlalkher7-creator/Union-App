#!/usr/bin/env bash
set -euo pipefail

# Synchronize only explicitly managed runtime secrets from GitHub Actions
# repository secrets to this Worker. GitHub's API exposes secret NAMES only;
# values are injected individually by the workflow environment.
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR/services/api"

: "${CLOUDFLARE_API_TOKEN:?Missing CLOUDFLARE_API_TOKEN}"
: "${CLOUDFLARE_ACCOUNT_ID:?Missing CLOUDFLARE_ACCOUNT_ID}"
: "${GH_TOKEN:?Missing GH_TOKEN (set GH_SECRETS_READ_TOKEN with repository Secrets: read permission)}"
: "${GITHUB_REPOSITORY:?Missing GITHUB_REPOSITORY}"

MANIFEST="$ROOT_DIR/ci/cloudflare-secrets.json"
[[ -f "$MANIFEST" ]] || { echo "Missing managed-secret manifest: $MANIFEST" >&2; exit 1; }

# Validate manifest and extract the allowlist. Never enumerate or copy all
# GitHub secrets: only names in this committed allowlist can reach Cloudflare.
mapfile -t MANAGED_SECRETS < <(python3 - "$MANIFEST" <<'PYCODE'
import json, re, sys
with open(sys.argv[1], encoding='utf-8') as f:
    data = json.load(f)
if data.get('worker') != 'leo-association-api':
    raise SystemExit('Unexpected Worker name in Cloudflare secret manifest')
names = data.get('managed_secrets')
if not isinstance(names, list) or len(names) != len(set(names)):
    raise SystemExit('managed_secrets must be a unique JSON array')
for name in names:
    if not isinstance(name, str) or not re.fullmatch(r'[A-Z][A-Z0-9_]{1,99}', name):
        raise SystemExit(f'Invalid managed secret name: {name!r}')
for name in names:
    print(name)
PYCODE
)

# GitHub does not expose secret values through its API, but does expose names.
# This lets us detect a secret deleted in Settings -> Secrets and variables -> Actions.
GH_SECRET_NAMES="$(gh api --paginate "repos/${GITHUB_REPOSITORY}/actions/secrets" --jq '.secrets[].name')"

# Obtain the current Cloudflare secret names once. If listing fails, fail closed
# rather than accidentally deleting or overwriting anything.
CF_SECRET_LIST="$(npx wrangler secret list 2>/dev/null)" || {
  echo 'Could not list Cloudflare Worker secrets; refusing to synchronize.' >&2
  exit 1
}

has_cf_secret() {
  local name="$1"
  SECRET_LIST="$CF_SECRET_LIST" SECRET_NAME="$name" python3 - <<'PYCODE'
import json, os, sys
try:
    rows = json.loads(os.environ['SECRET_LIST'])
except Exception:
    # Wrangler output format may include a human-readable wrapper; use a strict
    # quoted-name match as a conservative fallback.
    import re
    found = re.search(r'"name"\s*:\s*"' + re.escape(os.environ['SECRET_NAME']) + r'"', os.environ['SECRET_LIST'])
    raise SystemExit(0 if found else 1)
name = os.environ['SECRET_NAME']
raise SystemExit(0 if any(isinstance(row, dict) and row.get('name') == name for row in rows) else 1)
PYCODE
}

for name in "${MANAGED_SECRETS[@]}"; do
  if grep -Fxq "$name" <<< "$GH_SECRET_NAMES"; then
    value="${!name:-}"
    if [[ -z "$value" ]]; then
      echo "GitHub reports $name exists, but its Actions value was not injected. Refusing to overwrite Cloudflare with an empty value." >&2
      exit 1
    fi
    printf '%s' "$value" | npx wrangler secret put "$name" >/dev/null
    echo "Synchronized managed secret: $name"
  else
    if has_cf_secret "$name"; then
      printf 'y\n' | npx wrangler secret delete "$name" >/dev/null
      echo "Deleted Cloudflare secret removed from GitHub: $name"
    else
      echo "Secret absent from GitHub and Cloudflare: $name (no action)"
    fi
  fi
done
