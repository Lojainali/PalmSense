import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/core/routes/app_routes.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/models/user_model.dart';
import 'package:palmsense/data/repositories/avatar_store.dart';
import 'package:palmsense/data/repositories/scan_repository.dart';
import 'package:palmsense/logic/auth/auth_cubit.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/logic/main_nav/main_nav_cubit.dart';
import 'package:palmsense/logic/scan/scan_cubit.dart';
import 'package:palmsense/logic/scan/scan_state.dart';
import 'package:palmsense/data/models/weather_model.dart';
import 'package:palmsense/logic/weather/weather_cubit.dart';
import 'package:palmsense/logic/weather/weather_state.dart';
import 'package:palmsense/presentation/dashboard/dashboard_screen.dart';
import 'package:palmsense/presentation/profile/scan_history_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

ScanModel row(String id, String label) => ScanModel.fromJson({
      'id': id,
      'predictedClass': label,
      'confidence': 93.0,
      'dateLabel': '2026-10-24',
      'blockLabel': 'Fixture block',
      'timeLabel': '12:00:00',
    });

const farmer = UserModel(
  fullName: 'Fixture farmer',
  email: 'farmer@example.test',
  farmName: 'Fixture farm',
  location: 'Egypt',
  totalScans: 0,
  diseasesFound: 0,
  farmBlocks: 1,
);

class FixtureHistory extends ScanRepository {
  List<ScanModel> rows = [];
  Object? failure;
  int fetches = 0;
  String? predictionOwner;
  Future<void>? predictionDelay;

  @override
  Future<List<ScanModel>> fetchScanHistory({required String userEmail}) async {
    expect(userEmail, isNotEmpty);
    fetches++;
    if (failure != null) throw failure!;
    return List.of(rows);
  }

  @override
  Future<Map<String, dynamic>> predictLeaf({
    required File imageFile,
    required String userEmail,
    String blockLabel = '',
  }) async {
    predictionOwner = userEmail;
    await predictionDelay;
    if (failure != null) throw failure!;
    rows = [row('new-scan', 'Leaf Spots'), ...rows];
    return {
      'status': 'success',
      'prediction': {
        'predictedClass': 'Leaf Spots',
        'confidence': 93.0,
        'differential': [
          {'name': 'Leaf Spots', 'confidence': 93.0},
          {'name': 'Healthy', 'confidence': 4.0},
          {'name': 'Fusarium Wilt', 'confidence': 1.0},
          {'name': 'Black Scorch', 'confidence': 1.0},
          {'name': 'Rachis Blight', 'confidence': 1.0},
        ],
      },
      'scan': rows.first.toJson(),
    };
  }
}

/// The photo saved in Edit Profile, without touching the phone's storage.
class SavedAvatar extends AvatarStore {
  String? path;

  @override
  Future<String?> pathFor(String email) async => path;
}

/// Weather that is unavailable, as when the service cannot be reached.
class OfflineWeather extends WeatherCubit {
  @override
  Future<void> fetchWeather({String location = ''}) async =>
      emit(const WeatherError('offline fixture'));
}

class FixtureWeather extends WeatherCubit {
  FixtureWeather() {
    emit(const WeatherLoaded(WeatherModel(
      cityName: 'Egypt',
      tempC: 28,
      humidity: 30,
      conditionText: 'Clear',
      conditionIcon: '',
      windKph: 16,
    )));
  }

  @override
  Future<void> fetchWeather({String location = ''}) async {}
}

