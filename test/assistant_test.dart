import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:palmsense/core/constants/api_constants.dart';
import 'package:palmsense/core/widgets/app_bottom_nav_bar.dart';
import 'package:palmsense/data/models/chat_message.dart';
import 'package:palmsense/data/models/weather_model.dart';
import 'package:palmsense/data/repositories/assistant_repository.dart';
import 'package:palmsense/data/repositories/device_listening.dart';
import 'package:palmsense/data/repositories/device_speech.dart';
import 'package:palmsense/logic/assistant/assistant_cubit.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/presentation/assistant/assistant_screen.dart';

/// Each question waits until the test answers or fails it.
class FakeAssistant extends AssistantRepository {
  final conversations = <List<ChatMessage>>[];
  final weathers = <WeatherModel?>[];
  final languages = <bool>[];
  final _replies = <Completer<AssistantReply>>[];

  @override
  Future<AssistantReply> ask(List<ChatMessage> conversation,
      {required bool arabic, WeatherModel? weather}) {
    weathers.add(weather);
    conversations.add(List.of(conversation));
    languages.add(arabic);
    final reply = Completer<AssistantReply>();
    _replies.add(reply);
    return reply.future;
  }

  void answer(String text) =>
      _replies.last.complete(AssistantReply.ready(text));

  void fail(String reason, {int? wait}) => _replies.last
      .complete(AssistantReply.unavailable(reason, retryAfterSeconds: wait));
}

/// Hears whatever the test says, until the test pauses.
class FakeListening implements DeviceListening {
  bool available = true;
  final languages = <bool>[];
  int cancels = 0;
  void Function(String words)? _onWords;
  void Function()? _onDone;

  @override
  Future<bool> start(
      {required bool arabic,
      required void Function(String words) onWords,
      required void Function() onDone}) async {
    languages.add(arabic);
    if (!available) return false;
    _onWords = onWords;
    _onDone = onDone;
    return true;
  }

  void hear(String words) => _onWords?.call(words);

  /// The farmer stops speaking.
  void pause() {
    final done = _onDone;
    _onDone = null;
    done?.call();
  }

  @override
  Future<void> stop() async => pause();

  @override
  Future<void> cancel() async {
    cancels++;
    _onDone = null;
  }
}

/// Records what the phone would say; each line lasts until it is stopped.
class FakeSpeech implements DeviceSpeech {
  final languages = <bool>[];
  final spoken = <String>[];
  int stops = 0;
  Completer<bool>? _line;

  @override
  Future<bool> useLanguage({required bool arabic}) async {
    languages.add(arabic);
    return true;
  }

  @override
  Future<bool> speak(String line) {
    spoken.add(line);
    return (_line = Completer<bool>()).future;
  }

  @override
  Future<void> stop() async {
    stops++;
    final line = _line;
    if (line != null && !line.isCompleted) line.complete(false);
  }
}

List<ChatMessage> turns(int count) => [
      for (var index = 0; index < count; index++)
        ChatMessage(fromFarmer: index.isEven, text: 'turn $index'),
    ];

