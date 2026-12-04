import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/models/user_model.dart';
import 'package:palmsense/data/models/weather_model.dart';
import 'package:palmsense/data/repositories/device_location.dart';
import 'package:palmsense/data/repositories/scan_repository.dart';
import 'package:palmsense/data/repositories/weather_repository.dart';
import 'package:palmsense/logic/auth/auth_cubit.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/logic/main_nav/main_nav_cubit.dart';
import 'package:palmsense/logic/weather/weather_cubit.dart';
import 'package:palmsense/logic/weather/weather_state.dart';
import 'package:palmsense/presentation/dashboard/dashboard_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeWeather extends WeatherRepository {
  final locations = <String>[];
  Object? failure;
  Completer<void>? gate;
  String cityName = '';

  @override
  Future<WeatherModel> fetchCurrentWeatherByLocation(
      String location) async {
    locations.add(location);
    await gate?.future;
    if (failure != null) throw failure!;
    return WeatherModel(
      cityName: cityName.isEmpty ? location : cityName,
      tempC: 25.6,
      humidity: 41,
      conditionText: 'Mainly clear',
      conditionIcon: '',
      windKph: 9.0,
    );
  }
}

class NoHistory extends ScanRepository {
  @override
  Future<List<ScanModel>> fetchScanHistory({required String userEmail}) async =>
      const [];
}

const farmer = UserModel(
  fullName: 'Fixture farmer',
  email: 'farmer@example.test',
  farmName: 'Fixture farm',
  location: 'Egypt',
  totalScans: 0,
  diseasesFound: 0,
  farmBlocks: 1,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('weather repository', () {
    test('sends location string and reads real values only', () async {
      late Uri sent;
      var closed = false;
      final client = MockClient((request) async {
        sent = request.url;
        return http.Response(
            jsonEncode({
              'status': 'success',
              'location': {'name': 'Cairo, Egypt', 'lat': 30.04, 'lon': 31.24},
              'current': {
                'temp_c': 31.4,
                'humidity': 41,
                'wind_kph': 9.0,
                'condition': {'text': 'Mainly clear', 'icon': ''},
              },
            }),
            200);
      });
      final weather = await WeatherRepository(clientFactory: () {
        return _ClosingClient(client, () => closed = true);
      }).fetchCurrentWeatherByLocation('Egypt');
      expect(sent.path, endsWith('/weather'));
      expect(sent.queryParameters, {'location': 'Egypt'});
      expect(weather.tempC, 31.4);
      expect(weather.humidity, 41);
      expect(weather.cityName, 'Cairo, Egypt');
      expect(closed, isTrue);
    });

    test('server errors, partial data and network failures are unavailable',
        () async {
      final replies = <Future<http.Response> Function()>[
        () async => http.Response('{"detail":"Weather fetch failed"}', 502),
        () async => http.Response('{"status":"success","current":{}}', 200),
        () async => http.Response('not json', 200),
        () async => throw http.ClientException('offline'),
      ];
      for (final reply in replies) {
        await expectLater(
            WeatherRepository(clientFactory: () => MockClient((_) => reply()))
                .fetchCurrentWeatherByLocation('Egypt'),
            throwsA(isA<WeatherUnavailable>()));
      }
    });
  });

  group('WeatherCubit', () {
    late FakeWeather repository;
    late WeatherCubit cubit;

    setUp(() {
      repository = FakeWeather();
      cubit = WeatherCubit(repository: repository);
    });
    tearDown(() => cubit.close());

    test('uses the profile location string', () async {
      await cubit.fetchWeather(location: 'Egypt');
      expect(cubit.state, isA<WeatherLoaded>());
      expect(repository.locations.single, 'Egypt');
    });

    test('empty location means no weather request', () async {
      await cubit.fetchWeather(location: '');
      expect(cubit.state, isA<WeatherLocationNeeded>());
      expect(
          (cubit.state as WeatherLocationNeeded).issue, LocationIssue.noLocation);
      expect(repository.locations, isEmpty);
    });

    test('a failed weather request is an error, not default values', () async {
      repository.failure = const WeatherUnavailable('fixture');
      await cubit.fetchWeather(location: 'Egypt');
      expect(cubit.state, isA<WeatherError>());
    });

    test('an older request finishing late cannot replace a newer one',
        () async {
      final gate = repository.gate = Completer<void>();
      final slow = cubit.fetchWeather(location: 'Egypt');
      await Future<void>.delayed(Duration.zero);
      expect(repository.locations, hasLength(1));
      repository.gate = null;
      // Second request with empty location → LocationNeeded
      await cubit.fetchWeather(location: '');
      gate.complete();
      await slow;
      expect(cubit.state, isA<WeatherLocationNeeded>());
    });
  });

  group('Home weather card', () {
    late FakeWeather repository;

    Future<void> showHome(WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = AuthCubit(scanRepository: NoHistory());
      final weather = WeatherCubit(repository: repository);
      addTearDown(auth.close);
      addTearDown(weather.close);
      await auth.restoreSession(farmer, scanHistory: const []);
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: auth),
          BlocProvider(create: (_) => LanguageCubit()),
          BlocProvider(create: (_) => MainNavCubit()),
          BlocProvider<WeatherCubit>.value(value: weather),
        ],
        child: const MaterialApp(home: DashboardScreen()),
      ));
      await tester.pumpAndSettle();
    }

    setUp(() {
      repository = FakeWeather();
    });

    testWidgets('shows real values for the profile location', (tester) async {
      await showHome(tester);
      expect(find.text('Egypt'), findsWidgets);
      // The card and the advice round the same reading the same way.
      expect(find.text('26°C'), findsOneWidget);
      expect(find.textContaining('(26°C, 41%'), findsOneWidget);
      expect(find.text('41%'), findsOneWidget);
      expect(find.text('Low'), findsOneWidget);
    });

    testWidgets('failure says weather is unavailable and shows no numbers',
        (tester) async {
      repository.failure = const WeatherUnavailable('fixture');
      await showHome(tester);
      expect(find.byKey(const Key('weather-unavailable')), findsOneWidget);
      expect(find.text('Weather unavailable'), findsOneWidget);
      expect(find.textContaining('°C'), findsNothing);
      expect(find.text('55%'), findsNothing);
      expect(find.text('—'), findsOneWidget);
      expect(find.text('Low'), findsNothing);
      repository.failure = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(repository.locations, hasLength(2));
      expect(find.text('26°C'), findsOneWidget);
    });

    testWidgets('no location shows Farm Details button', (tester) async {
      // Use a farmer with an empty location
      tester.view.physicalSize = const Size(600, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final emptyLocationFarmer = farmer.copyWith(location: '');
      final auth = AuthCubit(scanRepository: NoHistory());
      final weather = WeatherCubit(repository: repository);
      addTearDown(auth.close);
      addTearDown(weather.close);
      await auth.restoreSession(emptyLocationFarmer, scanHistory: const []);
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: auth),
          BlocProvider(create: (_) => LanguageCubit()),
          BlocProvider(create: (_) => MainNavCubit()),
          BlocProvider<WeatherCubit>.value(value: weather),
        ],
        child: const MaterialApp(home: DashboardScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('weather-location-needed')), findsOneWidget);
      expect(find.text('Weather unavailable'), findsOneWidget);
      expect(find.text('Farm Details'), findsOneWidget);
      expect(repository.locations, isEmpty);
    });
  });
}

class _ClosingClient extends http.BaseClient {
  final http.Client inner;
  final void Function() onClose;
  _ClosingClient(this.inner, this.onClose);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      inner.send(request);

  @override
  void close() {
    onClose();
    inner.close();
  }
}
