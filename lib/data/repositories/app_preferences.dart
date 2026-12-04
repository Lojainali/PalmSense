import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device-level display choices, loaded before the first Flutter frame.
class AppPreferences {
  static const themeKey = 'settings.theme_mode';
  static const languageKey = 'settings.language_code';

  final SharedPreferences? _preferences;
  Future<void> _writes = Future<void>.value();

  AppPreferences._(this._preferences);

  static Future<AppPreferences> load({
    Future<SharedPreferences> Function()? loader,
  }) async {
    try {
      return AppPreferences._(
          await (loader ?? SharedPreferences.getInstance)());
    } on Exception {
      debugPrint('PalmSense display preferences could not be loaded.');
      return AppPreferences._(null);
    }
  }

  ThemeMode get themeMode => switch (_preferences?.get(themeKey)) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      };

  String get languageCode =>
      _preferences?.get(languageKey) == 'ar' ? 'ar' : 'en';

  Future<void> saveThemeMode(ThemeMode mode) => _save(themeKey, mode.name);

  Future<void> saveLanguageCode(String code) {
    if (code != 'ar' && code != 'en') return Future<void>.value();
    return _save(languageKey, code);
  }

  Future<void> _save(String key, String value) {
    // A slower earlier write must not overwrite the user's latest selection.
    _writes = _writes.then((_) async {
      if (_preferences == null) return;
      try {
        final saved = await _preferences.setString(key, value);
        if (!saved) {
          debugPrint('PalmSense could not save a display preference.');
        }
      } on Exception {
        debugPrint('PalmSense could not save a display preference.');
      }
    });
    return _writes;
  }
}
