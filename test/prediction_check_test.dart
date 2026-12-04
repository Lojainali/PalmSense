import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:palmsense/core/constants/api_constants.dart';
import 'package:palmsense/data/models/photo_analysis_model.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/repositories/photo_analysis_repository.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/presentation/scan/results_screen.dart';

Map<String, dynamic> photo({String leaf = 'yes'}) => {
      'status': 'ready',
      'schemaVersion': 1,
      'provider': 'groq',
      'model': 'test-model',
      'imageAssessment': {'leafVisible': leaf, 'quality': 'adequate'},
      'summary': {'en': 'Dark spots on green leaflets.', 'ar': 'بقع داكنة.'},
      'observations': leaf == 'yes'
          ? [
              {
                'description': {'en': 'Dark spots.', 'ar': 'بقع داكنة.'},
                'location': {'en': 'Centre.', 'ar': 'المنتصف.'},
              }
            ]
          : [],
      'interpretation': {'en': 'Local damage.', 'ar': 'ضرر موضعي.'},
      'limitations': [
        {'en': 'One photo only.', 'ar': 'صورة واحدة فقط.'}
      ],
      'nextSteps': [
        {'en': 'Take a closer photo.', 'ar': 'التقط صورة أقرب.'}
      ],
    };

Map<String, dynamic> readyCheck({String verdict = 'partly_consistent'}) => {
      'status': 'ready',
      'schemaVersion': 1,
      'provider': 'groq',
      'model': 'test-model',
      'predictedClass': 'Black Scorch',
      'verdict': verdict,
      'reason': {
        'en': 'Spots are described, but no blackened scorch.',
        'ar': 'توجد بقع، لكن لا يوجد احتراق أسود.',
      },
    };

ScanModel scan({Map<String, dynamic>? analysis, PredictionCheck? check}) =>
    ScanModel(
      id: 'scan-a',
      disease: ScanModel.classifierDisease('Black Scorch', const []),
      predictedClass: 'Black Scorch',
      blockLabel: '',
      dateLabel: 'Today',
      timeAgo: '',
      confidence: 87.7,
      photoAnalysis: PhotoAnalysis.fromJson(analysis ?? photo()),
      predictionCheck: check,
    );

const accountEmail = 'farmer@example.com';

class CheckRepository extends PhotoAnalysisRepository {
  final List<PredictionCheck> replies;
  int checks = 0;
  int analyses = 0;
  final emails = <String>[];
  CheckRepository(this.replies);

  @override
  Future<PhotoAnalysis> analyze(
      {required String scanId,
      required File imageFile,
      required String userEmail}) async {
    analyses++;
    return const PhotoAnalysis.unavailable('service_error');
  }

  @override
  Future<PredictionCheck> checkPrediction(String scanId,
      {required String userEmail}) async {
    emails.add(userEmail);
    return replies[(checks++).clamp(0, replies.length - 1)];
  }
}

