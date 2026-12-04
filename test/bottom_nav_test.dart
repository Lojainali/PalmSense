import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/core/widgets/app_bottom_nav_bar.dart';
import 'package:palmsense/logic/language/language_cubit.dart';

void main() {
  testWidgets('scan is the raised button in the middle of the bottom bar',
      (tester) async {
    final language = LanguageCubit();
    addTearDown(language.close);
    var scans = 0;
    final tabs = <int>[];
    await tester.pumpWidget(BlocProvider.value(
        value: language,
        child: MaterialApp(
            home: Scaffold(
                bottomNavigationBar: AppBottomNavBar(
                    currentIndex: 0,
                    onTabSelected: tabs.add,
                    onScanTap: () => scans++,
                    onAssistantTap: () {})))));

    final order = ['Home', 'Library', 'Scan', 'Assistant', 'Profile'];
    final positions = [
      for (final label in order) tester.getCenter(find.text(label)).dx
    ];
    expect(positions, List.of(positions)..sort());
    final bar = tester.getRect(find.byType(AppBottomNavBar));
    final scan = find.byKey(const Key('nav-scan'));
    expect(tester.getCenter(scan).dx, closeTo(bar.center.dx, 1));
    // The other labels line up with the scan button's.
    expect(tester.getCenter(find.text('Home')).dy,
        tester.getCenter(find.text('Scan')).dy);

    await tester.tap(scan);
    expect(scans, 1);
    await tester.tap(find.text('Library'));
    expect(tabs, [1]);
  });
}
