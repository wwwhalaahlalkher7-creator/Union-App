# GitHub → Cloudflare Worker secret synchronization

`ci/cloudflare-secrets.json` is the explicit allowlist of runtime secrets managed by GitHub Actions for the `leo-association-api` Worker.

Secret synchronization runs only as part of `ci/deploy_backend.sh`, after the Worker deploy has applied the reduced variable configuration. The separate scheduled/standalone GitHub Actions workflow has been removed.

## Normal operation

- A backend change pushed to `main` runs backend validation and then deploys the Worker, applies D1 migrations, and synchronizes the allowlisted runtime secrets.
- A pull request validates the backend and performs a Wrangler dry run; it does not deploy or synchronize secrets.
- After changing GitHub repository secrets without changing backend source, run `.github/workflows/ci.yml` manually and set `deploy_backend` to `true`. This uses the same deployment path and preserves the latest published app version. Leave the input `false` for validation-only runs.
- `Production App Release` remains a separate version-only operation: it does not run migrations or synchronize secrets.

## Managing the allowlist

- Add a runtime secret name to `managed_secrets`, create the matching GitHub Actions repository secret, and expose that one value in the `env` map of the backend deployment step in `.github/workflows/ci.yml`.
- Updating a GitHub secret value updates the corresponding Worker secret on the next backend deployment.
- Deleting a managed secret from GitHub repository Settings → Secrets and variables → Actions causes the matching Worker secret to be deleted on the next backend deployment.
- Removing a name from `managed_secrets` stops managing it; if it remains in GitHub, it is deliberately left untouched in Cloudflare.
- Only names in this manifest are synchronized. GitHub-only credentials such as `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`, `GH_SECRETS_READ_TOKEN`, Android signing keys, and FTP credentials are excluded. Nothing is copied from Cloudflare back to GitHub.

GitHub's Actions secrets API reveals secret names but never values. The deployment uses `GH_SECRETS_READ_TOKEN` only to list names; each approved value is injected explicitly through the deployment step's environment. The script fails closed if a listed GitHub secret value was not injected or if Cloudflare's secret inventory cannot be read.

Required permissions:

- `GH_SECRETS_READ_TOKEN`: fine-grained token restricted to this repository with Repository permissions → Secrets: Read-only. The built-in `GITHUB_TOKEN` cannot read the repository Actions secrets inventory endpoint.
- Cloudflare API token: permission to edit Worker scripts/secrets for the target account.

## Eino external services

The current allowlist includes optional Eino credentials such as `FREE_IMAGE_TO_TEXT_API_KEY` and `EXA_API_KEY`. If absent, the corresponding integration remains disabled and existing fallback behavior continues. Keys are injected only into the Worker deployment environment and are never sent to the Flutter app. Provider free quotas can change; do not enable paid upgrades or card-based services for this project.

## Workers Free variable quota

Cloudflare Workers Free allows at most 64 combined text variables and secrets per Worker. Keep optional integrations that are not configured out of `[vars]`. The deploy script applies the updated Worker configuration before uploading or deleting managed secrets, so removed text-variable slots are freed before secret reconciliation. Do not solve quota exhaustion by upgrading the plan or moving GitHub-only credentials into the Worker.
