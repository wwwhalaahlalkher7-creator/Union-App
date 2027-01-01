#!/usr/bin/env python3
"""Check CI/release workflow references stay aligned with the repository layout."""
from pathlib import Path
import json
import re
import tomllib

ROOT = Path(__file__).resolve().parents[1]
ci = (ROOT / '.github/workflows/ci.yml').read_text(encoding='utf-8')
release = (ROOT / '.github/workflows/release.yml').read_text(encoding='utf-8')
provider = (ROOT / 'ci/eino_provider_check.py').read_text(encoding='utf-8')
deploy_script_path = ROOT / 'ci/deploy_backend.sh'
deploy_script = deploy_script_path.read_text(encoding='utf-8') if deploy_script_path.exists() else ''

required = [
    ROOT / '.github/workflows/ci.yml',
    ROOT / '.github/workflows/release.yml',
]
for path in required:
    if not path.exists():
        raise SystemExit(f'Missing required workflow: {path}')

if '.github/workflows/deploy.yml' in provider or '.github/workflows/deploy.yml' in (ROOT / 'docs/DEPLOYMENT.md').read_text(encoding='utf-8'):
    raise SystemExit('Stale deploy.yml reference remains')

for action, version in {
    'actions/checkout': '@v7',
    'actions/setup-node': '@v7',
    'actions/setup-java': '@v6',
    'actions/upload-artifact': '@v7',
}.items():
    if f'{action}{version}' not in ci + release:
        raise SystemExit(f'Expected {action}{version} in CI/release workflows')

if 'actions/download-artifact@v8' not in release:
    raise SystemExit('Release workflow must use download-artifact@v8')

# Install the exact NDK before Gradle configures Android; retry corrupted SDK downloads.
ndk_installer = ROOT / 'ci/install_android_ndk.sh'
if not ndk_installer.exists():
    raise SystemExit('Shared Android NDK installer is missing')
for workflow_name, workflow_text in (('CI', ci), ('Production App Release', release)):
    install_marker = 'Install Android NDK with retry and integrity checks'
    install_position = workflow_text.find(install_marker)
    app_sdk_position = workflow_text.find('Enforce Android compile SDK 36 for the student app')
    plugin_sdk_position = workflow_text.find('Enforce compile SDK 36 for Flutter Android plugins')
    build_position = workflow_text.find('flutter build apk --release')
    if install_position < 0 or '../../ci/install_android_ndk.sh' not in workflow_text or build_position < 0 or install_position > build_position:
        raise SystemExit(f'{workflow_name} must install and verify the pinned Android NDK before building')
    if min(app_sdk_position, plugin_sdk_position) < 0 or not (install_position < app_sdk_position < plugin_sdk_position < build_position):
        raise SystemExit(f'{workflow_name} must enforce Android API 36 for the app and affected Flutter plugins before building')

# Profile edits use PATCH. Guard against accidentally routing PATCH through POST
# again, which makes the profile-update endpoint unreachable.
api_transport = (ROOT / 'apps/student/lib/core/network/api_transport.dart').read_text(encoding='utf-8')
if "'PATCH' => client.patch(uri" not in api_transport:
    raise SystemExit('ApiTransport must send profile updates with the PATCH HTTP verb')


# Routine CI deployments must keep the API's app-update manifest pinned to the
# latest fully published GitHub Release. Only Production App Release may advance it.
if 'gh api "repos/$GITHUB_REPOSITORY/releases/latest"' not in ci:
    raise SystemExit('CI must resolve APP_VERSION from the latest published GitHub Release')
if 'Latest published release $tag does not contain TRINEX.apk' not in ci:
    raise SystemExit('CI must refuse to announce a release without its official APK asset')
if 'PRODUCTION_APP_VERSION: ${{ steps.published_app.outputs.app_version }}' not in ci:
    raise SystemExit('CI must pass the published version to the backend deployment')
if 'bash ci/deploy_backend.sh' not in ci:
    raise SystemExit('CI must use the shared backend deployment script')
deploy_step = ci.split('      - name: Deploy backend on main (preserve published app version)', 1)[-1]
if 'GH_TOKEN: ${{ secrets.GH_SECRETS_READ_TOKEN }}' not in deploy_step:
    raise SystemExit('Backend deploy secret sync must use GH_SECRETS_READ_TOKEN')

# Runtime secret sync is part of the backend deployment only. There is no
# independent schedule or secret-only workflow. A manual CI dispatch may opt
# into the same backend deployment path when repository secrets are changed.
secret_manifest = ROOT / 'ci/cloudflare-secrets.json'
secret_sync = ROOT / 'ci/sync_cloudflare_secrets.sh'
if not secret_manifest.exists() or not secret_sync.exists():
    raise SystemExit('GitHub → Cloudflare managed-secret sync files are missing')
