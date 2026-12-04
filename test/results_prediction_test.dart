import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/core/routes/app_router.dart';
import 'package:palmsense/core/routes/app_routes.dart';
import 'package:palmsense/data/mock/mock_data.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/models/user_model.dart';
import 'package:palmsense/logic/auth/auth_cubit.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/presentation/scan/results_screen.dart';

void main() {
  Future<void> show(WidgetTester tester, String label, double confidence,
      {bool arabic = false, List<ModelAnswer> answers = const []}) async {
    final language = LanguageCubit();
    if (arabic) language.select('Arabic');
    addTearDown(language.close);
    final scan = ScanModel(
        id: 'test',
        disease: MockData.resolveDisease(label),
        predictedClass: label,
        blockLabel: '',
        dateLabel: 'Today',
        timeAgo: '',
        confidence: confidence,
        modelAnswers: answers);
    await tester.pumpWidget(BlocProvider.value(
        value: language,
        child: MaterialApp(
            home: ResultsScreen(scan: scan, userEmail: 'farmer@example.com'))));
  }

  testWidgets('shows actual confidence and avoids confirmed healthy diagnosis',
      (tester) async {
    await show(tester, 'Healthy sample', 93.8);
    expect(find.text('Scan result'), findsOneWidget);
    expect(find.text('93.8%'), findsWidgets);
    expect(find.textContaining('not a confirmed diagnosis'), findsOneWidget);
    expect(find.text('Scan Result: Healthy Palm'), findsNothing);
    expect(find.textContaining('RISK'), findsNothing);
  });

  testWidgets('generic leaf spots do not assert Graphiola species',
      (tester) async {
    await show(tester, 'Leaf spots', 86.7);
    expect(find.text('Leaf spots'), findsOneWidget);
    expect(find.textContaining('Graphiola'), findsNothing);
    expect(find.text('86.7%'), findsOneWidget);
  });

  testWidgets('disease prediction is qualified and no fixed risk shown',
      (tester) async {
    await show(tester, '6. Fusarium Wilt', 72.3);
    expect(find.text('MODEL PREDICTION'), findsOneWidget);
    expect(find.text('72.3%'), findsOneWidget);
    expect(find.text('Fungal Disease Detected'), findsNothing);
    expect(find.textContaining('RISK'), findsNothing);
  });

  testWidgets('bar color follows the prediction, not an untested threshold',
      (tester) async {
    Color barColor() => tester
        .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first)
        .color!;
    await show(tester, '4. Black Scorch', 37.4);
    expect(barColor(), Colors.amber.shade800);
    expect(find.textContaining('Low confidence'), findsNothing);
    await show(tester, '4. Black Scorch', 85.6);
    expect(barColor(), Colors.amber.shade800);
    await show(tester, 'Healthy sample', 93.8);
    expect(barColor(), Colors.green);
  });

  // The owner's scan of 2026-11-02: a healthy frond the average called
  // Fusarium Wilt.
  const split = [
    ModelAnswer(
        model: 'Vision Transformer (ViT-B/16)',
        label: 'Healthy',
        confidence: 70.3),
    ModelAnswer(
        model: 'YOLO11 (yolo11n-cls)',
        label: 'Fusarium Wilt',
        confidence: 98.5),
    ModelAnswer(
        model: 'CNN + SVM (ResNet-50 + SVM)',
        label: 'Fusarium Wilt',
        confidence: 67.5),
  ];
  final warning = find.byKey(const Key('models-disagree-warning'));

  // The owner removed the "models disagree" warning on 2026-12-03.
  testWidgets('no warning when the models disagree, agree or were not saved',
      (tester) async {
    await show(tester, '6. Fusarium Wilt', 59.3, answers: split);
    expect(warning, findsNothing);
    expect(find.textContaining('The models disagree'), findsNothing);
    await show(tester, '6. Fusarium Wilt', 80.0,
        answers: split.where((a) => a.label == 'Fusarium Wilt').toList());
    expect(warning, findsNothing);
    await show(tester, '6. Fusarium Wilt', 72.3);
    expect(warning, findsNothing);
  });

  testWidgets('Arabic result labels are readable', (tester) async {
    await show(tester, 'Leaf spots', 86.7, arabic: true);
    expect(find.text('نتيجة الفحص'), findsOneWidget);
    expect(find.text('تبقعات الأوراق'), findsOneWidget);
    expect(find.text('ثقة الموديل'), findsOneWidget);
  });

  testWidgets('the app route opens results as the signed-in account',
      (tester) async {
    final auth = AuthCubit();
    addTearDown(auth.close);
    await auth.restoreSession(const UserModel(
      fullName: 'Fixture farmer',
      email: 'farmer@example.test',
      farmName: 'Fixture farm',
      totalScans: 0,
      diseasesFound: 0,
      farmBlocks: 1,
    ));
    final language = LanguageCubit();
    addTearDown(language.close);
    await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: auth),
          BlocProvider.value(value: language),
        ],
        child: const MaterialApp(
            home: SizedBox(), onGenerateRoute: AppRouter.onGenerateRoute)));
    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed(
        AppRoutes.results,
        arguments: ScanModel(
            id: 'scan-a',
            disease: MockData.resolveDisease('Leaf spots'),
            predictedClass: 'Leaf spots',
            blockLabel: '',
            dateLabel: 'Today',
            timeAgo: '',
            confidence: 86.7));
    await tester.pumpAndSettle();
    expect(tester.widget<ResultsScreen>(find.byType(ResultsScreen)).userEmail,
        'farmer@example.test');
  });
}
