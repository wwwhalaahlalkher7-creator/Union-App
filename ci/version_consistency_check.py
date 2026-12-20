#!/usr/bin/env python3
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
version = (root / 'apps/student/VERSION').read_text(encoding='utf-8').splitlines()[0].strip()
name, build = version.split('+', 1)
app_version = (root / 'apps/student/lib/core/app_version.dart').read_text(encoding='utf-8')
pubspec = (root / 'apps/student/pubspec.yaml').read_text(encoding='utf-8')
readme = (root / 'README.md').read_text(encoding='utf-8')
env_example = (root / '.env.example').read_text(encoding='utf-8')
worker = (root / 'services/api/wrangler.toml').read_text(encoding='utf-8')

# The app VERSION may be a candidate while backend APP_VERSION must remain the
# last published release. Keep the backend default semver-valid and no newer
# than the app candidate; the two are advanced together only by Production App Release.
worker_match = re.search(r'^APP_VERSION\s*=\s*"(\d+\.\d+\.\d+)"$', worker, re.M)
worker_version = worker_match.group(1) if worker_match else ''
worker_parts = tuple(map(int, worker_version.split('.'))) if worker_version else ()
candidate_parts = tuple(map(int, name.split('.')))
env_match = re.search(r'^APP_VERSION=(\d+\.\d+\.\d+)$', env_example, re.M)
env_version = env_match.group(1) if env_match else ''

checks = {
    'AppVersion matches canonical VERSION': f"static const name = '{name}';" in app_version and f'static const build = {build};' in app_version,
    'pubspec matches canonical VERSION': re.search(r'^version:\s*' + re.escape(version) + r'\s*$', pubspec, re.M) is not None,
    'README references canonical VERSION': f'`{version}`' in readme,
    'Worker APP_VERSION is a valid production semver': bool(worker_match),
    'Worker APP_VERSION does not exceed the app candidate': bool(worker_parts) and worker_parts <= candidate_parts,
    'environment example APP_VERSION matches Worker production default': bool(env_match) and env_version == worker_version,
}
for label, passed in checks.items():
    print(('PASS' if passed else 'FAIL') + ' ' + label)
if not all(checks.values()):
    raise SystemExit('Version consistency check failed.')
print('VERSION CONSISTENCY CHECK PASSED')
