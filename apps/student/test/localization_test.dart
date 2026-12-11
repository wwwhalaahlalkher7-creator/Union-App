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
      expect(l10n.t('month'), isNotEmpty);
      expect(l10n.t('daySaturday'), isNotEmpty);
      expect(l10n.t('previousWeek'), isNotEmpty);
      expect(l10n.t('nextWeek'), isNotEmpty);
      expect(l10n.t('previousMonth'), isNotEmpty);
      expect(l10n.t('nextMonth'), isNotEmpty);
      expect(l10n.t('scheduleNoLecturesForDate', {'date': '1'}), contains('1'));
      expect(l10n.t('scheduleAm'), isNotEmpty);
      expect(l10n.t('schedulePm'), isNotEmpty);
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
      expect(l10n.t('guidedTourNotificationsTitle'), isNotEmpty);
      expect(l10n.t('guidedTourDownloadsTitle'), isNotEmpty);
      expect(l10n.t('guidedTourToolsTitle'), isNotEmpty);
      expect(l10n.t('guidedTourMarketTitle'), isNotEmpty);
      expect(l10n.t('guidedTourSettingsTitle'), isNotEmpty);
      expect(l10n.t('guidedTourReplayTitle'), isNotEmpty);
      expect(l10n.t('guidedTourLoginRequired'), isNotEmpty);
      expect(l10n.t('einoVisionDialogTitle'), isNotEmpty);
      expect(l10n.t('einoVisionQualityLabel'), isNotEmpty);
      expect(l10n.t('einoVisionQualityBalanced'), isNotEmpty);
      expect(l10n.t('einoVisionQualityHighDetail'), isNotEmpty);
      expect(l10n.t('einoVisionQualityHint'), isNotEmpty);
      expect(l10n.t('einoVisionAnalyze'), isNotEmpty);
      expect(l10n.t('einoActionConfirmTitle'), isNotEmpty);
      expect(l10n.t('einoActionConfirmBody'), isNotEmpty);
      expect(l10n.t('einoActionExecute'), isNotEmpty);
      expect(l10n.t('einoActionDone'), isNotEmpty);
      expect(l10n.t('einoActionReadNotifications'), isNotEmpty);
      expect(l10n.t('einoActionOpen'), isNotEmpty);
      expect(l10n.t('einoActionCount', {'count': '2'}), contains('2'));
    }
  });
}
