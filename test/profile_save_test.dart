import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/models/user_model.dart';
import 'package:palmsense/data/repositories/auth_repository.dart';
import 'package:palmsense/data/repositories/scan_repository.dart';
import 'package:palmsense/logic/auth/auth_cubit.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/logic/weather/weather_cubit.dart';
import 'package:palmsense/presentation/profile/edit_profile_screen.dart';
import 'package:palmsense/presentation/profile/farm_details_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const farmer = UserModel(
  fullName: 'Fixture farmer',
  email: 'farmer@example.test',
  farmName: 'Fixture farm',
  location: 'Egypt',
  totalScans: 0,
  diseasesFound: 0,
  farmBlocks: 6,
  totalPalmCount: 1240,
);

class TrackingClient extends MockClient {
  bool closed = false;
  TrackingClient(super.handler);

  @override
  void close() {
    closed = true;
    super.close();
  }
}

/// Records each save; [failure] makes the server reject it.
class FixtureAuth extends AuthRepository {
  final saves = <Map<String, Object?>>[];
  Object? failure;
  Completer<void>? gate;

  @override
  Future<void> updateProfile({
    required String email,
    String? fullName,
    String? farmName,
    String? location,
    int? farmBlocks,
    int? totalPalmCount,
  }) async {
    saves.add({
      'email': email,
      'fullName': fullName,
      'farmName': farmName,
      'location': location,
      'farmBlocks': farmBlocks,
      'totalPalmCount': totalPalmCount,
    });
    await gate?.future;
    if (failure != null) throw failure!;
  }
}

class NoHistory extends ScanRepository {
  @override
  Future<List<ScanModel>> fetchScanHistory({required String userEmail}) async =>
      const [];
}

class QuietWeather extends WeatherCubit {
  int fetches = 0;

  @override
  Future<void> fetchWeather({String location = ''}) async => fetches++;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('profile save repository', () {
    test('confirmed save sends only the given fields and closes the client',
        () async {
      late Map<String, dynamic> sent;
      final client = TrackingClient((request) async {
        expect(request.method, 'PUT');
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{"status":"success"}', 200);
      });
      await AuthRepository(clientFactory: () => client).updateProfile(
          email: 'farmer@example.test', farmName: 'North grove', farmBlocks: 7);
      expect(sent, {
        'email': 'farmer@example.test',
        'farmName': 'North grove',
        'farmBlocks': 7,
      });
      expect(client.closed, isTrue);
    });

    test('server rejection, bad replies and network errors are not saved',
        () async {
      final replies = <Future<http.Response> Function()>[
        () async => http.Response('{"detail":"User not found."}', 404),
        () async => http.Response('{}', 500),
        () async => http.Response('not json', 200),
        () async => http.Response('{"status":"error"}', 200),
        () async => throw http.ClientException('fixture offline'),
      ];
      for (final reply in replies) {
        final client = TrackingClient((_) => reply());
        await expectLater(
            AuthRepository(clientFactory: () => client)
                .updateProfile(email: 'farmer@example.test', fullName: 'X'),
            throwsA(isA<ProfileSaveException>()));
        expect(client.closed, isTrue);
      }
    });
  });

  group('AuthCubit.updateProfile', () {
    late FixtureAuth authRepository;
    late AuthCubit cubit;

    setUp(() async {
      authRepository = FixtureAuth();
      cubit = AuthCubit(
          authRepository: authRepository, scanRepository: NoHistory());
      await cubit.restoreSession(farmer, scanHistory: const []);
    });
    tearDown(() => cubit.close());

    test('a failed save returns false and leaves local values unchanged',
        () async {
      authRepository.failure = const ProfileSaveException('fixture');
      expect(await cubit.updateProfile(farmName: 'Lost', totalPalmCount: 0),
          isFalse);
      expect(cubit.state.user!.farmName, 'Fixture farm');
      expect(cubit.state.user!.totalPalmCount, 1240);
    });

    test('a confirmed save applies only the sent fields', () async {
      expect(await cubit.updateProfile(farmBlocks: 8, totalPalmCount: 1300),
          isTrue);
      expect(cubit.state.user!.farmBlocks, 8);
      expect(cubit.state.user!.totalPalmCount, 1300);
      expect(cubit.state.user!.farmName, 'Fixture farm');
      expect(authRepository.saves.single['email'], farmer.email);
    });

    test('a save finishing after sign-out is not applied', () async {
      authRepository.gate = Completer<void>();
      final saving = cubit.updateProfile(farmName: 'Late');
      await cubit.signOut();
      authRepository.gate!.complete();
      expect(await saving, isFalse);
      expect(cubit.state.user, isNull);
    });
  });

