#!/usr/bin/env python3
"""Guard the four-package integration contract without requiring Flutter SDK."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

def read(path: str) -> str:
    target = ROOT / path
    if not target.is_file():
        raise SystemExit(f"Missing required file: {path}")
    return target.read_text(encoding="utf-8")

student_pubspec = read("apps/student/pubspec.yaml")
student_lock = read("apps/student/pubspec.lock")
admin_pubspec = read("apps/admin/pubspec.yaml")
eino = read("apps/student/lib/features/eino/eino_screen.dart")
student_images = read("apps/student/lib/shared/widgets/app_network_image.dart")
admin_images = read("apps/admin/lib/src/shared/admin_network_image.dart")
admin_compression = read("apps/admin/lib/src/utils/content_image_compression.dart")
admin_content = read("apps/admin/lib/src/features/content/content_page.dart")
xp = read("apps/student/lib/features/xp/xp_screen.dart")
student_ci = read(".github/workflows/ci.yml")

checks = {
    # Student images intentionally use Image.network and Flutter's decoded in-memory ImageCache.
    # Disk-backed cache packages are deliberately absent from the student app.
    "student network images use memory-only caching": "Image.network(" in student_images and "CachedNetworkImage" not in student_images and "CacheManager" not in student_images,
    "student has no persistent image-cache dependencies": all(package not in student_pubspec and package not in student_lock for package in ("cached_network_image", "flutter_cache_manager")),
    # The admin app still needs bounded disk-backed previews for its content workflow.
    "admin cached_network_image": "cached_network_image: ^4.1.1" in admin_pubspec,
    "admin bounded cache manager": "maxNrOfCacheObjects: maxCacheObjects" in admin_images,
    "Android image compression dependency": "flutter_image_compress: ^2.5.1" in admin_pubspec,
    "Android native image compression": "FlutterImageCompress.compressWithList" in admin_compression,
    "Windows Dart image fallback": "defaultTargetPlatform == TargetPlatform.android" in admin_compression and "compute<Uint8List, Uint8List?>" in admin_compression,
    "admin previews use cached images": "AdminNetworkImage(" in admin_content,
    "audio_waveforms dependency": "audio_waveforms: ^3.0.0" in student_pubspec,
    "record dependency removed": "record:" not in student_pubspec and "package:record/" not in eino,
    "Eino RecorderController and waveform": "RecorderController()" in eino and "AudioWaveforms(" in eino,
    "Lottie dependency": "lottie: ^3.8.2" in student_pubspec,
    "XP Lottie animation": "Lottie.asset(" in xp,
    "XP animation asset declared": "- assets/animations/" in student_pubspec and (ROOT / "apps/student/assets/animations/xp_star.json").is_file(),
    "PR debug APK build": "flutter build apk --debug" in student_ci and "github.event_name == 'pull_request'" in student_ci,
}

for name, passed in checks.items():
    print(f"{'PASS' if passed else 'FAIL'}: {name}")

failed = [name for name, passed in checks.items() if not passed]
if failed:
    raise SystemExit(f"{len(failed)} package integration check(s) failed.")
print(f"All {len(checks)} package integration checks passed.")
