#!/usr/bin/env python3
"""Contract checks for generated launcher icons and seasonal Android aliases."""
from pathlib import Path
import re
import struct
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
STUDENT = ROOT / 'apps/student'
RES = STUDENT / 'android/app/src/main/res'
MANIFEST = STUDENT / 'android/app/src/main/AndroidManifest.xml'
DEBUG_MANIFEST = STUDENT / 'android/app/src/debug/AndroidManifest.xml'
SERVICE = STUDENT / 'lib/core/app_icons/seasonal_app_icon_service.dart'
APP = STUDENT / 'lib/app/app.dart'
PUBSPEC = (STUDENT / 'pubspec.yaml').read_text(encoding='utf-8')
GRADLE = (STUDENT / 'android/app/build.gradle').read_text(encoding='utf-8')
CONFIG_PATH = STUDENT / 'launcher_icons.yaml'
CONFIG = CONFIG_PATH.read_text(encoding='utf-8') if CONFIG_PATH.exists() else ''
SERVICE_TEXT = SERVICE.read_text(encoding='utf-8')
APP_TEXT = APP.read_text(encoding='utf-8')
ANDROID_NS = '{http://schemas.android.com/apk/res/android}'

errors = []

def require(condition: bool, message: str) -> None:
    if not condition:
        errors.append(message)

require(bool(re.search(r'^\s+dynamic_app_icon_flutter_plus:\s*2\.2\.1\s*$', PUBSPEC, re.M)),
        'dynamic_app_icon_flutter_plus must be pinned to 2.2.1')
require(bool(re.search(r'^\s+launcher_icons:\s*0\.16\.1\s*$', PUBSPEC, re.M)),
        'launcher_icons must be pinned to 0.16.1')
require('Math.max(flutter.minSdkVersion, 24)' in GRADLE,
        'Android minSdk must meet dynamic_app_icon_flutter_plus API 24 requirement')
require('image_path: assets/icons/trinex_icon.png' in CONFIG,
        'launcher_icons must use the 1024px PNG source')
require('adaptive_icon_foreground:' in CONFIG and 'adaptive_icon_monochrome:' in CONFIG,
        'launcher_icons config must create adaptive foreground and monochrome layers')

def png_info(path: Path):
    data = path.read_bytes()
    if len(data) < 29 or data[:8] != b'\x89PNG\r\n\x1a\n' or data[12:16] != b'IHDR':
        return None
    width, height, bit_depth, color_type, _compression, _filter, _interlace = struct.unpack('>IIBBBBB', data[16:29])
    return width, height, bit_depth, color_type

base_info = png_info(STUDENT / 'assets/icons/trinex_icon.png')
require(base_info is not None and base_info[:2] == (1024, 1024),
        'default launcher source must be a 1024x1024 PNG')
for name in ('trinex_adaptive_foreground.png', 'trinex_adaptive_monochrome.png'):
    p = STUDENT / 'tool/icon_sources' / name
    require(p.exists(), f'missing adaptive source: {p.relative_to(ROOT)}')
    if p.exists():
        info = png_info(p)
        require(info is not None and info[:2] == (1024, 1024) and info[3] == 6,
                f'{name} must be a 1024x1024 RGBA PNG')

for occasion in ('independence', 'ramadan', 'eid_fitr', 'eid_adha'):
    source = STUDENT / 'tool/icon_sources/seasonal' / f'{occasion}.png'
    require(source.exists(), f'missing 1024px seasonal master: {source.relative_to(ROOT)}')
    if source.exists():
        info = png_info(source)
        require(info is not None and info[:2] == (1024, 1024) and info[3] == 6,
                f'{source.name} must be a 1024x1024 transparent PNG')
require((STUDENT / 'tool/generate_seasonal_launcher_icons.dart').exists(),
        'Dart seasonal density icon generator is missing')
require((STUDENT / 'tool/prepare_launcher_icons.sh').exists(),
        'launcher icon preparation entry point is missing')
for occasion in ('independence', 'ramadan', 'eid_fitr', 'eid_adha'):
    require(not (STUDENT / 'tool/icon_sources/seasonal' / f'{occasion}_foreground.png').exists(),
            f'{occasion} must reuse the shared adaptive foreground instead of storing a duplicate')

