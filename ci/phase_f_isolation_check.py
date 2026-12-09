from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
production_manifests = [
    ROOT / 'apps/student/pubspec.yaml',
    ROOT / 'apps/admin/pubspec.yaml',
]
candidate_packages = {
    'cached_network_image',
    'flutter_image_compress',
    'connectivity_plus',
    'pinput',
    'audio_waveforms',
    'lottie',
}
errors = []
for path in production_manifests:
    text = path.read_text(encoding='utf-8')
    for package in candidate_packages:
        if re.search(rf'^\s*{re.escape(package)}\s*:', text, re.MULTILINE):
            errors.append(f'{package} leaked into production manifest: {path.relative_to(ROOT)}')

lab_manifest = ROOT / 'experiments/phase-f/lab/pubspec.yaml'
lab_main = ROOT / 'experiments/phase-f/lab/lib/main.dart'
for path in (lab_manifest, lab_main, ROOT / 'experiments/phase-f/RESULTS.md', ROOT / 'docs/IMPROVEMENT-17-PHASE-F-RESULTS.md'):
    if not path.exists():
        errors.append(f'missing phase-F artifact: {path.relative_to(ROOT)}')
if lab_manifest.exists():
    lab_text = lab_manifest.read_text(encoding='utf-8')
    for package in candidate_packages:
        if not re.search(rf'^\s*{re.escape(package)}\s*:', lab_text, re.MULTILINE):
            errors.append(f'candidate is missing from isolated lab: {package}')

if errors:
    print('\n'.join(errors))
    sys.exit(1)

print('Phase F isolation check: PASS')
print('Production manifests: no candidate dependencies added')
print('Candidate package declarations: isolated under experiments/phase-f/lab')
