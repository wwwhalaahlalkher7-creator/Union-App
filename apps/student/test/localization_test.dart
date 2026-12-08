import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/core/localization/app_localizations.dart';

void main() {
  test('supported locales expose core TRINEX strings', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = AppLocalizations(locale);
      expect(l10n.t('appName'), 'TRINEX');
      expect(l10n.t('home'), isNotEmpty);
      expect(l10n.t('materials'), isNotEmpty);
      expect(l10n.t('schedule'), isNotEmpty);
      expect(l10n.t('settings'), isNotEmpty);
      expect(l10n.t('materialSearch'), isNotEmpty);
      expect(l10n.t('chatOnlineSpace'), isNotEmpty);
      expect(l10n.t('chatSafetyNotice'), isNotEmpty);
      expect(l10n.t('chatReportTitle'), isNotEmpty);
      expect(l10n.t('downloadsTitle'), isNotEmpty);
      expect(l10n.t('batchDownload'), isNotEmpty);
      expect(l10n.t('downloadWifiOnly'), isNotEmpty);
      expect(l10n.t('downloadExportPublic'), isNotEmpty);
      expect(l10n.t('materialUpdateAvailable'), isNotEmpty);
      expect(l10n.t('batchDownloadSelectInstruction'), isNotEmpty);
      expect(l10n.t('batchDownloadWifiBlocked'), isNotEmpty);
      expect(l10n.t('downloadUsingOlderCopy'), isNotEmpty);
    }
  });
}
