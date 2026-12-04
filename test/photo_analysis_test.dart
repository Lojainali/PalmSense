import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:palmsense/core/constants/api_constants.dart';
import 'package:palmsense/data/mock/mock_data.dart';
import 'package:palmsense/data/models/photo_analysis_model.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/repositories/photo_analysis_repository.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/presentation/scan/results_screen.dart';

Map<String, dynamic> readyPhoto(
        {String leaf = 'yes', String quality = 'adequate', String? datePalm}) =>
    {
      'status': 'ready',
      'schemaVersion': 1,
      'provider': 'gemini',
      'model': 'test-model',
      'imageAssessment': {
        'leafVisible': leaf,
        'quality': quality,
        if (datePalm != null) 'datePalm': datePalm,
      },
      'summary': {
        'en': 'Small brown patches are visible.',
        'ar': 'تظهر بقع بنية صغيرة.'
      },
      'observations': [
        {
          'description': {
            'en': 'A narrow brown patch.',
            'ar': 'بقعة بنية ضيقة.'
          },
          'location': {
            'en': 'Right side of the photo.',
            'ar': 'الجانب الأيمن من الصورة.'
          },
        }
      ],
      'interpretation': {
        'en': 'The visible signs do not confirm Black Scorch.',
        'ar': 'العلامات الظاهرة لا تؤكد اللفحة السوداء.'
      },
      'limitations': [
        {
          'en': 'The cause cannot be confirmed from one photo.',
          'ar': 'لا يمكن تأكيد السبب من صورة واحدة.'
        }
      ],
      'nextSteps': [
        {
          'en': 'Take a closer photo of the affected area.',
          'ar': 'التقط صورة أقرب للمنطقة المتأثرة.'
        }
      ],
    };

class ObservedClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest) handler;
  bool closed = false;
  ObservedClient(this.handler);
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      handler(request);
  @override
  void close() => closed = true;
}

const accountEmail = 'farmer@example.com';

class FakePhotoRepository extends PhotoAnalysisRepository {
  final Future<PhotoAnalysis> Function() result;
  int calls = 0;
  int cancellations = 0;
  final emails = <String>[];
  FakePhotoRepository(this.result);
  @override
  Future<PhotoAnalysis> analyze(
      {required String scanId,
      required File imageFile,
      required String userEmail}) {
    calls++;
    emails.add(userEmail);
    return result();
  }

  @override
  void cancelPending() => cancellations++;

  // Keeps these tests offline; the comparison has its own tests.
  @override
  Future<PredictionCheck> checkPrediction(String scanId,
          {required String userEmail}) async =>
      const PredictionCheck.unavailable('service_error');
}

ScanModel scanForTest(
        {PhotoAnalysis? photo,
        String? imagePath,
        String? hash,
        String id = 'scan-a'}) =>
    ScanModel(
      id: id,
      disease: MockData.resolveDisease('Healthy'),
      predictedClass: 'Healthy',
      blockLabel: '',
      dateLabel: 'Today',
      timeAgo: '',
      confidence: 56.3,
      imagePath: imagePath,
      imageSha256: hash,
      photoAnalysis: photo,
    );

