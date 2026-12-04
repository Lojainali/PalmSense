import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/repositories/app_preferences.dart';

class LanguageCubit extends Cubit<String> {
  final AppPreferences? _preferences;

  LanguageCubit({AppPreferences? preferences})
      : _preferences = preferences,
        super(preferences?.languageCode == 'ar' ? available[1] : available[0]);

  static const List<String> available = [
    'English',
    'العربية (Arabic)',
  ];

  static String? _codeFor(String language) {
    if (language == available[1] || language == 'Arabic' || language == 'ar') {
      return 'ar';
    }
    if (language == available[0] || language == 'en') return 'en';
    return null;
  }

  Future<void> select(String language) async {
    final code = _codeFor(language);
    if (code == null) return;
    emit(code == 'ar' ? available[1] : available[0]);
    await _preferences?.saveLanguageCode(code);
  }

  static Locale localeFor(String language) =>
      _codeFor(language) == 'ar' ? const Locale('ar') : const Locale('en');

  static TextDirection directionFor(String language) =>
      _codeFor(language) == 'ar' ? TextDirection.rtl : TextDirection.ltr;
}
