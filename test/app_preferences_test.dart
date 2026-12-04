import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/app.dart';
import 'package:palmsense/core/constants/api_constants.dart';
import 'package:palmsense/data/repositories/app_preferences.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/logic/theme/theme_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ControlledPreferences extends Fake implements SharedPreferences {
  final values = <String, Object>{};
  final Future<bool> Function(String, String) write;
  ControlledPreferences(this.write);

  @override
  Object? get(String key) => values[key];

  @override
  Future<bool> setString(String key, String value) async {
    final saved = await write(key, value);
    if (saved) values[key] = value;
    return saved;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'theme and language survive fresh app reconstruction without a light first frame',
      (tester) async {
    var preferences = await AppPreferences.load();
    await tester.pumpWidget(PalmSenseApp(preferences: preferences));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(MaterialApp));
    await context.read<ThemeCubit>().setThemeMode(ThemeMode.dark);
    await context.read<LanguageCubit>().select(LanguageCubit.available[1]);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());

    // Clear the plugin singleton/cache, retaining only the simulated disk store.
    SharedPreferences.resetStatic();
    preferences = await AppPreferences.load();
    await tester.pumpWidget(PalmSenseApp(preferences: preferences));
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
    expect(app.locale, const Locale('ar'));
    final navigator = tester.element(find.byType(Navigator).first);
    expect(Theme.of(navigator).brightness, Brightness.dark);
    expect(Directionality.of(navigator), TextDirection.rtl);
    await tester.pumpAndSettle();

    // Returning to light/English must also persist, not merely dark/Arabic.
    final restoredContext = tester.element(find.byType(MaterialApp));
    await restoredContext.read<ThemeCubit>().setThemeMode(ThemeMode.light);
    await restoredContext
        .read<LanguageCubit>()
        .select(LanguageCubit.available[0]);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    SharedPreferences.resetStatic();
    preferences = await AppPreferences.load();
    await tester.pumpWidget(PalmSenseApp(preferences: preferences));
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.light);
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).locale,
        const Locale('en'));
    final englishNavigator = tester.element(find.byType(Navigator).first);
    expect(Theme.of(englishNavigator).brightness, Brightness.light);
    expect(Directionality.of(englishNavigator), TextDirection.ltr);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test(
      'missing and invalid settings fall back independently without erasing unrelated values',
      () async {
    for (final value in [null, true, 42, 'unknown']) {
      SharedPreferences.setMockInitialValues({
        if (value != null) AppPreferences.themeKey: value,
        AppPreferences.languageKey: 'ar',
        'session_email': 'fixture@example.test',
        'avatar_path': 'fixture-avatar.png',
      });
      final preferences = await AppPreferences.load();
      expect(preferences.themeMode, ThemeMode.light);
      expect(preferences.languageCode, 'ar');
      final stored = await SharedPreferences.getInstance();
      expect(stored.getString('session_email'), 'fixture@example.test');
      expect(stored.getString('avatar_path'), 'fixture-avatar.png');

      SharedPreferences.setMockInitialValues({
        AppPreferences.themeKey: 'dark',
        if (value != null) AppPreferences.languageKey: value,
      });
      final other = await AppPreferences.load();
      expect(other.themeMode, ThemeMode.dark);
      expect(other.languageCode, 'en');
    }
  });

  test('rapid toggles update immediately and serialize delayed writes',
      () async {
    final firstWrite = Completer<bool>();
    final calls = <String>[];
    final store = ControlledPreferences((key, value) async {
      calls.add(value);
      if (calls.length == 1) return firstWrite.future;
      return true;
    });
    final preferences = await AppPreferences.load(loader: () async => store);
    final theme = ThemeCubit(preferences: preferences);
    addTearDown(theme.close);
    final first = theme.toggle();
    expect(theme.state.themeMode, ThemeMode.dark);
    final second = theme.toggle();
    expect(theme.state.themeMode, ThemeMode.light);
    final third = theme.toggle();
    expect(theme.state.themeMode, ThemeMode.dark);
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['dark']);
    firstWrite.complete(true);
    await Future.wait([first, second, third]);
    expect(calls, ['dark', 'light', 'dark']);
    final reloaded = await AppPreferences.load(loader: () async => store);
    expect(reloaded.themeMode, ThemeMode.dark);
  });

  test('false and thrown writes do not block later successful saves', () async {
    var attempts = 0;
    final store = ControlledPreferences((key, value) async {
      attempts++;
      if (attempts == 1) return false;
      if (attempts == 2) throw Exception('simulated storage failure');
      return true;
    });
    final preferences = await AppPreferences.load(loader: () async => store);
    await preferences.saveThemeMode(ThemeMode.dark);
    await preferences.saveLanguageCode('ar');
    await preferences.saveThemeMode(ThemeMode.dark);
    await preferences.saveLanguageCode('ar');
    expect(attempts, 4);
    expect(preferences.themeMode, ThemeMode.dark);
    expect(preferences.languageCode, 'ar');
  });

  test('read failure keeps display choices usable for the current session',
      () async {
    final preferences = await AppPreferences.load(loader: () async {
      throw Exception('simulated storage failure');
    });
    final theme = ThemeCubit(preferences: preferences);
    final language = LanguageCubit(preferences: preferences);
    addTearDown(theme.close);
    addTearDown(language.close);
    expect(theme.state.themeMode, ThemeMode.light);
    expect(language.state, 'English');
    await theme.toggle();
    await language.select(LanguageCubit.available[1]);
    expect(theme.state.themeMode, ThemeMode.dark);
    expect(LanguageCubit.localeFor(language.state), const Locale('ar'));
  });

  test(
      'session clearing preserves display choices and ignores unsupported languages',
      () async {
    SharedPreferences.setMockInitialValues({
      'session_email': 'fixture@example.test',
      'session_full_name': 'Fixture',
    });
    final preferences = await AppPreferences.load();
    final language = LanguageCubit(preferences: preferences);
    addTearDown(language.close);
    await preferences.saveThemeMode(ThemeMode.system);
    await language.select(LanguageCubit.available[1]);
    await language.select('unsupported');
    await preferences.saveLanguageCode('unsupported');
    await DeviceSessionService.clearSession();
    SharedPreferences.resetStatic();
    final reloaded = await AppPreferences.load();
    expect(reloaded.themeMode, ThemeMode.system);
    expect(reloaded.languageCode, 'ar');
    expect(await DeviceSessionService.getSavedSession(), isNull);
  });
}