void main() {
  late Directory dir;
  late File image;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('palmsense_photo_test_');
    image = await File('${dir.path}/leaf.png').writeAsBytes(base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII='));
  });
  tearDown(() async => dir.delete(recursive: true));

  PhotoAnalysisRepository repository(http.Client Function() create,
          {Duration timeout = const Duration(seconds: 2),
          Future<String> Function()? discover}) =>
      PhotoAnalysisRepository(
          clientFactory: create,
          requestTimeout: timeout,
          discoverServer: discover ?? () async => 'http://localhost/api/v1');

  Future<void> show(WidgetTester tester, ScanModel scan,
      {PhotoAnalysisRepository? repo, bool arabic = false}) async {
    final language = LanguageCubit();
    if (arabic) language.select('Arabic');
    addTearDown(language.close);
    await tester.pumpWidget(BlocProvider.value(
        value: language,
        child: MaterialApp(
            home: ResultsScreen(
                scan: scan,
                userEmail: accountEmail,
                photoAnalysisRepository: repo))));
    await tester.pump();
  }

  test('ready explanation and image binding survive scan serialization', () {
    final scan = scanForTest(
        photo: PhotoAnalysis.fromJson(readyPhoto()), hash: 'image-hash');
    final restored = ScanModel.fromJson(jsonDecode(jsonEncode(scan.toJson())));
    expect(restored.imageSha256, 'image-hash');
    expect(restored.photoAnalysis!.toJson(), readyPhoto());
    expect(restored.confidence, 56.3);
  });

  test('malformed optional explanation does not discard classification', () {
    final data = scanForTest().toJson()
      ..['photoAnalysis'] = {'status': 'ready'};
    final restored = ScanModel.fromJson(data);
    expect(restored.confidence, 56.3);
    expect(restored.photoAnalysis!.reason, 'invalid_response');
    expect(restored.photoAnalysis!.observations, isEmpty);
  });

  test('rate limit wait survives serialization without changing classification',
      () {
    final scan = scanForTest(
        photo: PhotoAnalysis.fromJson({
      'status': 'unavailable',
      'reason': 'rate_limit',
      'retryAfterSeconds': 60,
      'retryAfterIsEstimate': true,
    }));
    final restored = ScanModel.fromJson(jsonDecode(jsonEncode(scan.toJson())));
    expect(restored.photoAnalysis!.retryAfterSeconds, 60);
    expect(restored.photoAnalysis!.retryAfterIsEstimate, isTrue);
    expect(restored.confidence, 56.3);
    for (final bad in [null, -1, 0, 86401, 1.5, '60', true]) {
      final result = PhotoAnalysis.fromJson({
        'status': 'unavailable',
        'reason': 'rate_limit',
        'retryAfterSeconds': bad,
        'retryAfterIsEstimate': true,
      });
      expect(result.reason, 'rate_limit');
      expect(result.retryAfterSeconds, isNull);
      expect(result.retryAfterIsEstimate, isFalse);
    }
  });

  test(
      'endpoint uploads photo with the account email and decodes both languages',
      () async {
    ApiSession.token = 'fixture-token';
    addTearDown(() => ApiSession.token = null);
    final repo = repository(() => MockClient((request) async {
          expect(request.url.path, '/api/v1/scans/scan-a/photo-analysis');
          expect(request.url.query, isEmpty);
          expect(request.method, 'POST');
          expect(request.headers['authorization'], 'Bearer fixture-token');
          expect(
              request.headers['content-type'], contains('multipart/form-data'));
          // The upload holds binary image bytes, so read it as Latin-1.
          expect(latin1.decode(request.bodyBytes),
              contains('name="userEmail"\r\n\r\n$accountEmail\r\n'));
          return http.Response.bytes(
              utf8.encode(jsonEncode(
                  {'status': 'success', 'photoAnalysis': readyPhoto()})),
              200);
        }));
    final result = await repo.analyze(
        scanId: 'scan-a', imageFile: image, userEmail: accountEmail);
    expect(result.isReady, isTrue);
    expect(result.summary!.ar, 'تظهر بقع بنية صغيرة.');
  });

  test('timeout covers discovery and prevents late upload', () async {
    final discovery = Completer<String>();
    var calls = 0;
    final client = ObservedClient((_) async {
      calls++;
      return http.StreamedResponse(const Stream.empty(), 200);
    });
    final repo = repository(() => client,
        discover: () => discovery.future,
        timeout: const Duration(milliseconds: 25));
    final result = await repo.analyze(
        scanId: 'scan-a', imageFile: image, userEmail: accountEmail);
    discovery.complete('http://localhost/api/v1');
    await Future<void>.delayed(Duration.zero);
    expect(result.reason, 'timeout');
    expect(client.closed, isTrue);
    expect(calls, 0);
  });

  test('timeout covers body and closes client without accepting late success',
      () async {
    final body = StreamController<List<int>>();
    final client =
        ObservedClient((_) async => http.StreamedResponse(body.stream, 200));
    final repo =
        repository(() => client, timeout: const Duration(milliseconds: 25));
    final result = await repo.analyze(
        scanId: 'scan-a', imageFile: image, userEmail: accountEmail);
    expect(result.reason, 'timeout');
    expect(client.closed, isTrue);
    body.add(utf8.encode(
        jsonEncode({'status': 'success', 'photoAnalysis': readyPhoto()})));
    await body.close();
    await Future<void>.delayed(Duration.zero);
    expect(result.isReady, isFalse);
  });

  test('cancellation closes client and rejects a later successful response',
      () async {
    final entered = Completer<void>();
    final response = Completer<http.StreamedResponse>();
    final client = ObservedClient((_) {
      entered.complete();
      return response.future;
    });
    final repo = repository(() => client);
    final pending = repo.analyze(
        scanId: 'scan-a', imageFile: image, userEmail: accountEmail);
    final expected =
        expectLater(pending, throwsA(isA<PhotoAnalysisCancelled>()));
    await entered.future;
    repo.cancelPending();
    await expected;
    expect(client.closed, isTrue);
    response.complete(http.StreamedResponse(
        Stream.value(utf8.encode(
            jsonEncode({'status': 'success', 'photoAnalysis': readyPhoto()}))),
        200));
    await Future<void>.delayed(Duration.zero);
  });

  test('failed and malformed responses never produce invented observations',
      () async {
    for (final status in [400, 404, 409, 429, 500]) {
      final repo = repository(
          () => MockClient((_) async => http.Response('{}', status)));
      final result = await repo.analyze(
          scanId: 'scan-a', imageFile: image, userEmail: accountEmail);
      expect(result.isReady, isFalse);
      expect(result.observations, isEmpty);
    }
    final repo =
        repository(() => MockClient((_) async => http.Response('{bad', 200)));
    expect(
        (await repo.analyze(
                scanId: 'scan-a', imageFile: image, userEmail: accountEmail))
            .reason,
        'invalid_response');
  });

  for (final arabic in [false, true]) {
    testWidgets(
        'cached explanation shows observations and locations in ${arabic ? 'Arabic' : 'English'} without request',
        (tester) async {
      final repo =
          FakePhotoRepository(() async => throw StateError('Must not request'));
      await show(
          tester, scanForTest(photo: PhotoAnalysis.fromJson(readyPhoto())),
          repo: repo, arabic: arabic);
      expect(find.text(arabic ? 'بقعة بنية ضيقة.' : 'A narrow brown patch.'),
          findsOneWidget);
      expect(
          find.textContaining(
              arabic ? 'الجانب الأيمن من الصورة.' : 'Right side of the photo.'),
          findsOneWidget);
      expect(
          find.text(arabic
              ? 'العلامات الظاهرة لا تؤكد اللفحة السوداء.'
              : 'The visible signs do not confirm Black Scorch.'),
          findsOneWidget);
      expect(repo.calls, 0);
      expect(find.text('56.3%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('history with no image does not start an online request',
      (tester) async {
    final repo =
        FakePhotoRepository(() async => throw StateError('Must not request'));
    await show(tester, scanForTest(hash: 'image-hash'), repo: repo);
    expect(repo.calls, 0);
    expect(
        find.textContaining('original image is unavailable'), findsOneWidget);
    expect(find.text('56.3%'), findsOneWidget);
  });

  testWidgets(
      'fresh scan displays classification while explanation loads and keeps it on failure',
      (tester) async {
    final pending = Completer<PhotoAnalysis>();
    final repo = FakePhotoRepository(() => pending.future);
    await show(tester, scanForTest(imagePath: image.path, hash: 'image-hash'),
        repo: repo);
    expect(find.text('56.3%'), findsOneWidget);
    expect(
        find.textContaining('Looking at the visible details'), findsOneWidget);
    expect(repo.calls, 1);
    expect(repo.emails, [accountEmail]);
    pending.complete(const PhotoAnalysis.unavailable('not_configured'));
    await tester.pump();
    expect(find.textContaining('not available yet'), findsOneWidget);
    expect(find.text('56.3%'), findsOneWidget);
    expect(find.text('Retry analysis'), findsNothing);
    expect(find.text('A narrow brown patch.'), findsNothing);
  });

  for (final arabic in [false, true]) {
    testWidgets(
        'project access restriction is explained without retry ($arabic)',
        (tester) async {
      final repo = FakePhotoRepository(
          () async => const PhotoAnalysis.unavailable('project_restricted'));
      await show(tester, scanForTest(imagePath: image.path, hash: 'image-hash'),
          repo: repo, arabic: arabic);
      await tester.pump();
      expect(
          find.textContaining(arabic
              ? 'خدمة التحليل رفضت الوصول'
              : 'analysis service has denied access'),
          findsOneWidget);
      expect(find.text('56.3%'), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsNothing);
      expect(repo.calls, 1);
    });
  }

  testWidgets('retry is explicit and can recover without changing classifier',
      (tester) async {
    var attempts = 0;
    final repo = FakePhotoRepository(() async => ++attempts == 1
        ? const PhotoAnalysis.unavailable('rate_limit')
        : PhotoAnalysis.fromJson(readyPhoto()));
    await show(tester, scanForTest(imagePath: image.path, hash: 'image-hash'),
        repo: repo);
    await tester.pump();
    expect(repo.calls, 1);
    final retry = find.text('Retry analysis');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pump();
    expect(repo.calls, 2);
    expect(find.text('A narrow brown patch.'), findsOneWidget);
    expect(find.text('56.3%'), findsOneWidget);
  });

  for (final arabic in [false, true]) {
    testWidgets(
        'invalid reply has a distinct message and only retries on tap ($arabic)',
        (tester) async {
      var attempts = 0;
      final repo = FakePhotoRepository(() async => ++attempts == 1
          ? const PhotoAnalysis.unavailable('invalid_response')
          : PhotoAnalysis.fromJson(readyPhoto()));
      await show(tester, scanForTest(imagePath: image.path, hash: 'image-hash'),
          repo: repo, arabic: arabic);
      await tester.pump();
      expect(
          find.textContaining(arabic
              ? 'أرسلت ردًا لم نتمكن من عرضه'
              : 'returned an answer we could not use'),
          findsOneWidget);
      expect(find.text('56.3%'), findsOneWidget);
      expect(find.textContaining('usage limit'), findsNothing);
      await tester.pump(const Duration(minutes: 2));
      expect(repo.calls, 1);
      final retry = find.byIcon(Icons.refresh);
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pump();
      expect(repo.calls, 2);
      expect(
          find.textContaining(arabic
              ? 'أرسلت ردًا لم نتمكن من عرضه'
              : 'returned an answer we could not use'),
          findsNothing);
      expect(find.text('56.3%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('leaving result cancels work and ignores late response',
      (tester) async {
    final pending = Completer<PhotoAnalysis>();
    final repo = FakePhotoRepository(() => pending.future);
    await show(tester, scanForTest(imagePath: image.path, hash: 'image-hash'),
        repo: repo);
    await tester.pumpWidget(const MaterialApp(home: Text('Next page')));
    expect(repo.cancellations, greaterThan(0));
    pending.complete(PhotoAnalysis.fromJson(readyPhoto()));
    await tester.pump();
    expect(find.text('Next page'), findsOneWidget);
    expect(find.text('A narrow brown patch.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final arabic in [false, true]) {
    testWidgets(
        'quota wait blocks taps and never retries automatically ($arabic)',
        (tester) async {
      var attempts = 0;
      final repo = FakePhotoRepository(() async => ++attempts == 1
          ? const PhotoAnalysis.unavailable('rate_limit',
              retryAfterSeconds: 3, retryAfterIsEstimate: true)
          : PhotoAnalysis.fromJson(readyPhoto()));
      await show(tester, scanForTest(imagePath: image.path, hash: 'image-hash'),
          repo: repo, arabic: arabic);
      await tester.pump();
      final retry = find.widgetWithIcon(TextButton, Icons.refresh);
      await tester.ensureVisible(retry);
      expect(tester.widget<TextButton>(retry).onPressed, isNull);
      expect(find.textContaining(arabic ? 'انتظر 3 ثانية' : 'Wait 3 seconds'),
          findsOneWidget);
      expect(
          find.textContaining(
              arabic ? 'مدة انتظار احتياطية' : 'suggested pause'),
          findsOneWidget);
      await tester.tap(retry);
      await tester.pump(const Duration(seconds: 2));
      expect(repo.calls, 1);
      expect(tester.widget<TextButton>(retry).onPressed, isNull);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.widget<TextButton>(retry).onPressed, isNotNull);
      await tester.pump(const Duration(seconds: 10));
      expect(repo.calls, 1);
      expect(find.text('56.3%'), findsOneWidget);
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pump();
      expect(repo.calls, 2);
      expect(find.text('56.3%'), findsOneWidget);
      // The explanation's retry is gone; the comparison panel has its own.
      expect(
          find.descendant(
              of: find.byKey(const Key('photo-analysis-panel')),
              matching: find.byIcon(Icons.refresh)),
          findsNothing);
    });
  }

  testWidgets('leaving during quota wait cancels timer without a new request',
      (tester) async {
    final repo = FakePhotoRepository(() async =>
        const PhotoAnalysis.unavailable('rate_limit', retryAfterSeconds: 60));
    await show(tester, scanForTest(imagePath: image.path, hash: 'image-hash'),
        repo: repo);
    await tester.pump();
    await tester.pumpWidget(const MaterialApp(home: Text('Next page')));
    await tester.pump(const Duration(seconds: 90));
    expect(repo.calls, 1);
    expect(tester.takeException(), isNull);
  });

  for (final assessment in [('no', 'adequate'), ('yes', 'unusable')]) {
    testWidgets(
        'unsuitable image ${assessment.$1}/${assessment.$2} has warning above classifier',
        (tester) async {
      await show(
          tester,
          scanForTest(
              photo: PhotoAnalysis.fromJson(
                  readyPhoto(leaf: assessment.$1, quality: assessment.$2))));
      final warning = find.byKey(const Key('unsuitable-photo-warning'));
      expect(warning, findsOneWidget);
      expect(tester.getTopLeft(warning).dy,
          lessThan(tester.getTopLeft(find.text('MODEL PREDICTION')).dy));
      expect(find.textContaining('Do not rely on the classification below'),
          findsOneWidget);
      expect(find.text('56.3%'), findsOneWidget);
    });
  }

  test('the date palm answer is kept, and only a clear "no" warns', () {
    final other = PhotoAnalysis.fromJson(readyPhoto(datePalm: 'no'));
    expect(other.notDatePalm, isTrue);
    expect((other.toJson()['imageAssessment'] as Map)['datePalm'], 'no');
    for (final answer in ['yes', 'uncertain', null]) {
      expect(PhotoAnalysis.fromJson(readyPhoto(datePalm: answer)).notDatePalm,
          isFalse);
    }
    // An unsuitable photo already has its own warning.
    expect(
        PhotoAnalysis.fromJson(readyPhoto(leaf: 'no', datePalm: 'no'))
            .notDatePalm,
        isFalse);
    expect(
        (PhotoAnalysis.fromJson(readyPhoto()).toJson()['imageAssessment']
                as Map)
            .containsKey('datePalm'),
        isFalse);
    expect(() => PhotoAnalysis.fromJson(readyPhoto(datePalm: 'maybe')),
        throwsFormatException);
  });

  for (final arabic in [false, true]) {
    testWidgets(
        'a photo of another plant is warned about above classifier ($arabic)',
        (tester) async {
      await show(
          tester,
          scanForTest(
              photo: PhotoAnalysis.fromJson(readyPhoto(datePalm: 'no'))),
          arabic: arabic);
      final warning = find.byKey(const Key('not-date-palm-warning'));
      expect(warning, findsOneWidget);
      expect(find.byKey(const Key('unsuitable-photo-warning')), findsNothing);
      expect(
          tester.getTopLeft(warning).dy,
          lessThan(tester
              .getTopLeft(
                  find.text(arabic ? 'توقع الموديل' : 'MODEL PREDICTION'))
              .dy));
      expect(
          find.textContaining(arabic
              ? 'لا تبدو هذه الصورة لنخلة تمر'
              : 'This photo does not look like a date palm'),
          findsOneWidget);
      expect(find.text('56.3%'), findsOneWidget);
    });
  }

  testWidgets('no plant warning for a date palm or an older description',
      (tester) async {
    for (final answer in ['yes', 'uncertain', null]) {
      await show(
          tester,
          scanForTest(
              photo: PhotoAnalysis.fromJson(readyPhoto(datePalm: answer))));
      expect(find.byKey(const Key('not-date-palm-warning')), findsNothing);
    }
  });
}
