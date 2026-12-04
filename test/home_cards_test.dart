import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/core/routes/app_routes.dart';
import 'package:palmsense/data/mock/mock_data.dart';
import 'package:palmsense/data/models/disease_model.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/presentation/dashboard/home_cards.dart';

final now = DateTime.utc(2026, 10, 31, 12);

ScanModel scan(String id, String label, int daysAgo) => ScanModel.fromJson({
      'id': id,
      'predictedClass': label,
      'confidence': 90.0,
      'createdAt': now.subtract(Duration(days: daysAgo)).toIso8601String(),
    });

Future<void> show(WidgetTester tester, Widget card,
    {void Function(RouteSettings)? onRoute}) async {
  tester.view.physicalSize = const Size(440, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: card)),
    onGenerateRoute: (settings) {
      onRoute?.call(settings);
      return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => Text((settings.arguments as DiseaseModel).id));
    },
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Farm Health counts each class over the last 30 days only',
      (tester) async {
    final scans = [
      scan('a', 'Healthy sample', 1),
      scan('b', 'Healthy sample', 3),
      scan('c', 'Healthy sample', 29),
      scan('d', '4. Black Scorch', 2),
      scan('e', '4. Black Scorch', 10),
      scan('old', '7. Rachis Blight', 31),
    ];
    final healthy = scans.first.disease.getName();
    final scorch = scans[3].disease.getName();
    final blight = scans.last.disease.getName();
    await show(
        tester,
        FarmHealthCard(
            scans: scans, isAr: false, historyKnown: true, now: now));
    expect(find.text('Farm Health'), findsOneWidget);
    expect(find.text('Last 30 days · 5 scans'), findsOneWidget);
    expect(find.text(healthy), findsOneWidget);
    expect(find.text('60%'), findsOneWidget);
    expect(find.text(scorch), findsOneWidget);
    expect(find.text('40%'), findsOneWidget);
    // The older scan is outside the 30 days.
    expect(find.text(blight), findsNothing);
    // Most frequent first.
    expect(tester.getTopLeft(find.text(healthy)).dy,
        lessThan(tester.getTopLeft(find.text(scorch)).dy));
    expect(find.textContaining('not confirmed diagnoses'), findsOneWidget);
  });

  testWidgets('Farm Health says so when there are no recent scans',
      (tester) async {
    await show(
        tester,
        FarmHealthCard(
            scans: [scan('old', 'Healthy sample', 40)],
            isAr: true,
            historyKnown: true,
            now: now));
    expect(find.text('صحة مزرعتك'), findsOneWidget);
    expect(
        find.textContaining('لا توجد فحوصات في آخر 30 يومًا'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Farm Health claims nothing before the history has loaded',
      (tester) async {
    await show(
        tester,
        FarmHealthCard(
            scans: const [], isAr: false, historyKnown: false, now: now));
    expect(find.byKey(const Key('farm-health')), findsNothing);
  });

  test('the tip changes each day and covers every Library step', () {
    final steps = TipOfTheDayCard.tips;
    final expected = MockData.diseaseLibrary.fold<int>(
        0, (sum, disease) => sum + disease.preventionAndControlEn.length);
    expect(steps.length, expected);
    final seen = {
      for (var day = 0; day < steps.length; day++)
        TipOfTheDayCard.tipFor(now.add(Duration(days: day)))
    };
    expect(seen.length, steps.length);
    // The same all day long.
    expect(TipOfTheDayCard.tipFor(DateTime(2026, 10, 31, 0, 5)),
        TipOfTheDayCard.tipFor(DateTime(2026, 10, 31, 23, 55)));
  });

  testWidgets('the tip shows the Library text and opens its entry',
      (tester) async {
    final tip = TipOfTheDayCard.tipFor(now);
    RouteSettings? opened;
    await show(tester, TipOfTheDayCard(isAr: true, today: now),
        onRoute: (settings) => opened = settings);
    expect(find.text('معلومة اليوم'), findsOneWidget);
    expect(find.text(tip.disease.preventionAndControlAr[tip.step]),
        findsOneWidget);
    await tester.tap(find.text('اقرأ عن ${tip.disease.nameAr}'));
    await tester.pumpAndSettle();
    expect(opened!.name, AppRoutes.diseaseDetail);
    expect(opened!.arguments, same(tip.disease));
  });
}
