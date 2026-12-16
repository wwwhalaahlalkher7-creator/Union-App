import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppPreferences {
  static const _themeKey = 'theme_mode';
  static const _localeKey = 'locale';
  static const _onboardingKey = 'onboarding_completed';
  static const _guestModeKey = 'explicit_guest_mode_enabled';
  static const _shakeFeedbackHintKey = 'shake_feedback_hint_shown';
  static const _accentKey = 'accent_color_id';
  static const _guidedTourPendingKey = 'first_authenticated_guided_tour_pending';
  static const _guidedTourCompletedKey = 'first_authenticated_guided_tour_completed';
  static const _legacyImageDiskCacheClearedKey = 'legacy_student_image_disk_cache_cleared_v1';

  late SharedPreferences _prefs;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  String get accentColorId => _prefs.getString(_accentKey) ?? 'amber';

  Future<void> setAccentColorId(String id) async {
    await _prefs.setString(_accentKey, id);
  }

  bool get hasThemeModePreference => _prefs.containsKey(_themeKey);

  ThemeMode get themeMode {
    final value = _prefs.getString(_themeKey);
    return switch (value) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  bool get guestModeEnabled => _prefs.getBool(_guestModeKey) ?? false;

  Future<void> setGuestModeEnabled(bool value) async {
    if (value) {
      await _prefs.setBool(_guestModeKey, true);
    } else {
      await _prefs.remove(_guestModeKey);
    }
  }

  bool get shakeFeedbackHintShown => _prefs.getBool(_shakeFeedbackHintKey) ?? false;

  Future<void> setShakeFeedbackHintShown() async {
    await _prefs.setBool(_shakeFeedbackHintKey, true);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _prefs.setString(_themeKey, value);
  }

  Locale? get locale {
    final value = _prefs.getString(_localeKey);
    return switch (value) {
      'ar' => const Locale('ar'),
      'en' => const Locale('en'),
      'fr' => const Locale('fr'),
      _ => null,
    };
  }

  Future<void> setLocale(Locale? locale) async {
    if (locale == null) {
      await _prefs.remove(_localeKey);
    } else {
      await _prefs.setString(_localeKey, locale.languageCode);
    }
  }

  SharedPreferences get raw => _prefs;

  bool get onboardingCompleted =>
      _prefs.getBool(_onboardingKey) ?? false;

  Future<void> setOnboardingCompleted(bool value) async {
    await _prefs.setBool(_onboardingKey, value);
  }

  /// The first authenticated session after installation schedules one
  /// device-scoped walkthrough. It is intentionally not tied to a student ID.
  bool get guidedTourPending => _prefs.getBool(_guidedTourPendingKey) ?? false;

  bool get guidedTourCompleted => _prefs.getBool(_guidedTourCompletedKey) ?? false;

  Future<void> scheduleFirstAuthenticatedGuidedTour() async {
    if (guidedTourCompleted || guidedTourPending) return;
    await _prefs.setBool(_guidedTourPendingKey, true);
  }

  Future<void> setGuidedTourPending(bool value) async {
    if (value) {
      await _prefs.setBool(_guidedTourPendingKey, true);
    } else {
      await _prefs.remove(_guidedTourPendingKey);
    }
  }

  Future<void> completeGuidedTour() async {
    await _prefs.setBool(_guidedTourCompletedKey, true);
    await _prefs.remove(_guidedTourPendingKey);
  }

  /// True after the old package-managed image files have been removed once.
  bool get legacyImageDiskCacheCleared =>
      _prefs.getBool(_legacyImageDiskCacheClearedKey) ?? false;

  Future<void> markLegacyImageDiskCacheCleared() async {
    await _prefs.setBool(_legacyImageDiskCacheClearedKey, true);
  }

}
