#!/usr/bin/env python3
"""Check CI/release workflow references stay aligned with the repository layout."""
from pathlib import Path
import re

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

# Production release order: publish assets -> prove the live site serves the
# exact APK -> synchronize metadata -> deploy backend -> verify API version.
release_markers = [
    'Create or update GitHub Release',
    'Verify published release and website download',
    'Synchronize backend metadata for the approved release',
    'Deploy backend and publish the approved app version',
    'Verify production API announces the released version',
]
release_positions = [release.find(marker) for marker in release_markers]
if any(position < 0 for position in release_positions) or release_positions != sorted(release_positions):
    raise SystemExit('Production App Release must verify the published site APK before updating the backend version')
if 'releases/latest/download/TRINEX.apk' not in release:
    raise SystemExit('Production App Release must verify the website stable APK download URL')
if 'is_prerelease' not in release:
    raise SystemExit('Production App Release must reject prereleases before publishing appVersion')
metadata_sync_position = release.find('ci/sync_release_metadata.py')
website_verification_position = release.find('Verify published release and website download')
if metadata_sync_position < 0 or metadata_sync_position < website_verification_position:
    raise SystemExit('Release metadata must not be synchronized before the live APK download is verified')
if 'PRODUCTION_APP_VERSION: ${{ needs.gate.outputs.version }}' not in release:
    raise SystemExit('Production App Release must deploy the exact approved app version')
if 'group: union-app-production-backend' not in ci or 'group: union-app-production-backend' not in release:
    raise SystemExit('CI and Production App Release must serialize production backend deployments to prevent version races')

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

if 'bash ci/deploy_backend.sh' not in release:
    raise SystemExit('Production App Release must deploy the backend after website verification')
if 'npx wrangler deploy' in release:
    raise SystemExit('Backend deployment must use the shared ci/deploy_backend.sh script')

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
