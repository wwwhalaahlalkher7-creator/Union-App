#!/usr/bin/env python3
"""Contract checks for the fixed student-app launcher icon and media image fit."""
from pathlib import Path
import re
import struct
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
STUDENT = ROOT / 'apps/student'
RES = STUDENT / 'android/app/src/main/res'
MANIFEST = STUDENT / 'android/app/src/main/AndroidManifest.xml'
APP = STUDENT / 'lib/app/app.dart'
MEDIA_CARD = STUDENT / 'lib/features/news/media_card.dart'
DETAIL_WIDGETS = STUDENT / 'lib/features/news/content_detail_widgets.dart'
PUBSPEC = (STUDENT / 'pubspec.yaml').read_text(encoding='utf-8')
CONFIG_PATH = STUDENT / 'launcher_icons.yaml'
CONFIG = CONFIG_PATH.read_text(encoding='utf-8')
APP_TEXT = APP.read_text(encoding='utf-8')
MEDIA_CARD_TEXT = MEDIA_CARD.read_text(encoding='utf-8')
DETAIL_WIDGETS_TEXT = DETAIL_WIDGETS.read_text(encoding='utf-8')
ANDROID_NS = '{http://schemas.android.com/apk/res/android}'

errors = []


def require(condition: bool, message: str) -> None:
    if not condition:
        errors.append(message)


def png_info(path: Path):
    data = path.read_bytes()
    if len(data) < 29 or data[:8] != b'\x89PNG\r\n\x1a\n' or data[12:16] != b'IHDR':
        return None
    width, height, bit_depth, color_type, _compression, _filter, _interlace = struct.unpack('>IIBBBBB', data[16:29])
    return width, height, bit_depth, color_type


require('image_path: assets/icons/trinex_icon.png' in CONFIG,
        'launcher config must use the complete 1024px TRINEX master icon')
require('adaptive_icon_background:' in CONFIG and
        'adaptive_icon_foreground: tool/icon_sources/trinex_adaptive_foreground.png' in CONFIG,
        'launcher config must build the fixed adaptive icon')
require('adaptive_icon_monochrome: tool/icon_sources/trinex_adaptive_monochrome.png' in CONFIG,
        'launcher config must keep the complete themed monochrome icon')
require('dynamic_app_icon_flutter_plus:' not in PUBSPEC,
        'dynamic app icon dependency must be removed')
base = STUDENT / 'assets/icons/trinex_icon.png'
base_info = png_info(base)
require(base_info is not None and base_info[:2] == (1024, 1024),
        'static launcher source must be a 1024x1024 PNG')

for name in ('trinex_adaptive_foreground.png', 'trinex_adaptive_monochrome.png'):
    path = STUDENT / 'tool/icon_sources' / name
    require(path.exists(), f'missing fixed adaptive artwork: {path.relative_to(ROOT)}')
    if path.exists():
        info = png_info(path)
        require(info is not None and info[:2] == (1024, 1024) and info[3] == 6,
                f'{name} must be a 1024x1024 RGBA PNG')

manifest = ET.parse(MANIFEST).getroot()
application = manifest.find('application')
require(application is not None, 'Android application node is missing')
if application is not None:
    require(application.get(ANDROID_NS + 'icon') == '@mipmap/ic_launcher',
            'application must use the one fixed launcher icon')
    aliases = application.findall('activity-alias')
    require(not aliases, 'seasonal/dynamic activity aliases must be removed')
    activities = {
        activity.get(ANDROID_NS + 'name'): activity
        for activity in application.findall('activity')
    }
    main = activities.get('.MainActivity')
    require(main is not None, 'MainActivity must remain registered')
    launcher_activities = []
    for name, activity in activities.items():
        if any(
            any(action.get(ANDROID_NS + 'name') == 'android.intent.action.MAIN' for action in f.findall('action'))
            and any(category.get(ANDROID_NS + 'name') == 'android.intent.category.LAUNCHER' for category in f.findall('category'))
            for f in activity.findall('intent-filter')
        ):
            launcher_activities.append(name)
    require(launcher_activities == ['.MainActivity'],
            'MainActivity must be the single and only launcher activity')
    if main is not None:
        filters = main.findall('intent-filter')
        require(any(
            any(action.get(ANDROID_NS + 'name') == 'android.intent.action.VIEW' for action in f.findall('action'))
            for f in filters
        ), 'MainActivity deep-link handling must remain attached')

launcher_xml = RES / 'mipmap-anydpi-v26/ic_launcher.xml'
require(launcher_xml.exists(), 'fixed adaptive icon resource is missing')
if launcher_xml.exists():
    parsed = ET.parse(launcher_xml).getroot()
    require(parsed.tag == 'adaptive-icon', 'fixed launcher resource must use adaptive-icon XML')
    require(parsed.find('foreground') is not None, 'fixed adaptive foreground is missing')
    require(parsed.find('monochrome') is not None, 'Android themed monochrome layer is missing')

for old_resource in (
    'ic_launcher_independence.xml', 'ic_launcher_ramadan.xml',
    'ic_launcher_eid_fitr.xml', 'ic_launcher_eid_adha.xml',
):
    require(not (RES / 'mipmap-anydpi-v26' / old_resource).exists(),
            f'obsolete automatic icon resource remains: {old_resource}')

require('SeasonalAppIconService' not in APP_TEXT and 'dynamic_app_icon' not in APP_TEXT,
        'app startup/lifecycle must not trigger automatic launcher icon changes')
require(not (STUDENT / 'lib/core/app_icons/seasonal_app_icon_service.dart').exists(),
        'date-driven launcher icon service must be removed')
require(not (STUDENT / 'test/seasonal_app_icon_service_test.dart').exists(),
        'tests for removed seasonal switching must be removed')

# Detail pages display every image uncropped; the public media cards retain their existing crop.
require('fit: BoxFit.contain' in DETAIL_WIDGETS_TEXT,
        'news/activity detail hero must use contain so the full image is visible')
require(DETAIL_WIDGETS_TEXT.count('fit: BoxFit.contain') >= 2,
        'detail gallery images must also remain fully visible')
require('fit: BoxFit.cover' in MEDIA_CARD_TEXT,
        'general media cards must retain their existing cover crop')

if errors:
    print('\n'.join(f'FAIL: {error}' for error in errors))
    raise SystemExit(1)

print('STUDENT APP ICON & MEDIA CHECK PASSED: fixed complete TRINEX icon, no automatic switching, full detail images, unchanged general cards.')
