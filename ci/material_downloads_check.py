from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
errors = []

store = (ROOT / 'apps/student/lib/data/repositories/downloaded_materials_store.dart').read_text(encoding='utf-8')
screen = (ROOT / 'apps/student/lib/features/materials/materials_screen.dart').read_text(encoding='utf-8')
downloads = (ROOT / 'apps/student/lib/features/materials/downloads_screen.dart').read_text(encoding='utf-8')
background = (ROOT / 'apps/student/lib/data/repositories/material_background_download_service.dart').read_text(encoding='utf-8')
app = (ROOT / 'apps/student/lib/app/app.dart').read_text(encoding='utf-8')
router = (ROOT / 'apps/student/lib/app/router.dart').read_text(encoding='utf-8')
pubspec = (ROOT / 'apps/student/pubspec.yaml').read_text(encoding='utf-8')
settings = (ROOT / 'apps/student/lib/features/settings/settings_screen.dart').read_text(encoding='utf-8')
model = (ROOT / 'apps/student/lib/data/models/material_item.dart').read_text(encoding='utf-8')
api = (ROOT / 'services/api/src/academic.js').read_text(encoding='utf-8')
activity = (ROOT / 'apps/student/android/app/src/main/kotlin/com/leoassociation/app/MainActivity.kt').read_text(encoding='utf-8')
api_entry = (ROOT / 'services/api/src/index.js').read_text(encoding='utf-8')
manifest = (ROOT / 'apps/student/android/app/src/main/AndroidManifest.xml').read_text(encoding='utf-8')
tests = (ROOT / 'apps/student/test/material_download_metadata_test.dart').read_text(encoding='utf-8')
localizations = (ROOT / 'apps/student/lib/core/localization/app_localizations.dart').read_text(encoding='utf-8')

checks = {
    'private partial-file storage': 'partialFile({' in store and '.pdf.part' in store,
    'completed PDF header and EOF validation': '_hasPdfHeader' in store and '%%EOF' in store,
    'optional public export defaults off': 'bool exportToPublicDownloads = false' in store and "_exportPublicKey" in store,
    'file-path export avoids loading whole file into memory': "'savePdfFromFile'" in store and "'sourcePath': file.path" in store,
    'Wi-Fi-only preference': '_wifiOnlyKey' in store and 'isWifiConnected()' in store,
    'native background downloader dependency': 'background_downloader: ^9.8.1' in pubspec,
    'persistent native transfer database and rehydration': 'downloader.start(autoCleanDatabase: true)' in background and 'rehydrateFromDatabase(group: _group)' in background,
    'authenticated background material requests': "'Authorization': 'Bearer $accessToken'" in background and "'Accept': 'application/pdf'" in background,
    'account-isolated task IDs and storage': '_hash(ownerKey)' in background and 'union_materials/$ownerHash' in background and "'ownerHash': ownerHash" in background,
    'safe resumable downloads require upstream validators': "..headers['Range'] = 'bytes=0-0'" in background and "'If-Range': resumeValidator!" in background and 'allowPause: canSafelyResume' in background,
    'completed background tasks reconcile after process restart': 'reconcileCompletedForOwner' in background and 'database.allRecords(group: _group)' in background,
    'native progress and success/failure notifications': 'configureNotificationForGroup' in background and 'running:' in background and 'complete:' in background and 'error:' in background,
    'notification taps are account checked and deep-linked': 'ownerHashFor(ownerKey) != tap.ownerHash' in app and "/downloads?materialId=" in app and 'focusMaterialId:' in router,
    'download notification focuses exact item after loading': 'Scrollable.ensureVisible(targetContext' in downloads and 'putIfAbsent(item.materialId' in downloads,
    'download task notification is not an in-app feed write': 'notification_dispatch' not in background and 'notification_targets' not in background,
    'batch semester downloads': '_downloadSemesterMaterials' in screen and 'CheckboxListTile' in screen and 'selectedMaterials' in screen,
    'source freshness comparison': '_isMaterialUpdateAvailable' in screen and 'sourceModifiedAt' in store and 'saved.sourceSizeBytes == null' in screen,
    'offline fallback preserves older valid copy': 'allowOutdatedLocalCopy' in screen and 'downloadUsingOlderCopy' in screen,
    'PDF integrity and expected size verified before saving': '_downloadStore.isValidPdfFile(temporaryFile)' in screen and 'actualLength != material.size' in screen,
    'download size and freshness metadata': 'modifiedAt' in model and 'sourceSizeBytes' in store,
    'API exposes Drive/source modified timestamp': api.count('COALESCE(m.drive_modified_at, m.updated_at, m.created_at) AS modified_at') >= 2,
    'API forwards source validators for safe resume': "const ifRange = ctx.request.headers.get('If-Range')" in api and "upstreamHeaders.set('If-Range', ifRange)" in api,
    'API preserves upstream 416 for safe client restart': 'upstream.status === 416' in api and 'status: 416' in api,
    'CORS permits Range resume headers': 'Range, If-Range' in api_entry and 'access-control-expose-headers' in api_entry,
    'download preferences are exposed under Settings and removed from Downloads': "l10n.t('downloadWifiOnly')" in settings and "l10n.t('downloadExportPublic')" in settings and "l10n.t('downloadWifiOnly')" not in downloads and "l10n.t('downloadExportPublic')" not in downloads,
    'Android network type check': '"isWifiConnected"' in activity and 'TRANSPORT_WIFI' in activity,
    'streamed Android public export': '"savePdfFromFile"' in activity and 'input.copyTo(output)' in activity,
    'public export retains previous copy until replacement is published': 'temporaryName' in activity and activity.index('resolver.update(uri, ready, null, null) <= 0') < activity.index('if (oldUri != uri) resolver.delete(oldUri, null, null)'),
    'network-state permission': 'android.permission.ACCESS_NETWORK_STATE' in manifest,
    'metadata regression tests': 'legacy download metadata remains readable' in tests and 'PDF integrity check requires header and EOF marker' in tests,
    'download UI translations for Arabic/English/French': all(key in localizations for key in ['batchDownloadSelectInstruction', 'downloadWifiOnly', 'downloadsEmpty', 'materialUpdateAvailable', 'downloadUsingOlderCopy']) and "expect(l10n.t('downloadUsingOlderCopy'), isNotEmpty)" in (ROOT / 'apps/student/test/localization_test.dart').read_text(encoding='utf-8'),
}
for label, passed in checks.items():
    print(f"{'PASS' if passed else 'FAIL'}: {label}")
    if not passed:
        errors.append(label)

if errors:
    print(f'Material downloads check failed: {len(errors)} issue(s).')
    sys.exit(1)
print(f'Material downloads check passed: {len(checks)} checks.')
