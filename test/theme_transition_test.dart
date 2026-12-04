import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/core/theme/app_theme.dart';
import 'package:palmsense/core/widgets/app_bottom_nav_bar.dart';
import 'package:palmsense/core/widgets/settings_tile.dart';
import 'package:palmsense/logic/auth/auth_cubit.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/logic/theme/theme_cubit.dart';
import 'package:palmsense/logic/theme/theme_state.dart';
import 'package:palmsense/presentation/profile/profile_screen.dart';

// Exercise the real profile and navigation without signing in or contacting
// the backend. Frame sampling catches brightness-based midpoint color jumps.
Widget harness(ThemeCubit theme) => MultiBlocProvider(
      providers: [
        BlocProvider.value(value: theme),
        BlocProvider(create: (_) => AuthCubit()),
        BlocProvider(create: (_) => LanguageCubit()),
      ],
      child: BlocBuilder<ThemeCubit, AppThemeState>(
        builder: (context, state) => MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: state.themeMode,
          home: Scaffold(
            body: const ProfileScreen(),
            bottomNavigationBar: AppBottomNavBar(
              currentIndex: 2,
              onTabSelected: (_) {},
              onScanTap: () {},
            ),
          ),
        ),
      ),
    );

Map<String, Color> visibleColors(WidgetTester tester) {
  final tile = find.widgetWithText(SettingsTile, 'Brightness');
  final card = tester.widget<Container>(
      find.ancestor(of: tile, matching: find.byType(Container)).first);
  final decoration = card.decoration! as BoxDecoration;
  final modeIcon = tester
      .widget<Icon>(find.descendant(of: tile, matching: find.byType(Icon)));
  Color textColor(String text) =>
      tester.widget<Text>(find.text(text)).style!.color!;
  return {
    'background': Theme.of(tester.element(find.byType(ProfileScreen)))
        .scaffoldBackgroundColor,
    'card': decoration.color!,
    'border': (decoration.border! as Border).top.color,
    'setting text': textColor('Brightness'),
    'section label': textColor('APP SETTINGS'),
    'mode icon': modeIcon.color!,
    'active navigation': textColor('Profile'),
    'inactive navigation': textColor('Home'),
  };
}

void main() {
  for (final initial in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('profile colors transition together from $initial',
        (tester) async {
      tester.view.physicalSize = const Size(440, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final theme = ThemeCubit()..setThemeMode(initial);
      addTearDown(theme.close);
      await tester.pumpWidget(harness(theme));
      await tester.pumpAndSettle();
      final start = visibleColors(tester);
      await tester.tap(find.text('Brightness'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final early = visibleColors(tester);
      await tester.pump(const Duration(milliseconds: 48));
      final beforeMidpoint = visibleColors(tester);
      await tester.pump(const Duration(milliseconds: 4));
      final afterMidpoint = visibleColors(tester);
      await tester.pumpAndSettle();
      final end = visibleColors(tester);

      for (final name in start.keys) {
        expect(start[name], isNot(end[name]), reason: name);
        expect(early[name], isNot(start[name]),
            reason: '$name must start changing with the background');
        expect(early[name], isNot(end[name]),
            reason: '$name must not jump directly to its target');
        final before = beforeMidpoint[name]!;
        final after = afterMidpoint[name]!;
        for (final delta in [
          before.r - after.r,
          before.g - after.g,
          before.b - after.b,
          before.a - after.a
        ]) {
          expect(delta.abs(), lessThan(0.06),
              reason: '$name must not snap when brightness changes');
        }
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('reversing a theme change preserves current colors and profile',
      (tester) async {
    tester.view.physicalSize = const Size(440, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final theme = ThemeCubit();
    addTearDown(theme.close);
    await tester.pumpWidget(harness(theme));
    await tester.pumpAndSettle();
    final start = visibleColors(tester);
    await tester.tap(find.text('Brightness'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final midway = visibleColors(tester);
    await tester.tap(find.text('Brightness'));
    await tester.pump();
    expect(visibleColors(tester), midway);
    await tester.pumpAndSettle();
    expect(visibleColors(tester), start);
    expect(theme.state.themeMode, ThemeMode.light);
    expect(find.byType(ProfileScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
