import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/data/mock/mock_data.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/presentation/scan/results_screen.dart';

ScanModel scanWith(ScanReliability? reliability) => ScanModel(
      id: 'scan-r',
      disease: MockData.resolveDisease('Fusarium Wilt'),
      predictedClass: 'Fusarium Wilt',
      blockLabel: '',
      dateLabel: 'Today',
      timeAgo: '',
      confidence: 48.2,
      reliability: reliability,
    );

void main() {
  test('reliability is read, kept through History JSON, and optional', () {
    final flagged = ScanReliability.optional(
        {'reliable': false, 'reason': 'not_a_palm_leaf', 'similarity': 0.2});
    expect(flagged!.reliable, isFalse);
    expect(flagged.reason, 'not_a_palm_leaf');
    final restored = ScanModel.fromJson(
        jsonDecode(jsonEncode(scanWith(flagged).toJson())));
    expect(restored.notPalmLeaf, isTrue);
    expect(restored.reliability!.reason, 'not_a_palm_leaf');

    expect(ScanReliability.optional({'reliable': true})!.reliable, isTrue);
    expect(ScanReliability.optional(null), isNull);
    expect(ScanReliability.optional({'reason': 'not_a_palm_leaf'}), isNull);
    expect(scanWith(null).notPalmLeaf, isFalse);
  });

  test('retired reasons, such as models_disagree, are not flagged', () {
    for (final reason in ['models_disagree', 'not_like_training_photos']) {
      final old =
          ScanReliability.optional({'reliable': false, 'reason': reason})!;
      expect(old.reliable, isTrue, reason: reason);
    }
  });

  Future<void> show(WidgetTester tester, ScanModel scan,
      {bool arabic = false}) async {
    final language = LanguageCubit();
    if (arabic) language.select('Arabic');
    addTearDown(language.close);
    await tester.pumpWidget(BlocProvider.value(
        value: language,
        child: MaterialApp(
            home: ResultsScreen(
                scan: scan, userEmail: 'farmer@example.com'))));
    await tester.pump();
  }

  for (final arabic in [false, true]) {
    testWidgets('a photo with no palm leaf gets no disease name ($arabic)',
        (tester) async {
      const noLeaf =
          ScanReliability(reliable: false, reason: 'not_a_palm_leaf');
      final scan = ScanModel.fromJson(
          {...scanWith(noLeaf).toJson(), 'predictedClass': 'Fusarium Wilt'});
      expect(scan.notPalmLeaf, isTrue);
      expect(scan.isDiseaseResult, isFalse);
      expect(scan.disease.id, 'no_palm_leaf');
      await show(tester, scan, arabic: arabic);
      expect(
          find.text(
              arabic ? 'لم يتم العثور على ورقة نخيل' : 'No palm leaf found'),
          findsOneWidget);
      expect(find.text(arabic ? 'ذبول الفيوزاريوم' : 'Fusarium Wilt'),
          findsNothing);
      expect(find.byKey(const Key('no-palm-leaf-warning')), findsOneWidget);
      expect(find.byKey(const Key('unsuitable-photo-warning')), findsNothing);
    });
  }

  testWidgets('no warning box when the models disagree, or for older scans',
      (tester) async {
    final disagreeing = ScanModel.fromJson({
      ...scanWith(null).toJson(),
      'reliability': {'reliable': false, 'reason': 'models_disagree'},
      'individualPredictions': {
        'ViT': {'predictedClass': 'Fusarium Wilt', 'confidence': 60.0},
        'YOLO': {'predictedClass': 'Healthy', 'confidence': 70.0},
      },
    });
    for (final scan in [
      disagreeing,
      scanWith(const ScanReliability(reliable: true)),
      scanWith(null),
    ]) {
      await show(tester, scan);
      expect(find.byKey(const Key('no-palm-leaf-warning')), findsNothing);
      expect(find.textContaining('The models disagree'), findsNothing);
      expect(find.text('Fusarium Wilt'), findsOneWidget);
    }
  });
}