  group('profile screens', () {
    late FixtureAuth authRepository;
    late AuthCubit auth;
    late QuietWeather weather;

    Future<void> openScreen(WidgetTester tester, Widget screen) async {
      authRepository = FixtureAuth();
      auth = AuthCubit(
          authRepository: authRepository, scanRepository: NoHistory());
      weather = QuietWeather();
      addTearDown(auth.close);
      addTearDown(weather.close);
      await auth.restoreSession(farmer, scanHistory: const []);
      tester.view.physicalSize = const Size(600, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: auth),
          BlocProvider(create: (_) => LanguageCubit()),
          BlocProvider<WeatherCubit>.value(value: weather),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => screen)),
                child: const Text('Open form'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open form'));
      await tester.pumpAndSettle();
    }

    Finder field(String text) => find.widgetWithText(TextField, text);

    testWidgets('farm form shows saved palm count; blank keeps it unchanged',
        (tester) async {
      await openScreen(tester, const FarmDetailsScreen());
      expect(field('1240'), findsOneWidget);
      await tester.enterText(field('1240'), '');
      await tester.enterText(field('6'), '٨');
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      expect(authRepository.saves.single['totalPalmCount'], isNull);
      expect(authRepository.saves.single['farmBlocks'], 8);
      expect(auth.state.user!.totalPalmCount, 1240);
      expect(auth.state.user!.farmBlocks, 8);
      // Weather follows the phone, not the saved country.
      expect(weather.fetches, 0);
      expect(find.text('Farm details saved'), findsOneWidget);
      expect(find.text('Open form'), findsOneWidget);
    });

    testWidgets('farm form accepts "1,300" and rejects text before saving',
        (tester) async {
      await openScreen(tester, const FarmDetailsScreen());
      await tester.enterText(field('1240'), 'many');
      await tester.tap(find.text('Save Changes'));
      await tester.pump();
      expect(find.text('Enter whole numbers for blocks and palm count'),
          findsOneWidget);
      expect(authRepository.saves, isEmpty);
      await tester.enterText(field('many'), '1,300');
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      expect(authRepository.saves.single['totalPalmCount'], 1300);
      expect(auth.state.user!.totalPalmCount, 1300);
    });

    testWidgets('farm form stays open and unchanged when the server fails',
        (tester) async {
      await openScreen(tester, const FarmDetailsScreen());
      authRepository.failure = const ProfileSaveException('fixture');
      authRepository.gate = Completer<void>();
      await tester.enterText(field('Fixture farm'), 'North grove');
      await tester.tap(find.text('Save Changes'));
      await tester.pump();
      // While waiting, the button shows progress and cannot save twice.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(ElevatedButton));
      authRepository.gate!.complete();
      await tester.pumpAndSettle();
      expect(authRepository.saves, hasLength(1));
      expect(
          find.text(
              'Changes were not saved. Check the server connection and try again.'),
          findsOneWidget);
      expect(find.text('Farm details saved'), findsNothing);
      expect(find.text('Save Changes'), findsOneWidget);
      expect(auth.state.user!.farmName, 'Fixture farm');
      expect(weather.fetches, 0);
    });

    testWidgets('profile form stays open and unchanged when the server fails',
        (tester) async {
      await openScreen(tester, const EditProfileScreen());
      authRepository.failure = const ProfileSaveException('fixture');
      await tester.enterText(field('Fixture farmer'), 'Renamed farmer');
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      expect(
          find.text(
              'Changes were not saved. Check the server connection and try again.'),
          findsOneWidget);
      expect(find.text('Save Changes'), findsOneWidget);
      expect(auth.state.user!.fullName, 'Fixture farmer');
    });
  });
}