manifest = ET.parse(MANIFEST).getroot()
application = manifest.find('application')
require(application is not None, 'Android application node is missing')
if application is not None:
    activities = {a.get(ANDROID_NS + 'name'): a for a in application.findall('activity')}
    main = activities.get('.MainActivity')
    require(main is not None, 'MainActivity must remain registered')
    if main is not None:
        main_has_launcher = any(
            any(x.get(ANDROID_NS + 'name') == 'android.intent.action.MAIN' for x in f.findall('action'))
            and any(x.get(ANDROID_NS + 'name') == 'android.intent.category.LAUNCHER' for x in f.findall('category'))
            for f in main.findall('intent-filter')
        )
        require(not main_has_launcher, 'release MainActivity must not own the launcher entry')
        require(any(
            any(x.get(ANDROID_NS + 'name') == 'android.intent.action.VIEW' for x in f.findall('action'))
            for f in main.findall('intent-filter')
        ), 'MainActivity deep-link handling must remain attached to MainActivity')

    aliases = {
        a.get(ANDROID_NS + 'name', '').rsplit('.', 1)[-1]: a
        for a in application.findall('activity-alias')
    }
    required_aliases = {'default', 'independence', 'ramadan', 'eid_fitr', 'eid_adha'}
    require(required_aliases.issubset(aliases),
            f'launcher aliases missing: {sorted(required_aliases - set(aliases))}')
    if 'default' in aliases:
        require(aliases['default'].get(ANDROID_NS + 'enabled') == 'true',
                'default alias must be enabled for release installs')
    for name in required_aliases - {'default'}:
        if name in aliases:
            require(aliases[name].get(ANDROID_NS + 'enabled') == 'false',
                    f'{name} alias must be disabled until selected')

for name in ('ic_launcher', 'ic_launcher_independence', 'ic_launcher_ramadan',
             'ic_launcher_eid_fitr', 'ic_launcher_eid_adha'):
    xml = RES / 'mipmap-anydpi-v26' / f'{name}.xml'
    require(xml.exists(), f'missing adaptive icon resource {xml.relative_to(ROOT)}')
    if xml.exists():
        parsed = ET.parse(xml).getroot()
        require(parsed.tag == 'adaptive-icon', f'{name} must use adaptive-icon XML')
        require(parsed.find('foreground') is not None, f'{name} adaptive foreground missing')
        mono = parsed.find('monochrome')
        require(mono is not None, f'{name} monochrome layer missing')
        if name != 'ic_launcher.xml' and mono is not None:
            require(mono.get(ANDROID_NS + 'drawable') == '@drawable/ic_launcher_monochrome',
                    f'{name} must reuse the common themed monochrome icon')

# Density PNGs are build outputs. Ensure no generated raster variants are committed.
for density in ('mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi'):
    require(not any((RES / f'mipmap-{density}').glob('ic_launcher*.png')),
            f'generated mipmap PNGs must not be committed ({density})')
    require(not any((RES / f'drawable-{density}').glob('ic_launcher*.png')),
            f'generated adaptive PNGs must not be committed ({density})')

require('kDebugMode' in SERVICE_TEXT,
        'debug manifest launcher shim must not create an additional seasonal launcher entry')
require('deferUntilBackground: true' in SERVICE_TEXT,
        'seasonal icon changes must be deferred until background')
require('applyPendingIcon()' in SERVICE_TEXT and 'AppLifecycleState.paused' in APP_TEXT,
        'pending icon change must be flushed on paused lifecycle state')
require('SeasonalAppIconService.refreshForCurrentDate()' in APP_TEXT,
        'seasonal icon selection must run on startup/resume')
for token in ("return 'independence'", "return 'ramadan'", "return 'eid_fitr'", "return 'eid_adha'"):
    require(token in SERVICE_TEXT, f'seasonal resolver missing {token}')
require('academic_year' not in SERVICE_TEXT and 'start_of_term' not in SERVICE_TEXT,
        'academic-year/start-of-term seasonal icon must not be implemented')
require((STUDENT / 'test/seasonal_app_icon_service_test.dart').exists(),
        'seasonal icon resolver regression tests are missing')

# Keep the debug-only Flutter tooling launcher shim while default release alias is disabled there.
if DEBUG_MANIFEST.exists():
    debug = ET.parse(DEBUG_MANIFEST).getroot()
    debug_app = debug.find('application')
    debug_main = None if debug_app is None else next(
        (a for a in debug_app.findall('activity') if a.get(ANDROID_NS + 'name') == '.MainActivity'), None
    )
    require(debug_main is not None, 'debug manifest must restore MainActivity')
    if debug_main is not None:
        require(any(
            any(x.get(ANDROID_NS + 'name') == 'android.intent.action.MAIN' for x in f.findall('action'))
            and any(x.get(ANDROID_NS + 'name') == 'android.intent.category.LAUNCHER' for x in f.findall('category'))
            for f in debug_main.findall('intent-filter')
        ), 'debug manifest must provide MainActivity launcher filter for flutter run/attach')
else:
    require(False, 'debug manifest overlay is required for Flutter tooling')

if errors:
    print('\n'.join(f'FAIL: {error}' for error in errors))
    raise SystemExit(1)

print('SEASONAL APP ICON CHECK PASSED: 1024px master, adaptive/monochrome resources, 4 occasions, lifecycle-safe switching, and debug launcher.')