/// The figure in Home's Total Scans box; Farm Health shows counts as well.
Finder totalScans(String value, {String label = 'Total Scans'}) =>
    find.descendant(
        of: find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
        matching: find.text(value));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> showHome(WidgetTester tester, AuthCubit auth,
      {void Function(RouteSettings)? onRoute,
      double width = 440,
      String language = 'en',
      WeatherCubit Function()? weather}) async {
    tester.view.physicalSize = Size(width, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: auth),
        BlocProvider(create: (_) => LanguageCubit()..select(language)),
        BlocProvider(create: (_) => MainNavCubit()),
        BlocProvider<WeatherCubit>(
            create: (_) => weather?.call() ?? OfflineWeather()),
      ],
      child: MaterialApp(
        // Same direction wrapper as lib/app.dart, so Arabic lays out RTL.
        builder: (context, child) => Directionality(
          textDirection: LanguageCubit.directionFor(language),
          child: child!,
        ),
        home: const DashboardScreen(),
        onGenerateRoute: (settings) {
          onRoute?.call(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => settings.name == AppRoutes.scanHistory
                ? const ScanHistoryScreen()
                : Scaffold(
                    appBar: AppBar(title: const Text('Selected scan')),
                    body: Text((settings.arguments as ScanModel).id),
                  ),
          );
        },
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'Home lists no scans; Total Scans opens the history, whose rows open the exact result',
      (tester) async {
    final repository = FixtureHistory()
      ..rows = [
        row('newest', 'Leaf Spots'),
        row('second', 'Healthy'),
        row('third', 'Fusarium Wilt'),
        row('fourth', 'Black Scorch'),
      ];
    final auth = AuthCubit(scanRepository: repository);
    addTearDown(auth.close);
    await auth.restoreSession(farmer);
    RouteSettings? opened;
    await showHome(tester, auth, onRoute: (settings) => opened = settings);
    expect(repository.fetches, 1);
    // The supervisor found these repeated: scans start from the bottom bar
    // and are listed in Scan History.
    expect(find.text('Start New Scan'), findsNothing);
    expect(find.text('Recent Scans'), findsNothing);
    expect(find.byKey(const Key('confidence-bar-newest')), findsNothing);
    expect(auth.state.user!.totalScans, 4);
    // The counter is every saved scan, so it is not labelled as today's.
    expect(find.text('Total Scans'), findsOneWidget);
    expect(find.text('Scans Today'), findsNothing);
    expect(totalScans('4'), findsOneWidget);
    await tester.tap(find.text('Total Scans'));
    await tester.pumpAndSettle();
    expect(opened!.name, AppRoutes.scanHistory);
    expect(find.text('Scan History'), findsOneWidget);
    expect(find.text('Black Scorch'), findsOneWidget);
    // Saved generic labels are not shown as species or measured severity.
    expect(find.text('Leaf Spots'), findsOneWidget);
    expect(find.text('Graphiola Leaf Spot'), findsNothing);
    expect(find.text('Unknown'), findsNothing);
    // Rows show the UTC save time converted to local, with its date.
    final saved = DateTime.utc(2026, 10, 24, 12).toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    expect(
        find.text('Fixture block · ${saved.year}-${two(saved.month)}-'
            '${two(saved.day)} ${two(saved.hour)}:${two(saved.minute)}'),
        findsNWidgets(4));
    expect(find.textContaining('12:00:00'), findsNothing);
    final fetches = repository.fetches;
    await tester.tap(find.text('Leaf Spots'));
    await tester.pumpAndSettle();
    expect(opened!.name, AppRoutes.results);
    expect((opened!.arguments as ScanModel).id, 'newest');
    expect(find.text('newest'), findsOneWidget);
    // Returning from results reloads changes saved while that route was open.
    repository.rows = [row('later', 'Rachis Blight'), ...repository.rows];
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(repository.fetches, fetches + 1);
    expect(find.text('Rachis Blight'), findsOneWidget);
    // History refresh replaces the shared list; Home's total follows it.
    repository.rows = [];
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('No Scan History Yet'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(totalScans('0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('new scan updates an already mounted Home, failed scan does not',
      (tester) async {
    final repository = FixtureHistory();
    final auth = AuthCubit(scanRepository: repository);
    final scan = ScanCubit(scanRepository: repository, authCubit: auth);
    addTearDown(auth.close);
    addTearDown(scan.close);
    await auth.restoreSession(farmer);
    await showHome(tester, auth);
    final homeState = tester.state(find.byType(DashboardScreen));
    expect(totalScans('0'), findsOneWidget);
    await scan.analyzeImage(File('fixture-not-read.jpg'));
    await tester.pumpAndSettle();
    expect(repository.predictionOwner, farmer.email);
    expect(scan.state.status, ScanStatus.success);
    expect(totalScans('1'), findsOneWidget);
    expect(tester.state(find.byType(DashboardScreen)), same(homeState));
    expect(auth.state.user!.totalScans, 1);
    repository.failure = const ScanRequestException('Fixture failure');
    await scan.analyzeImage(File('fixture-not-read.jpg'));
    await tester.pumpAndSettle();
    expect(scan.state.status, ScanStatus.failure);
    expect(auth.state.scanHistory.length, 1);
    expect(auth.state.user!.totalScans, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('load error is not empty history; retry preserves cached rows',
      (tester) async {
    final repository = FixtureHistory()..failure = Exception('offline');
    final auth = AuthCubit(scanRepository: repository);
    addTearDown(auth.close);
    await auth.restoreSession(farmer);
    await showHome(tester, auth);
    // Home's numbers come from the history, so a failed load is said there.
    expect(find.textContaining('Could not load scans'), findsOneWidget);
    repository.failure = null;
    repository.rows = [row('saved', 'Leaf Spots')];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not load scans'), findsNothing);
    expect(totalScans('1'), findsOneWidget);
    repository.failure = Exception('offline again');
    await auth.refreshScanStats();
    await tester.pumpAndSettle();
    expect(
        find.textContaining('Showing the last loaded history'), findsOneWidget);
    expect(totalScans('1'), findsOneWidget);
    expect(auth.state.user!.totalScans, 1);
    repository.failure = null;
    repository.rows = [];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsNothing);
    expect(totalScans('0'), findsOneWidget);
  });

  testWidgets('Arabic Home fits a phone-width screen with the total label',
      (tester) async {
    final auth = AuthCubit(scanRepository: FixtureHistory());
    addTearDown(auth.close);
    await auth
        .restoreSession(farmer, scanHistory: [row('saved', 'Leaf Spots')]);
    await showHome(tester, auth, width: 411, language: 'ar');
    expect(find.text('إجمالي الفحوصات'), findsOneWidget);
    expect(totalScans('1', label: 'إجمالي الفحوصات'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home shows the profile photo instead of the initials',
      (tester) async {
    final folder = Directory.systemTemp.createTempSync('home-avatar-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final photo = File('${folder.path}/avatar.png')..writeAsBytesSync([0]);
    final avatars = SavedAvatar();
    final auth =
        AuthCubit(scanRepository: FixtureHistory(), avatarStore: avatars);
    addTearDown(auth.close);
    await auth.restoreSession(farmer, scanHistory: const []);
    await showHome(tester, auth);
    CircleAvatar avatar() =>
        tester.widget<CircleAvatar>(find.byKey(const Key('home-avatar')));
    expect(avatar().backgroundImage, isNull);
    expect(find.text('FF'), findsOneWidget);

    avatars.path = photo.path;
    await tester
        .runAsync(() => auth.restoreSession(farmer, scanHistory: const []));
    await tester.pump();
    expect((avatar().backgroundImage! as FileImage).file.path, photo.path);
    expect(find.text('FF'), findsNothing);
  });

  testWidgets('History bar color follows the result; kept photos replace icons',
      (tester) async {
    ScanModel scan(String id, String label, double confidence) =>
        ScanModel.fromJson(
            {'id': id, 'predictedClass': label, 'confidence': confidence});
    final scans = [
      scan('sure', 'Black Scorch', 86).withImagePath('kept-photo.img'),
      scan('unsure', 'Black Scorch', 37),
      scan('healthy', 'Healthy', 93),
    ];
    final auth = AuthCubit(scanRepository: FixtureHistory()..rows = scans);
    addTearDown(auth.close);
    await auth.restoreSession(farmer, scanHistory: scans);
    await showHome(tester, auth);
    await tester.tap(find.text('Total Scans'));
    await tester.pumpAndSettle();
    Color? bar(String id) => (tester
            .widget<LinearProgressIndicator>(
                find.byKey(Key('history-confidence-bar-$id')))
            .valueColor as AlwaysStoppedAnimation<Color?>)
        .value;
    expect(bar('sure'), Colors.amber.shade800);
    // No confidence threshold until one is independently validated.
    expect(bar('unsure'), Colors.amber.shade800);
    expect(bar('healthy'), Colors.green);
    expect(find.byKey(const Key('scan-photo-sure')), findsOneWidget);
    expect(find.byKey(const Key('scan-photo-unsure')), findsNothing);
  });

  testWidgets('confidence is rounded, not truncated, in the history',
      (tester) async {
    final auth = AuthCubit(
        scanRepository: FixtureHistory()
          ..rows = [
            ScanModel.fromJson({
              'id': 'half',
              'predictedClass': 'Leaf Spots',
              'confidence': 68.5
            })
          ]);
    addTearDown(auth.close);
    await auth.restoreSession(farmer);
    await showHome(tester, auth);
    await tester.tap(find.text('Total Scans'));
    await tester.pumpAndSettle();
    expect(find.text('Scan History'), findsOneWidget);
    expect(find.text('69%'), findsOneWidget);
    expect(find.text('68%'), findsNothing);
    // The bar is colored by the result.
    final bar = tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('history-confidence-bar-half')));
    expect(bar.value, 0.685);
    expect((bar.valueColor as AlwaysStoppedAnimation<Color?>).value,
        Colors.amber.shade800);
  });

  testWidgets('Arabic weather card keeps the number before its Latin unit',
      (tester) async {
    final auth = AuthCubit(scanRepository: FixtureHistory());
    addTearDown(auth.close);
    await auth.restoreSession(farmer, scanHistory: const []);
    // Wide enough for the test font, which is wider than the phone's.
    await showHome(tester, auth,
        width: 700, language: 'ar', weather: FixtureWeather.new);
    final wind = tester.renderObject<RenderParagraph>(find.text('16 km/h'));
    final number = wind
        .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 1))
        .single;
    final unit = wind
        .getBoxesForSelection(
            const TextSelection(baseOffset: 3, extentOffset: 4))
        .single;
    expect(number.left, lessThan(unit.left));
    expect(tester.takeException(), isNull);
  });

  testWidgets('restored rows show immediately without a second initial fetch',
      (tester) async {
    final repository = FixtureHistory();
    final auth = AuthCubit(scanRepository: repository);
    addTearDown(auth.close);
    await auth
        .restoreSession(farmer, scanHistory: [row('saved', 'Leaf Spots')]);
    await showHome(tester, auth);
    expect(repository.fetches, 0);
    expect(totalScans('1'), findsOneWidget);
  });

  test('prediction finishing after an account switch cannot update new history',
      () async {
    final repository = FixtureHistory();
    final auth = AuthCubit(scanRepository: repository);
    final scan = ScanCubit(scanRepository: repository, authCubit: auth);
    addTearDown(auth.close);
    addTearDown(scan.close);
    await auth.restoreSession(farmer, scanHistory: []);
    final pending = Completer<void>();
    repository.predictionDelay = pending.future;
    final work = scan.analyzeImage(File('fixture-not-read.jpg'));
    await auth.restoreSession(farmer.copyWith(email: 'other@example.test'),
        scanHistory: []);
    pending.complete();
    await work;
    expect(scan.state.result, isNull);
    expect(auth.state.scanHistory, isEmpty);
    expect(auth.state.user!.totalScans, 0);
    expect(repository.fetches, 0);
  });
}