if (ROOT / '.github/workflows/sync-cloudflare-secrets.yml').exists():
    raise SystemExit('Independent/scheduled Cloudflare secret sync workflow must remain removed')
if (ROOT / '.github/dependabot.yml').exists():
    raise SystemExit('Dependabot version-update configuration must remain removed')
secret_sync_text = secret_sync.read_text(encoding='utf-8')
if 'repos/${GITHUB_REPOSITORY}/actions/secrets' not in secret_sync_text or 'managed_secrets' not in secret_sync_text:
    raise SystemExit('Secret sync must compare GitHub secret names against the explicit allowlist')
managed_secret_names = json.loads(secret_manifest.read_text(encoding='utf-8')).get('managed_secrets', [])
for secret_name in managed_secret_names:
    if f'{secret_name}: ${{{{ secrets.{secret_name} }}}}' not in ci:
        raise SystemExit(f'Managed secret {secret_name} is not explicitly passed to the backend deployment step')
if 'wrangler secret delete' not in secret_sync_text or 'wrangler secret put' not in secret_sync_text:
    raise SystemExit('Secret sync must support both upload and deletion')
if 'bash "$ROOT_DIR/ci/sync_cloudflare_secrets.sh"' not in deploy_script:
    raise SystemExit('Backend deployment must reconcile managed secrets')
if 'DEPLOY_BACKEND: ${{ inputs.deploy_backend }}' not in ci or 'DEPLOY_BACKEND:-false' not in ci:
    raise SystemExit('Manual CI dispatch must expose an explicit opt-in for backend deployment')
if 'backend_deploy=true' not in ci[ci.find('if [[ "$EVENT_NAME" == "workflow_dispatch" ]]'):ci.find('echo "backend_deploy=$backend_deploy"')]:
    raise SystemExit('Manual backend deployment input is not wired into the deploy gate')
worker_config = tomllib.loads((ROOT / 'services/api/wrangler.toml').read_text(encoding='utf-8'))
worker_vars = worker_config.get('vars', {})
if len(worker_vars) > 48:
    raise SystemExit(f'Worker text vars ({len(worker_vars)}) leave too little room under the Workers Free 64-variable limit')
worker_deploy_position = deploy_script.find('npx wrangler deploy')
worker_secret_sync_position = deploy_script.find('bash "$ROOT_DIR/ci/sync_cloudflare_secrets.sh"')
if min(worker_deploy_position, worker_secret_sync_position) < 0 or worker_deploy_position > worker_secret_sync_position:
    raise SystemExit('Backend deployment must apply the reduced Worker variable configuration before syncing secrets')
ci_resolve_position = ci.find('Resolve latest published app version')
ci_deploy_position = ci.find('Deploy backend on main (preserve published app version)')
ci_verify_position = ci.find('Verify production API and preserved app version')
if min(ci_resolve_position, ci_deploy_position, ci_verify_position) < 0 or not (ci_resolve_position < ci_deploy_position < ci_verify_position):
    raise SystemExit('CI must resolve the published app version before backend deployment and verify it afterward')
if 'ci/sync_release_metadata.py' in ci:
    raise SystemExit('CI must not synchronize candidate release metadata into the backend')
if '--var "APP_VERSION:$PRODUCTION_APP_VERSION"' not in deploy_script:
    raise SystemExit('Shared backend deployment must explicitly pin APP_VERSION')
version_check = (ROOT / 'ci/version_consistency_check.py').read_text(encoding='utf-8')
if 'Worker APP_VERSION does not exceed the app candidate' not in version_check:
    raise SystemExit('Version consistency check must permit an unpublished app candidate while keeping backend APP_VERSION valid')
if not deploy_script_path.exists():
    raise SystemExit('Shared backend deployment script is missing')

# Production release order: publish GitHub assets -> verify GitHub Release ->
# update only APP_VERSION on the Worker -> verify the version changed and all
# other public version/update metadata stayed the same. Website verification
# is intentionally absent because production release must not depend on it.
release_markers = [
    'Create or update GitHub Release',
    'Verify published GitHub Release',
    'Capture existing backend app-version metadata',
    'Update only APP_VERSION in production backend',
    'Verify production API version and unchanged backend metadata',
]
release_positions = [release.find(marker) for marker in release_markers]
if any(position < 0 for position in release_positions) or release_positions != sorted(release_positions):
    raise SystemExit('Production App Release must verify GitHub assets before updating only APP_VERSION.')
