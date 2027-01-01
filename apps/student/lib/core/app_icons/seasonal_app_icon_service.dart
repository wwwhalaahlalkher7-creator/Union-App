import 'dart:io';
import 'package:dynamic_app_icon_flutter_plus/dynamic_app_icon_flutter_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Selects the launcher icon for nationally and culturally significant dates.
///
/// Islamic dates use the deterministic civil Hijri calendar. Local moon-sighting
/// announcements can differ by a day, so the event windows deliberately include
/// a small boundary margin. No network request or background polling is needed.
class SeasonalAppIconService {
  SeasonalAppIconService._();

  static bool _refreshInProgress = false;

  /// Returns an Android activity-alias suffix, or null for the default icon.
  ///
  /// The study-year/start-of-term event is intentionally not part of this list.
  @visibleForTesting
  static String? iconForDate(DateTime date) {
    // Sudan's Independence Day is observed on 19 December.
    if (date.month == 12 && date.day == 19) return 'independence';

    final hijri = _toCivilHijri(date);

    // Eid al-Fitr: 1–4 Shawwal. The extra day absorbs local calendar variance.
    if (hijri.month == 10 && hijri.day >= 1 && hijri.day <= 4) {
      return 'eid_fitr';
    }

    // Eid al-Adha and the days of Tashreeq, with a one-day sighting margin.
    if (hijri.month == 12 && hijri.day >= 9 && hijri.day <= 14) {
      return 'eid_adha';
    }

    // Ramadan. The final two days of Sha'ban are included as a one-day
    // precaution because the observed start may precede the tabular date.
    if (hijri.month == 9 || (hijri.month == 8 && hijri.day >= 29)) {
      return 'ramadan';
    }

    return null;
  }

  /// Checks the current local date and queues the correct icon change.
  /// Android applies the queued change only after the app is backgrounded.
  static Future<void> refreshForCurrentDate({DateTime? now}) async {
    if (kIsWeb || kDebugMode || !Platform.isAndroid || _refreshInProgress) return;

    _refreshInProgress = true;
    try {
      final desiredIcon = iconForDate(now ?? DateTime.now());
      final availableIcons = await DynamicAppIconFlutterPlus.getAvailableIcons();

      if (desiredIcon != null && !availableIcons.contains(desiredIcon)) {
        debugPrint('Seasonal icon "$desiredIcon" is not registered in AndroidManifest.xml.');
        return;
      }

      final currentIcon = await DynamicAppIconFlutterPlus.getAlternateIconName();
      if (currentIcon == desiredIcon) return;

      await DynamicAppIconFlutterPlus.setAlternateIconName(
        desiredIcon,
        deferUntilBackground: true,
      );
      // Covers the narrow race where the app is backgrounded while the native
      // icon request is still being queued.
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
        await DynamicAppIconFlutterPlus.applyPendingIcon();
      }
    } catch (error, stackTrace) {
      // A launcher icon failure must never prevent the app from opening.
      debugPrint('Seasonal launcher icon update failed: $error\n$stackTrace');
    } finally {
      _refreshInProgress = false;
    }
  }

  /// Applies a queued change at the first safe transition to the background.
  static Future<void> applyPendingChange() async {
    if (kIsWeb || kDebugMode || !Platform.isAndroid) return;
    try {
      await DynamicAppIconFlutterPlus.applyPendingIcon();
    } catch (error, stackTrace) {
      debugPrint('Could not apply the pending launcher icon: $error\n$stackTrace');
    }
  }

  static _CivilHijriDate _toCivilHijri(DateTime date) {
    final julianDay = _gregorianToJulianDay(date.year, date.month, date.day);
    final year = (30 * (julianDay - 1948439) + 10646) ~/ 10631;
    final estimatedMonth =
        ((julianDay - (29 + _islamicToJulianDay(year, 1, 1))) / 29.5).ceil() + 1;
    final month = estimatedMonth.clamp(1, 12).toInt();
    final day = julianDay - _islamicToJulianDay(year, month, 1) + 1;
    return _CivilHijriDate(month: month, day: day);
  }

  static int _gregorianToJulianDay(int year, int month, int day) {
    final a = (14 - month) ~/ 12;
    final adjustedYear = year + 4800 - a;
    final adjustedMonth = month + (12 * a) - 3;
    return day +
        ((153 * adjustedMonth + 2) ~/ 5) +
        (365 * adjustedYear) +
        (adjustedYear ~/ 4) -
        (adjustedYear ~/ 100) +
        (adjustedYear ~/ 400) -
        32045;
  }

  static int _islamicToJulianDay(int year, int month, int day) {
    return day +
        (29.5 * (month - 1)).ceil() +
        ((year - 1) * 354) +
        ((3 + (11 * year)) ~/ 30) +
        1948439 -
        1;
  }
}

class _CivilHijriDate {
  const _CivilHijriDate({
    required this.month,
    required this.day,
  });

  final int month;
  final int day;
}
