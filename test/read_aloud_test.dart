import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/data/models/disease_model.dart';
import 'package:palmsense/data/models/photo_analysis_model.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/repositories/device_speech.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/logic/read_aloud/read_aloud_cubit.dart';
import 'package:palmsense/presentation/scan/results_screen.dart';

/// Records what the phone would say; each line lasts until [finishLine].
class FakeSpeech implements DeviceSpeech {
  bool hasVoice = true;
  final languages = <bool>[];
  final spoken = <String>[];
  int stops = 0;
  Completer<bool>? _line;

  @override
  Future<bool> useLanguage({required bool arabic}) async {
    languages.add(arabic);
    return hasVoice;
  }

  @override
  Future<bool> speak(String line) {
    spoken.add(line);
    return (_line = Completer<bool>()).future;
  }

  /// Ends the current line as if the phone read it to the end.
  void finishLine() {
    final line = _line;
    if (line != null && !line.isCompleted) line.complete(true);
  }

  @override
  Future<void> stop() async {
    stops++;
    final line = _line;
    if (line != null && !line.isCompleted) line.complete(false);
  }
}

Map<String, dynamic> photo({String leaf = 'yes'}) => {
      'status': 'ready',
      'schemaVersion': 1,
      'provider': 'groq',
      'model': 'test-model',
      'imageAssessment': {'leafVisible': leaf, 'quality': 'adequate'},
      'summary': {
        'en': 'Dark spots on green leaflets.',
        'ar': 'بقع داكنة على الوريقات.'
      },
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

const probabilities = [
  DifferentialResult(name: '4. Black Scorch', confidence: 87.7),
  DifferentialResult(name: 'Healthy sample', confidence: 12.3),
  // Listed at 0% for older apps only; the card leaves it out.
  DifferentialResult(name: '7. Rachis Blight', confidence: 0.0),
];

ScanModel scan({String leaf = 'yes'}) => ScanModel(
      id: 'scan-a',
      disease: ScanModel.classifierDisease('Black Scorch', probabilities),
      predictedClass: '4. Black Scorch',
      blockLabel: '',
      dateLabel: 'Today',
      timeAgo: '',
      confidence: 87.7,
      modelProbabilities: probabilities,
      modelAnswers: const [
        ModelAnswer(
            model: 'Vision Transformer (ViT-B/16)',
            label: 'Black Scorch',
            confidence: 95.0),
        ModelAnswer(
            model: 'CNN + SVM (ResNet-50 + SVM)',
            label: 'Healthy',
            confidence: 61.24),
      ],
      photoAnalysis: PhotoAnalysis.fromJson(photo(leaf: leaf)),
      predictionCheck: leaf == 'yes'
          ? PredictionCheck.fromJson({
              'status': 'ready',
              'schemaVersion': 1,
              'verdict': 'partly_consistent',
              'reason': {
                'en': 'Spots are described, but no blackened scorch.',
                'ar': 'توجد بقع، لكن لا يوجد احتراق أسود.',
              },
            })
          : null,
    );

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceSpeech', () {
    const channel = MethodChannel('flutter_tts');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    /// Answers the plugin like a phone whose default engine has
    /// [defaultVoices] and whose Google engine has [googleVoices]; returns
    /// every call it receives.
    List<MethodCall> phone(
        {required Set<String> defaultVoices,
        Set<String> googleVoices = const {},
        List<String> engines = const [
          'com.samsung.SMT',
          'com.google.android.tts'
        ]}) {
      final calls = <MethodCall>[];
      var onGoogle = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'setEngine':
            onGoogle = true;
          case 'setLanguage':
            final voices = onGoogle ? googleVoices : defaultVoices;
            return voices.contains(call.arguments) ? 1 : 0;
          case 'getDefaultEngine':
            return 'com.samsung.SMT';
          case 'getEngines':
            return engines;
        }
        return 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      return calls;
    }

    Iterable<Object?> sent(List<MethodCall> calls, String method) => calls
        .where((call) => call.method == method)
        .map((call) => call.arguments);

    test('Arabic keeps the normal speed and English is a little slower',
        () async {
      final calls = phone(defaultVoices: {'ar', 'en-US'});
      final speech = DeviceSpeech();

      expect(await speech.useLanguage(arabic: true), isTrue);
      expect(sent(calls, 'setSpeechRate').last, 0.5);
      expect(await speech.useLanguage(arabic: false), isTrue);
      expect(sent(calls, 'setSpeechRate').last, 0.45);
      expect(sent(calls, 'setEngine'), isEmpty);
    });

    test("uses Google's engine when the phone's engine has no Arabic",
        () async {
      final calls =
          phone(defaultVoices: {'en-US'}, googleVoices: {'ar', 'en-US'});

      expect(await DeviceSpeech().useLanguage(arabic: true), isTrue);
      expect(sent(calls, 'setEngine'), ['com.google.android.tts']);
      expect(sent(calls, 'setSpeechRate').last, 0.5);
    });

    test('reports no voice when no engine has the language', () async {
      final calls =
          phone(defaultVoices: {'en-US'}, engines: ['com.samsung.SMT']);

      expect(await DeviceSpeech().useLanguage(arabic: true), isFalse);
      expect(sent(calls, 'setSpeechRate'), isEmpty);
    });
  });

  group('ReadAloudCubit', () {
    test('reads a card line by line in its language, then falls silent',
        () async {
      final speech = FakeSpeech();
      final cubit = ReadAloudCubit(speech: speech);
      addTearDown(cubit.close);

      expect(await cubit.toggle('card', ['A', 'B'], arabic: true), isTrue);
      expect(cubit.state, 'card');
      expect(speech.languages, [true]);
      expect(speech.spoken, ['A']);

      speech.finishLine();
      await settle();
      expect(speech.spoken, ['A', 'B']);
      expect(cubit.state, 'card');

      speech.finishLine();
      await settle();
      expect(cubit.state, isNull);
    });

    test('a second tap stops, and another card takes over', () async {
      final speech = FakeSpeech();
      final cubit = ReadAloudCubit(speech: speech);
      addTearDown(cubit.close);

      await cubit.toggle('a', ['A1', 'A2'], arabic: false);
      await cubit.toggle('b', ['B1'], arabic: true);
      await settle();
      expect(cubit.state, 'b');
      expect(speech.stops, 1);
      expect(speech.spoken, ['A1', 'B1']);

      await cubit.toggle('b', ['B1'], arabic: true);
      await settle();
      expect(cubit.state, isNull);
      expect(speech.stops, 2);
      expect(speech.spoken, ['A1', 'B1']);
    });

    test('without a voice for the language nothing is read', () async {
      final speech = FakeSpeech()..hasVoice = false;
      final cubit = ReadAloudCubit(speech: speech);
      addTearDown(cubit.close);

      expect(await cubit.toggle('card', ['A'], arabic: true), isFalse);
      expect(cubit.state, isNull);
      expect(speech.spoken, isEmpty);
    });

    test('closing stops what is being read', () async {
      final speech = FakeSpeech();
      final cubit = ReadAloudCubit(speech: speech);
      await cubit.toggle('card', ['A', 'B'], arabic: false);
      await cubit.close();
      expect(speech.stops, 1);

      final idle = FakeSpeech();
      await ReadAloudCubit(speech: idle).close();
      expect(idle.stops, 0);
    });
  });

  group('Results screen listen buttons', () {
    Future<FakeSpeech> show(WidgetTester tester,
        {bool arabic = false, String leaf = 'yes'}) async {
      final speech = FakeSpeech();
      final language = LanguageCubit();
      if (arabic) await language.select('Arabic');
      addTearDown(language.close);
      await tester.pumpWidget(BlocProvider.value(
          value: language,
          child: MaterialApp(
              home: ResultsScreen(
                  scan: scan(leaf: leaf),
                  userEmail: 'farmer@example.com',
                  speech: speech))));
      return speech;
    }

    Future<void> tapListen(WidgetTester tester, String card) async {
      final button = find.byKey(Key('listen-$card'));
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
    }

    /// Lets the fake read the card to the end and returns every line.
    Future<List<String>> readAll(WidgetTester tester, FakeSpeech speech) async {
      var count = -1;
      while (speech.spoken.length != count) {
        count = speech.spoken.length;
        speech.finishLine();
        await tester.pump();
      }
      return speech.spoken;
    }

    testWidgets('every card of the result has a listen button', (tester) async {
      await show(tester);
      for (final card in [
        'prediction',
        'photo-analysis',
        'prediction-check',
        'probabilities',
        'model-answers',
        'general-information',
      ]) {
        expect(find.byKey(Key('listen-$card')), findsOneWidget, reason: card);
      }
      expect(find.byKey(const Key('listen-unsuitable-warning')), findsNothing);
    });

    testWidgets('the unsuitable-photo warning can be heard too',
        (tester) async {
      final speech = await show(tester, leaf: 'no');
      await tapListen(tester, 'unsuitable-warning');
      expect(await readAll(tester, speech), [
        'This photo is unsuitable for assessing leaf disease: a leaf is not visible or the image cannot be assessed. Do not rely on the classification below, including a Healthy prediction. Take a clear leaf photo and scan again.'
      ]);
    });

    testWidgets(
        'the prediction card reads what it shows, then offers to listen again',
        (tester) async {
      final speech = await show(tester);
      final button = find.byKey(const Key('listen-prediction'));
      await tapListen(tester, 'prediction');
      expect(speech.languages, [false]);
      expect(
          find.descendant(
              of: button, matching: find.byIcon(Icons.stop_rounded)),
          findsOneWidget);

      expect(await readAll(tester, speech), [
        'Model prediction',
        'Black Scorch',
        'Model confidence: 87.7%',
        'This is a model prediction, not a confirmed diagnosis. Confidence is not the percentage of leaf damage. Disease severity is not measured.',
      ]);
      expect(
          find.descendant(
              of: button, matching: find.byIcon(Icons.volume_up_rounded)),
          findsOneWidget);
    });

    testWidgets('Arabic cards are read in their order with the Arabic voice',
        (tester) async {
      final speech = await show(tester, arabic: true);
      await tapListen(tester, 'photo-analysis');
      expect(speech.languages, [true]);
      expect(await readAll(tester, speech), [
        'التحليل البصري للصورة',
        'وصف تلقائي للعلامات الظاهرة في الصورة وتفسير تقديري لها؛ لا يؤكد تشخيص المرض.',
        'ملخص الصورة',
        'بقع داكنة على الوريقات.',
        'العلامات الظاهرة ومواقعها التقريبية',
        'بقع داكنة.',
        'الموقع التقريبي: المنتصف.',
        'ماذا قد تعني هذه العلامات؟',
        'ضرر موضعي.',
        'ما الذي لا يمكن تأكيده من الصورة؟',
        'صورة واحدة فقط.',
        'الخطوات التالية المقترحة',
        'التقط صورة أقرب.',
      ]);
    });

    testWidgets('the comparison and probability cards read their results',
        (tester) async {
      final speech = await show(tester);
      await tapListen(tester, 'prediction-check');
      expect(await readAll(tester, speech), [
        'Does the photo match the model result?',
        'Some visible signs match the model result: Black Scorch',
        'Spots are described, but no blackened scorch.',
        'Compares the visual analysis of this photo with the typical signs of the predicted disease. It is not a confirmed diagnosis.',
      ]);

      speech.spoken.clear();
      await tapListen(tester, 'probabilities');
      expect(await readAll(tester, speech),
          ['Model probabilities', 'Black Scorch: 87.7%', 'Healthy: 12.3%']);
      expect(find.text('Rachis Blight'), findsNothing);
    });

    testWidgets("each model's answer is shown and read", (tester) async {
      final speech = await show(tester);
      await tapListen(tester, 'model-answers');
      expect(await readAll(tester, speech), [
        "Each model's answer",
        'Vision Transformer (ViT-B/16): Black Scorch, 95.0%',
        'CNN + SVM (ResNet-50 + SVM): Healthy, 61.2%',
        'Each model predicts on its own; the result above is the average of their probabilities.',
      ]);
      final card = find.byKey(const Key('model-answers'));
      expect(
          find.descendant(
              of: card, matching: find.text('CNN + SVM (ResNet-50 + SVM)')),
          findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('61.2%')),
          findsOneWidget);
    });

    testWidgets("Arabic answers use the Arabic class names", (tester) async {
      final speech = await show(tester, arabic: true);
      await tapListen(tester, 'model-answers');
      final lines = await readAll(tester, speech);
      expect(lines.first, 'إجابة كل موديل');
      expect(lines[1], 'Vision Transformer (ViT-B/16): اللفحة السوداء، 95.0%');
    });

    testWidgets('general information includes the disease description',
        (tester) async {
      final speech = await show(tester);
      await tapListen(tester, 'general-information');
      final lines = await readAll(tester, speech);
      expect(lines.first, 'General information and care');
      expect(lines, contains(scan().disease.descriptionEn));
      expect(lines.last, startsWith('If you see spots'));
    });

    testWidgets('tells the farmer when the phone has no voice', (tester) async {
      final speech = await show(tester, arabic: true);
      speech.hasVoice = false;
      await tapListen(tester, 'prediction');
      await tester.pump();
      expect(find.textContaining('لا يوجد صوت عربي'), findsOneWidget);
      expect(speech.spoken, isEmpty);
    });

    testWidgets('leaving the result stops the reading', (tester) async {
      final speech = await show(tester);
      await tapListen(tester, 'prediction');
      expect(speech.spoken, isNotEmpty);
      await tester.pumpWidget(const SizedBox());
      expect(speech.stops, 1);
    });
  });
}