if 'Verify published release and website download' in release or 'SITE_URL' in release or 'download.html' in release:
    raise SystemExit('Production App Release must not verify or depend on the website.')
if 'is_prerelease' not in release or 'is_draft' not in release:
    raise SystemExit('Production App Release must reject drafts and prereleases before publishing appVersion.')
for asset in ('TRINEX.apk', 'TRINEX.zip', 'SHA256SUMS.txt'):
    if f'for asset in TRINEX.apk TRINEX.zip SHA256SUMS.txt' not in release or asset not in release:
        raise SystemExit(f'Production App Release must verify {asset}.')
metadata_sync = (ROOT / 'ci/sync_release_metadata.py').read_text(encoding='utf-8')
if 'APP_RELEASE_NOTES' in metadata_sync or 'APP_UPDATE_URL' in metadata_sync:
    raise SystemExit('Production release metadata helper must update APP_VERSION only.')
if 'APP_VERSION' not in metadata_sync:
    raise SystemExit('Production release metadata helper must update APP_VERSION.')
if 'npx wrangler versions upload' not in release or '--keep-vars' not in release or '--var "APP_VERSION:$EXPECTED_APP_VERSION"' not in release:
    raise SystemExit('Production release must upload a Worker version overriding only APP_VERSION while retaining other vars.')
if 'npx wrangler versions deploy' not in release:
    raise SystemExit('Production release must activate the uploaded APP_VERSION-only Worker version.')
for forbidden in ('bash ci/deploy_backend.sh', 'd1 migrations apply', 'wrangler secret put'):
    if forbidden in release:
        raise SystemExit(f'Production App Release must not run backend-wide operation: {forbidden}')
if 'ci/sync_release_metadata.py' not in release:
    raise SystemExit('Production release must synchronize its local APP_VERSION config before Worker upload.')
if 'APP_RELEASE_NOTES' in release or 'APP_UPDATE_URL' in release:
    raise SystemExit('Production App Release must not change release notes or update URL.')
if "without(before_version, 'appVersion')" not in release or "without(before_update, 'latestVersion')" not in release:
    raise SystemExit('Production App Release must verify all non-version API metadata stays unchanged.')
if 'PRODUCTION_APP_VERSION: ${{ needs.gate.outputs.version }}' in release:
    raise SystemExit('Production App Release must not use the full backend deployment script.')
if 'group: union-app-production-backend' not in ci or 'group: union-app-production-backend' not in release:
    raise SystemExit('CI and Production App Release must serialize production backend deployments to prevent version races.')

if 'SamKirkland/FTP-Deploy-Action@v4.4.0' not in ci:
    raise SystemExit('CI workflow must use FTP-Deploy-Action@v4.4.0 for website deployment')

if 'SamKirkland/FTP-Deploy-Action@v4.4.0' in release:
    raise SystemExit('Production app release must not deploy the website')

if 'flutter build appbundle' in release or 'app-release.aab' in release:
    raise SystemExit('Production app release must not build or publish an AAB')
if 'Build Signed Production APK & AAB' in release:
    raise SystemExit('Production release job must be APK-only')

if 'npx wrangler deploy' not in ci:
    raise SystemExit('CI workflow must contain the backend deployment path')

if 'bash ci/deploy_backend.sh' in release or 'npx wrangler deploy' in release:
    raise SystemExit('Production App Release must not run the full backend deployment path')
if 'npx wrangler versions upload' not in release or 'npx wrangler versions deploy' not in release:
    raise SystemExit('Production App Release must use a version-only Worker deployment')

if 'releases/latest/download/TRINEX.apk' not in (ROOT / 'web/portal/download.html').read_text(encoding='utf-8'):
    raise SystemExit('Download page must use the stable GitHub latest APK URL')

if 'downloads/release.json' in (ROOT / 'web/portal/download.html').read_text(encoding='utf-8'):
    raise SystemExit('Download page must not depend on website-side release.json')

if 'dangerous-clean-slate: true' in ci + release:
    raise SystemExit('Production website deployment must not use dangerous-clean-slate: true')

core = (ROOT / 'services/api/src/core.js').read_text(encoding='utf-8')
media = (ROOT / 'services/api/src/media.js').read_text(encoding='utf-8')
m = re.search(r'R2_MAX_UPLOAD_FILES_PER_REQUEST\s*=\s*(\d+)', core)
if not m or 'R2_MAX_UPLOAD_FILES_PER_REQUEST' not in media:
    raise SystemExit('R2 upload file-count guard must be centralized in core.js and consumed by media.js')

print('Workflow consistency check passed')
