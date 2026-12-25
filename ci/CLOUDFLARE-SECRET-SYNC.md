# GitHub → Cloudflare Worker secret synchronization

`ci/cloudflare-secrets.json` is the explicit allowlist of runtime secrets managed by GitHub Actions for the `leo-association-api` Worker.

- Add a runtime secret name to `managed_secrets`, add the matching GitHub Actions repository secret, and expose that one value in the `env` mappings in `.github/workflows/ci.yml` and `.github/workflows/sync-cloudflare-secrets.yml`.
- Updating the GitHub secret value updates the corresponding Cloudflare Worker secret on the next backend deployment.
- Deleting a managed secret from **GitHub repository Settings → Secrets and variables → Actions** causes the matching Cloudflare Worker secret to be deleted on the next backend deployment.
- Removing a name from `managed_secrets` also stops managing it; if it is still present in GitHub, it is left untouched in Cloudflare (the allowlist is the boundary of managed secrets).
- Only names in this manifest are synchronized. GitHub-only credentials such as `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`, Android signing keys, and FTP credentials are deliberately excluded. Nothing is copied from Cloudflare back to GitHub.

GitHub's Actions secrets API reveals secret names but never values. Therefore the workflow uses the API only to detect presence/deletion, while each approved value is injected explicitly through the workflow `env` block. The workflow fails closed if a listed secret exists in GitHub but its value was not injected, or if Cloudflare's secret inventory cannot be read.

Required token permissions:
- GitHub repository secret `GH_SECRETS_READ_TOKEN`: a fine-grained personal access token restricted to this repository with **Repository permissions → Secrets: Read-only**. The built-in `GITHUB_TOKEN` cannot read the repository Actions secrets inventory endpoint, even when `permissions.actions: read` is set. The token is used only to list secret names; GitHub never returns secret values through this API.
- Cloudflare API token: permission to edit Worker scripts/secrets for the target account.

The synchronization also runs every 15 minutes and can be started manually. It runs on `main` when the manifest or sync code changes, and is included in the existing backend deployment. It does not run during pull requests or the Production App Release version-only step. Secret changes made in GitHub Settings are therefore reconciled on the next scheduled run (normally within 15 minutes).


## Eino external services added

The current allowlist includes two optional Eino credentials:

- `FREE_IMAGE_TO_TEXT_API_KEY`: enables Free Image to Text as an OCR fallback for images, scanned PDFs, and DOCX files. Its published free tier is limited to 1,000 requests/month, up to 2 requests/second, and 10 MB per file. The adapter is server-side only; the provider states that uploaded files are deleted after reading. OCR uploads are classified as internal data and must not contain highly sensitive material. The adapter is not used for page-specific PDF extraction because the API does not document page-range OCR.
- `EXA_API_KEY`: enables Exa Search for opt-in public web research. Eino requests relevant highlights with search results, validates HTTPS source URLs, and falls back to its existing Wikipedia/Crossref sources if Exa is unavailable or returns no usable results. Only the explicit research query is sent; conversation context is not included in the Exa request. Keep research queries free of student identifiers or private information.

Create both as GitHub repository Actions secrets. Also create `GH_SECRETS_READ_TOKEN` as described above; it must not be added to the managed-secret allowlist. If either provider key is absent, its integration remains disabled and existing fallback behavior continues. The keys are injected only into the Worker deployment/sync environment and are never sent to the Flutter app. The Free Image to Text free quota and Exa credit allowance are provider-controlled and may change; no paid upgrade or card should be enabled for this project.

## Workers Free variable quota

Cloudflare Workers Free allows at most 64 combined text variables and secrets per Worker. Keep optional integrations that are not configured out of `[vars]` instead of declaring empty strings. The deploy script applies the updated Worker configuration before uploading or deleting managed secrets, so removed text-variable slots are freed before secret reconciliation. The current `wrangler.toml` declares 42 text variables; the two deployment-time URL overrides add at most two more, leaving headroom for runtime secrets. Do not solve quota exhaustion by upgrading the plan or by moving GitHub-only credentials into the Worker.
