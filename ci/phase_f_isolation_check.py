#!/usr/bin/env python3
"""Check that Phase-F package decisions match current production usage.

The original experiment report captured the pre-adoption state. Since then,
several candidates were intentionally adopted by specific production features;
this check protects that scoped adoption while keeping unnecessary candidates
out of production.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
student_manifest = ROOT / 'apps/student/pubspec.yaml'
admin_manifest = ROOT / 'apps/admin/pubspec.yaml'
lab_manifest = ROOT / 'experiments/phase-f/lab/pubspec.yaml'

# Package -> app manifest -> source file that consumes it.
adopted = {
    'cached_network_image': {
        admin_manifest: ROOT / 'apps/admin/lib/src/shared/admin_network_image.dart',
    },
    'flutter_image_compress': {
        student_manifest: ROOT / 'apps/student/lib/features/student/profile_avatar_crop_dialog.dart',
        admin_manifest: ROOT / 'apps/admin/lib/src/utils/content_image_compression.dart',
    },
    'audio_waveforms': {
        student_manifest: ROOT / 'apps/student/lib/features/eino/eino_screen.dart',
    },
    'lottie': {
        student_manifest: ROOT / 'apps/student/lib/features/xp/xp_screen.dart',
    },
}
not_adopted = {'connectivity_plus', 'pinput'}
all_candidates = set(adopted) | not_adopted
errors = []

for package, consumers in adopted.items():
    for manifest, source in consumers.items():
        manifest_text = manifest.read_text(encoding='utf-8')
        source_text = source.read_text(encoding='utf-8')
        if not re.search(rf'^\s*{re.escape(package)}\s*:', manifest_text, re.MULTILINE):
            errors.append(f'{package} is required by {source.relative_to(ROOT)} but missing from {manifest.relative_to(ROOT)}')
        if f"package:{package}/" not in source_text:
            errors.append(f'{package} is declared but not directly consumed by {source.relative_to(ROOT)}')

for manifest in (student_manifest, admin_manifest):
    manifest_text = manifest.read_text(encoding='utf-8')
    for package in not_adopted:
        if re.search(rf'^\s*{re.escape(package)}\s*:', manifest_text, re.MULTILINE):
            errors.append(f'{package} is not approved for production but appears in {manifest.relative_to(ROOT)}')

# Student AppNetworkImage deliberately uses Flutter's decoded in-memory cache;
# persistent disk caching is scoped to the admin app only.
student_network_image = (ROOT / 'apps/student/lib/shared/widgets/app_network_image.dart').read_text(encoding='utf-8')
if 'Image.network(' not in student_network_image or 'cached_network_image' in student_network_image:
    errors.append('Student AppNetworkImage must retain its in-memory Image.network implementation')
if re.search(r'^\s*cached_network_image\s*:', student_manifest.read_text(encoding='utf-8'), re.MULTILINE):
    errors.append('Student app must not add disk-cached network images as a direct dependency')

for path in (
    lab_manifest,
    ROOT / 'experiments/phase-f/lab/lib/main.dart',
    ROOT / 'experiments/phase-f/RESULTS.md',
):
    if not path.exists():
        errors.append(f'missing Phase-F experiment artifact: {path.relative_to(ROOT)}')

if lab_manifest.exists():
    lab_text = lab_manifest.read_text(encoding='utf-8')
    for package in all_candidates:
        if not re.search(rf'^\s*{re.escape(package)}\s*:', lab_text, re.MULTILINE):
            errors.append(f'Phase-F lab no longer declares candidate package: {package}')

if errors:
    print('\n'.join(errors))
    sys.exit(1)

print('Phase-F dependency adoption check passed.')
print('Production: scoped packages are declared and consumed; non-adopted candidates stay excluded.')
print('Experiment lab: all candidate packages remain available for comparison.')
