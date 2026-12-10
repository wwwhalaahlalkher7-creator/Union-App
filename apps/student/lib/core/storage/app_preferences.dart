import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppPreferences {
  static const _themeKey = 'theme_mode';
  static const _localeKey = 'locale';
  static const _onboardingKey = 'onboarding_completed';
  static const _guestModeKey = 'explicit_guest_mode_enabled';
  static const _shakeFeedbackHintKey = 'shake_feedback_hint_shown';
  static const _accentKey = 'accent_color_id';
  static const _tutorialCompletedPrefix = 'learning_mode_completed_';
  static const _tutorialPendingPrefix = 'learning_mode_pending_';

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

  /// Tracks the interactive learning walkthrough separately for each student.
  bool learningModeCompletedFor(String studentNumber) {
    final id = studentNumber.trim();
    if (id.isEmpty) return false;
    return _prefs.getBool('$_tutorialCompletedPrefix$id') ?? false;
  }


  /// Marks a newly registered account as waiting for its in-app guided tour.
  /// This is separate from completion so returning users and guests are skipped.
  Future<void> setLearningModePendingFor(String studentNumber, bool value) async {
    final id = studentNumber.trim();
    if (id.isEmpty) return;
    final key = '$_tutorialPendingPrefix$id';
    if (value) {
      await _prefs.setBool(key, true);
    } else {
      await _prefs.remove(key);
    }
  }

  bool learningModePendingFor(String studentNumber) {
    final id = studentNumber.trim();
    if (id.isEmpty) return false;
    return _prefs.getBool('$_tutorialPendingPrefix$id') ?? false;
  }

  Future<void> setLearningModeCompletedFor(
    String studentNumber,
    bool value,
  ) async {
    final id = studentNumber.trim();
    if (id.isEmpty) return;
    await _prefs.setBool('$_tutorialCompletedPrefix$id', value);
  }
}
