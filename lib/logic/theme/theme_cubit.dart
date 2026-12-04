import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/repositories/app_preferences.dart';
import 'theme_state.dart';

class ThemeCubit extends Cubit<AppThemeState> {
  final AppPreferences? _preferences;

  ThemeCubit({AppPreferences? preferences})
      : _preferences = preferences,
        super(AppThemeState(
            themeMode: preferences?.themeMode ?? ThemeMode.light));

  Future<void> setThemeMode(ThemeMode mode) async {
    emit(AppThemeState(themeMode: mode));
    await _preferences?.saveThemeMode(mode);
  }

  Future<void> toggle() {
    final next =
        state.themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    return setThemeMode(next);
  }
}