void main() {
  group('PredictionCheck model', () {
    test('reads a ready check and survives scan serialization', () {
      final check = PredictionCheck.fromJson(readyCheck());
      expect(check.isReady, isTrue);
      expect(check.verdict, 'partly_consistent');
      expect(
          check.explanation!.text(true), 'توجد بقع، لكن لا يوجد احتراق أسود.');
      final restored = ScanModel.fromJson(
          jsonDecode(jsonEncode(scan(check: check).toJson())));
      expect(restored.predictionCheck!.verdict, 'partly_consistent');
    });

    test('unknown verdicts or missing text never become a result', () {
      for (final value in [
        {...readyCheck(), 'verdict': 'confirmed'},
        {
          ...readyCheck(),
          'reason': {'en': 'Only English.'}
        },
        {...readyCheck(), 'schemaVersion': 2},
      ]) {
        final check = PredictionCheck.optional(value)!;
        expect(check.isReady, isFalse);
        expect(check.reason, 'invalid_response');
      }
      expect(
          PredictionCheck.fromJson(
              {'status': 'unavailable', 'reason': 'rate_limit'}).canRetry,
          isTrue);
    });
  });

  group('PhotoAnalysisRepository.checkPrediction', () {
    PhotoAnalysisRepository repository(
            Future<http.Response> Function(http.Request) handler) =>
        PhotoAnalysisRepository(
            clientFactory: () => MockClient(handler),
            discoverServer: () async => 'http://localhost/api/v1');

    test('posts only the account email, not the photo, to the check endpoint',
        () async {
      ApiSession.token = 'fixture-token';
      addTearDown(() => ApiSession.token = null);
      late http.Request sent;
      final check = await repository((request) async {
        sent = request;
        // The server sends UTF-8 JSON (the reason includes Arabic).
        return http.Response.bytes(
            utf8.encode(jsonEncode(
                {'status': 'success', 'predictionCheck': readyCheck()})),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }).checkPrediction('scan-a', userEmail: accountEmail);
      expect(sent.method, 'POST');
      expect(sent.url.path, '/api/v1/scans/scan-a/prediction-check');
      expect(sent.url.query, isEmpty);
      expect(sent.headers['authorization'], 'Bearer fixture-token');
      expect(sent.headers['content-type'], startsWith('application/json'));
      expect(jsonDecode(sent.body), {'email': accountEmail});
      expect(check.verdict, 'partly_consistent');
    });

    test('server errors and bad replies are unavailable, never a verdict',
        () async {
      expect(
          (await repository((_) async => http.Response('{}', 500))
                  .checkPrediction('scan-a', userEmail: accountEmail))
              .reason,
          'service_error');
      expect(
          (await repository((_) async => http.Response('not json', 200))
                  .checkPrediction('scan-a', userEmail: accountEmail))
              .reason,
          'invalid_response');
    });
  });

  group('Results screen', () {
    Future<void> show(
        WidgetTester tester, ScanModel value, CheckRepository repository,
        {bool arabic = false}) async {
      tester.view.physicalSize = const Size(600, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final language = LanguageCubit();
      if (arabic) language.select('Arabic');
      addTearDown(language.close);
      await tester.pumpWidget(BlocProvider.value(
          value: language,
          child: MaterialApp(
              home: ResultsScreen(
                  scan: value,
                  userEmail: accountEmail,
                  photoAnalysisRepository: repository))));
      await tester.pumpAndSettle();
    }

    final verdict = find.byKey(const Key('prediction-check-verdict'));

    testWidgets('checks once after a ready explanation and shows the verdict',
        (tester) async {
      final repository =
          CheckRepository([PredictionCheck.fromJson(readyCheck())]);
      await show(tester, scan(), repository);
      expect(repository.checks, 1);
      expect(repository.emails, [accountEmail]);
      expect(repository.analyses, 0);
      expect(tester.widget<Text>(verdict).data,
          'Some visible signs match the model result: Black Scorch');
      expect(find.text('Spots are described, but no blackened scorch.'),
          findsOneWidget);
      expect(find.textContaining('not a confirmed diagnosis'), findsWidgets);
    });

    testWidgets('a saved check is shown without another request',
        (tester) async {
      final repository = CheckRepository([]);
      await show(
          tester,
          scan(
              check: PredictionCheck.fromJson(
                  readyCheck(verdict: 'not_consistent'))),
          repository);
      expect(repository.checks, 0);
      expect(tester.widget<Text>(verdict).data,
          'The visible signs do not match the model result: Black Scorch');
    });

    testWidgets('an unsuitable photo gets no comparison', (tester) async {
      final repository = CheckRepository([]);
      await show(tester, scan(analysis: photo(leaf: 'no')), repository);
      expect(repository.checks, 0);
      expect(find.byKey(const Key('prediction-check-panel')), findsNothing);
    });

    testWidgets('a failed check waits for an explicit retry', (tester) async {
      final repository = CheckRepository([
        const PredictionCheck.unavailable('rate_limit'),
        PredictionCheck.fromJson(readyCheck(verdict: 'consistent')),
      ]);
      await show(tester, scan(), repository);
      expect(repository.checks, 1);
      expect(find.textContaining('Too many AI requests'), findsOneWidget);
      await tester.tap(find.text('Retry comparison'));
      await tester.pumpAndSettle();
      expect(repository.checks, 2);
      expect(tester.widget<Text>(verdict).data,
          'The visible signs match the model result: Black Scorch');
    });

    testWidgets('Arabic shows the Arabic verdict and reason', (tester) async {
      final repository =
          CheckRepository([PredictionCheck.fromJson(readyCheck())]);
      await show(tester, scan(), repository, arabic: true);
      expect(tester.widget<Text>(verdict).data,
          'بعض العلامات الظاهرة تطابق نتيجة الموديل: اللفحة السوداء');
      expect(find.text('توجد بقع، لكن لا يوجد احتراق أسود.'), findsOneWidget);
    });
  });
}