void main() {
  group('AssistantRepository', () {
    tearDown(() => ApiSession.token = null);

    AssistantRepository repository(MockClient client,
            {Duration timeout = const Duration(seconds: 5)}) =>
        AssistantRepository(
            clientFactory: () => client,
            discoverServer: () async => 'http://server/api/v1',
            requestTimeout: timeout);

    test('sends the latest turns with the sign-in token and returns the reply',
        () async {
      ApiSession.token = 'session-token';
      late http.Request sent;
      final client = MockClient((request) async {
        sent = request;
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'status': 'success',
              'assistant': {'status': 'ready', 'reply': '  صوّر الورقة  '}
            })),
            200);
      });

      final reply = await repository(client).ask(turns(15), arabic: true);

      expect(reply.text, 'صوّر الورقة');
      expect(sent.url.toString(), 'http://server/api/v1/assistant/chat');
      expect(sent.headers['Authorization'], 'Bearer session-token');
      final body = jsonDecode(sent.body) as Map<String, dynamic>;
      expect(body['language'], 'ar');
      expect(body['utcOffsetMinutes'], DateTime.now().timeZoneOffset.inMinutes);
      expect(body.containsKey('weather'), isFalse);
      final messages = body['messages'] as List;
      expect(messages, hasLength(AssistantRepository.maxTurns));
      expect(messages.first, {'role': 'assistant', 'text': 'turn 3'});
      expect(messages.last, {'role': 'user', 'text': 'turn 14'});
    });

    test('turns every other answer into a reason', () async {
      Future<AssistantReply> answer(int status, Object body) =>
          repository(MockClient((_) async => http.Response(
                  body is String ? body : jsonEncode(body), status)))
              .ask(turns(1), arabic: false);

      final busy = await answer(200, {
        'status': 'success',
        'assistant': {
          'status': 'unavailable',
          'reason': 'rate_limit',
          'retryAfterSeconds': 30
        }
      });
      expect(busy.reason, 'rate_limit');
      expect(busy.retryAfterSeconds, 30);
      expect((await answer(401, {})).reason, 'signed_out');
      expect((await answer(422, {})).reason, 'service_error');
      expect((await answer(200, 'not json')).reason, 'invalid_response');
      expect(
          (await answer(200, {
            'status': 'success',
            'assistant': {'status': 'ready', 'reply': ' '}
          }))
              .reason,
          'invalid_response');
    });

    test('sends the weather Home shows, without the place name', () async {
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(
            jsonEncode({
              'status': 'success',
              'assistant': {'status': 'ready', 'reply': 'Dry and sunny.'}
            }),
            200);
      });
      const weather = WeatherModel(
          cityName: 'Private Town',
          tempC: 31.5,
          humidity: 40,
          conditionText: 'Clear sky',
          conditionIcon: '01d',
          windKph: 12.0);
      await repository(client).ask(turns(1), arabic: false, weather: weather);
      expect(bodies.single['weather'], {
        'tempC': 31.5,
        'humidity': 40,
        'windKph': 12.0,
        'condition': 'Clear sky',
        'riskLevel': 'Low Fungal Risk',
        'advice': weather.actionRecommendationEn,
      });
      expect(jsonEncode(bodies.single), isNot(contains('Private Town')));

      // Values the server would refuse are left out rather than sent.
      await repository(client).ask(turns(1),
          arabic: false,
          weather: const WeatherModel(
              cityName: '',
              tempC: 30,
              humidity: 150,
              conditionText: '',
              conditionIcon: '',
              windKph: 5));
      expect(bodies.last.containsKey('weather'), isFalse);
    });

    test('a reply that never comes ends as a timeout', () async {
      final reply = await repository(
              MockClient((_) => Completer<http.Response>().future),
              timeout: const Duration(milliseconds: 20))
          .ask(turns(1), arabic: false);
      expect(reply.reason, 'timeout');
    });
  });

  group('AssistantCubit', () {
    late FakeAssistant assistant;
    late FakeListening listening;
    late AssistantCubit cubit;

    setUp(() {
      assistant = FakeAssistant();
      listening = FakeListening();
      cubit = AssistantCubit(repository: assistant, listening: listening);
    });
    tearDown(() => cubit.close());

    test('a typed question waits for its reply, then shows it', () async {
      final asked = cubit.ask('  How do I scan?  ', arabic: false);
      expect(cubit.state.waiting, isTrue);
      expect(cubit.state.messages.single.text, 'How do I scan?');

      assistant.answer('Tap Scan.');
      await asked;
      expect(cubit.state.waiting, isFalse);
      expect(cubit.state.messages.map((message) => message.text),
          ['How do I scan?', 'Tap Scan.']);
      expect(cubit.state.messages.last.fromFarmer, isFalse);
      expect(cubit.state.replyToRead, isNull);
      expect(assistant.languages, [false]);
    });

    test('a question without a reply can be asked again', () async {
      final asked = cubit.ask('Hello', arabic: true);
      assistant.fail('rate_limit', wait: 30);
      await asked;
      expect(cubit.state.problem, 'rate_limit');
      expect(cubit.state.retryAfterSeconds, 30);
      expect(cubit.state.messages, hasLength(1));

      final retried = cubit.retry(arabic: true);
      expect(cubit.state.problem, isNull);
      assistant.answer('أهلًا');
      await retried;
      expect(assistant.conversations.map((sent) => sent.length), [1, 1]);
      expect(cubit.state.messages.map((message) => message.text),
          ['Hello', 'أهلًا']);
    });

    test(
        'a spoken question is sent when the farmer pauses, and its reply is '
        'marked to be read aloud', () async {
      expect(await cubit.startListening(arabic: true), isTrue);
      expect(cubit.state.listening, isTrue);
      listening.hear('ازاي أصور');
      expect(cubit.state.heard, 'ازاي أصور');

      listening.pause();
      expect(cubit.state.listening, isFalse);
      expect(cubit.state.heard, isEmpty);
      expect(assistant.conversations.single.single.text, 'ازاي أصور');
      expect(listening.languages, [true]);

      assistant.answer('صوّر الورقة في ضوء النهار.');
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.replyToRead, 1);
    });

    test('silence sends nothing, and a phone that cannot listen says so',
        () async {
      await cubit.startListening(arabic: false);
      listening.pause();
      expect(assistant.conversations, isEmpty);

      listening.available = false;
      expect(await cubit.startListening(arabic: false), isFalse);
      expect(cubit.state.listening, isFalse);
    });

    test('each question carries the weather Home shows at that moment',
        () async {
      WeatherModel? shown;
      final withWeather = AssistantCubit(
          repository: assistant, listening: listening, weather: () => shown);
      addTearDown(withWeather.close);

      final first = withWeather.ask('Is it humid?', arabic: false);
      assistant.answer('No weather yet.');
      await first;
      shown = const WeatherModel(
          cityName: 'Town',
          tempC: 28,
          humidity: 75,
          conditionText: 'Cloudy',
          conditionIcon: '',
          windKph: 9);
      final second = withWeather.ask('And now?', arabic: false);
      assistant.answer('Humid.');
      await second;
      expect(assistant.weathers, [null, shown]);
    });

    test('a new conversation drops the old one and its late reply', () async {
      final asked = cubit.ask('Hello', arabic: false);
      await cubit.clear();
      assistant.answer('Too late');
      await asked;
      expect(cubit.state.messages, isEmpty);
      expect(cubit.state.waiting, isFalse);
    });
  });

  group('AssistantScreen', () {
    late FakeAssistant assistant;
    late FakeListening listening;
    late FakeSpeech speech;

    Future<void> show(WidgetTester tester) async {
      assistant = FakeAssistant();
      listening = FakeListening();
      speech = FakeSpeech();
      final language = LanguageCubit();
      addTearDown(language.close);
      await tester.pumpWidget(BlocProvider.value(
          value: language,
          child: MaterialApp(
              home: AssistantScreen(
                  repository: assistant,
                  listening: listening,
                  speech: speech))));
    }

    testWidgets(
        'a suggested question starts the conversation, and the reply '
        'can be heard', (tester) async {
      await show(tester);
      expect(find.textContaining('not a diagnosis'), findsOneWidget);

      await tester.tap(find.text('How do I take a good leaf photo?'));
      await tester.pump();
      expect(find.text('Preparing an answer…'), findsOneWidget);
      expect(assistant.conversations.single.single.text,
          'How do I take a good leaf photo?');

      assistant.answer('Use daylight.\nHold the phone close.');
      await tester.pump();
      expect(find.text('Use daylight.\nHold the phone close.'), findsOneWidget);
      expect(speech.spoken, isEmpty);

      await tester.tap(find.byKey(const Key('listen-chat-1')));
      await tester.pump();
      expect(speech.languages, [false]);
      expect(speech.spoken, ['Use daylight.']);
    });

    testWidgets('a typed question goes with the send button', (tester) async {
      await show(tester);
      await tester.enterText(
          find.byKey(const Key('assistant-input')), 'What is Leaf Spots?');
      await tester.tap(find.byKey(const Key('assistant-send')));
      await tester.pump();
      expect(assistant.conversations.single.single.text, 'What is Leaf Spots?');
      expect(
          find.widgetWithText(TextField, 'What is Leaf Spots?'), findsNothing);
    });

    testWidgets('a spoken question is answered aloud', (tester) async {
      await show(tester);
      await tester.tap(find.byKey(const Key('assistant-microphone')));
      await tester.pump();
      listening.hear('What is Black Scorch');
      await tester.pump();
      expect(find.widgetWithText(TextField, 'What is Black Scorch'),
          findsOneWidget);

      listening.pause();
      await tester.pump();
      expect(
          assistant.conversations.single.single.text, 'What is Black Scorch');

      assistant.answer('It leaves black, burnt-looking lesions.');
      await tester.pump();
      await tester.pump();
      expect(speech.languages, [false]);
      expect(speech.spoken, ['It leaves black, burnt-looking lesions.']);

      // Speaking again first silences the phone's own voice.
      await tester.tap(find.byKey(const Key('assistant-microphone')));
      await tester.pump();
      expect(speech.stops, 1);
      expect(listening.languages, [false, false]);
    });

    testWidgets('a busy assistant offers to try again', (tester) async {
      await show(tester);
      await tester.tap(find.text('What does model confidence mean?'));
      await tester.pump();
      assistant.fail('rate_limit', wait: 20);
      await tester.pump();
      expect(find.textContaining('Try again in 20 seconds'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Try again'));
      await tester.pump();
      expect(assistant.conversations, hasLength(2));
      expect(find.byKey(const Key('assistant-problem')), findsNothing);
    });

    testWidgets('the microphone explains when the phone cannot listen',
        (tester) async {
      await show(tester);
      listening.available = false;
      await tester.tap(find.byKey(const Key('assistant-microphone')));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('cannot listen'), findsOneWidget);
    });

    testWidgets('leaving the screen stops listening', (tester) async {
      await show(tester);
      await tester.tap(find.byKey(const Key('assistant-microphone')));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      expect(listening.cancels, 1);
    });
  });

  testWidgets('the bottom bar opens the assistant', (tester) async {
    final language = LanguageCubit();
    addTearDown(language.close);
    var opened = 0;
    Future<void> bar({VoidCallback? onAssistantTap}) =>
        tester.pumpWidget(BlocProvider.value(
            value: language,
            child: MaterialApp(
                home: Scaffold(
                    bottomNavigationBar: AppBottomNavBar(
                        currentIndex: 0,
                        onTabSelected: (_) {},
                        onScanTap: () {},
                        onAssistantTap: onAssistantTap)))));

    await bar(onAssistantTap: () => opened++);
    await tester.tap(find.text('Assistant'));
    expect(opened, 1);

    await bar();
    expect(find.text('Assistant'), findsNothing);
  });
}
