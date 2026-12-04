import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/core/theme/app_theme.dart';
import 'package:palmsense/core/widgets/theme_switch_fader.dart';

// Same arrangement as lib/app.dart: ThemeData switches at once and the fader
// animates the change with an image of the previous screen.
Widget app(ThemeMode mode) => ThemeSwitchFader(
      themeMode: mode,
      child: MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: mode,
        themeAnimationDuration: Duration.zero,
        home: const Scaffold(body: Center(child: Text('Profile'))),
      ),
    );

void main() {
  final fadeKey = find.byKey(const Key('theme-switch-fade'));
  double opacity(WidgetTester tester) =>
      tester.widget<FadeTransition>(fadeKey).opacity.value;
  Brightness brightness(WidgetTester tester) =>
      Theme.of(tester.element(find.text('Profile'))).brightness;

  testWidgets('new theme applies at once under a fading image of the old one',
      (tester) async {
    await tester.pumpWidget(app(ThemeMode.light));
    await tester.pumpAndSettle();
    expect(fadeKey, findsNothing);

    await tester.pumpWidget(app(ThemeMode.dark));
    expect(brightness(tester), Brightness.dark);
    expect(opacity(tester), 1);
    await tester.pump(const Duration(milliseconds: 150));
    expect(opacity(tester), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(fadeKey, findsNothing);
    expect(brightness(tester), Brightness.dark);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching back mid-fade starts again from what is on screen',
      (tester) async {
    await tester.pumpWidget(app(ThemeMode.dark));
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(ThemeMode.light));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(app(ThemeMode.dark));
    expect(brightness(tester), Brightness.dark);
    expect(opacity(tester), 1);
    await tester.pumpAndSettle();
    expect(fadeKey, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rebuilding with the same theme does not fade', (tester) async {
    await tester.pumpWidget(app(ThemeMode.light));
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(ThemeMode.light));
    expect(fadeKey, findsNothing);
  });
}
