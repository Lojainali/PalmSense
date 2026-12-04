import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:palmsense/core/constants/api_constants.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/models/user_model.dart';
import 'package:palmsense/data/repositories/auth_repository.dart';
import 'package:palmsense/data/repositories/scan_photo_store.dart';
import 'package:palmsense/data/repositories/scan_repository.dart';
import 'package:palmsense/logic/auth/auth_cubit.dart';
import 'package:palmsense/logic/auth/auth_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> scanJson(String id, {bool healthy = false}) => {
      'id': id,
      'predictedClass': healthy ? 'Healthy' : 'Leaf Spots',
      'confidence': 80.0,
      'dateLabel': '2026-10-24',
      'timeLabel': '12:00:00',
    };

ScanModel savedScan(String id, {bool healthy = false}) =>
    ScanModel.fromJson(scanJson(id, healthy: healthy));

UserModel user(String email) => UserModel(
      fullName: 'Fixture farmer',
      email: email,
      farmName: 'Fixture farm',
      totalScans: 0,
      diseasesFound: 0,
      farmBlocks: 1,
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

class HistoryRepository extends ScanRepository {
  Future<List<ScanModel>> Function(String email) handler;
  final emails = <String>[];
  HistoryRepository(this.handler);

  @override
  Future<List<ScanModel>> fetchScanHistory({required String userEmail}) {
    emails.add(userEmail);
    return handler(userEmail);
  }
}

class FixtureAuthRepository extends AuthRepository {
  Future<void> Function()? onSignOut;
  Future<void> Function()? onDelete;
  final profileEmails = <String>[];
  final signedOutTokens = <String?>[];

  @override
  Future<SignedInAccount> signIn({
    required String email,
    required String password,
  }) async =>
      SignedInAccount(
          {'email': email, 'fullName': 'Fixture farmer'}, 'token-for-$email');

  @override
  Future<void> signOut({String? token}) async {
    signedOutTokens.add(token);
    await onSignOut?.call();
  }

  @override
  Future<void> deleteAccount({required String email}) async =>
      await onDelete?.call();

  @override
  Future<void> updateProfile({
    required String email,
    String? fullName,
    String? farmName,
    String? location,
    int? farmBlocks,
    int? totalPalmCount,
  }) async =>
      profileEmails.add(email);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => ApiSession.token = null);

  group('strict history repository', () {
    test('encodes account email, preserves server order and closes client',
        () async {
      ApiSession.token = 'fixture-token';
      final client = TrackingClient((request) async {
        expect(request.url.path, endsWith('/scans'));
        expect(
            request.url.queryParameters, {'email': 'farmer+plot@example.test'});
        expect(request.headers['authorization'], 'Bearer fixture-token');
        return http.Response(
            jsonEncode({
              'status': 'success',
              'scans': [scanJson('newest'), scanJson('older', healthy: true)],
            }),
            200);
      });
      final repository = ScanRepository(clientFactory: () => client);
      final rows = await repository.fetchScanHistory(
          userEmail: ' farmer+plot@example.test ');
      expect(rows.map((scan) => scan.id), ['newest', 'older']);
      expect(client.closed, isTrue);
      expect(() => rows.clear(), throwsUnsupportedError);
    });

    test('rows get the photo kept on this phone; lookup creates no folders',
        () async {
      final base = await Directory.systemTemp.createTemp('palmsense_photos_');
      addTearDown(() => base.delete(recursive: true));
      final store = ScanPhotoStore(baseDirectory: () async => base);
      ScanRepository repository() => ScanRepository(
          photoStore: store,
          clientFactory: () => MockClient((_) async => http.Response(
              jsonEncode({
                'status': 'success',
                'scans': [scanJson('with-photo'), scanJson('old-scan')],
              }),
              200)));

      final before = await repository().fetchScanHistory(userEmail: 'a@b.test');
      expect(before.every((scan) => scan.imagePath == null), isTrue);
      expect(await Directory('${base.path}/scan_photos').exists(), isFalse);

      final source = await File('${base.path}/leaf.jpg').writeAsBytes([7, 8]);
      final kept = await store.save('with-photo', source);
      final rows = await repository().fetchScanHistory(userEmail: 'a@b.test');
      expect(rows.first.imagePath, kept!.path);
      expect(rows.first.id, 'with-photo');
      expect(rows.last.imagePath, isNull);
    });

    test(
        'empty account never creates a request, including compatibility helper',
        () async {
      var created = 0;
      final repository = ScanRepository(clientFactory: () {
        created++;
        return MockClient((_) async => http.Response('{}', 200));
      });
      await expectLater(repository.fetchScanHistory(userEmail: '  '),
          throwsA(isA<ScanRequestException>()));
      expect(await repository.getScanHistory(), isEmpty);
      expect(created, 0);
    });

    test('a successful empty history is different from HTTP or malformed data',
        () async {
      final responses = [
        http.Response('{"status":"success","scans":[]}', 200),
        http.Response('{}', 503),
        http.Response('not json', 200),
        http.Response('{"status":"success"}', 200),
        http.Response('{"status":"success","scans":[{}]}', 200),
      ];
      for (var i = 0; i < responses.length; i++) {
        final client = TrackingClient((_) async => responses[i]);
        final repository = ScanRepository(clientFactory: () => client);
        final future =
            repository.fetchScanHistory(userEmail: 'one@example.test');
        if (i == 0) {
          expect(await future, isEmpty);
        } else {
          await expectLater(future, throwsA(anything));
        }
        expect(client.closed, isTrue);
      }
    });

    test(
        'network errors propagate strictly but remain best-effort in old helper',
        () async {
      final clients = <TrackingClient>[];
      final repository = ScanRepository(clientFactory: () {
        final client = TrackingClient((_) async {
          throw http.ClientException('fixture network failure');
        });
        clients.add(client);
        return client;
      });
      await expectLater(
          repository.fetchScanHistory(userEmail: 'one@example.test'),
          throwsA(isA<http.ClientException>()));
      expect(await repository.getScanHistory(userEmail: 'one@example.test'),
          isEmpty);
      expect(clients.every((client) => client.closed), isTrue);
    });

    testWidgets('a stalled history request times out and closes its client',
        (tester) async {
      final response = Completer<http.Response>();
      final client = TrackingClient((_) => response.future);
      final repository = ScanRepository(clientFactory: () => client);
      final expectation = expectLater(
          repository.fetchScanHistory(userEmail: 'one@example.test'),
          throwsA(isA<TimeoutException>()));
      await tester.pump(const Duration(seconds: 5));
      await expectation;
      expect(client.closed, isTrue);
      response.complete(http.Response('{"status":"success","scans":[]}', 200));
      await tester.pump();
    });
  });

  group('scan delete', () {
    test('sends the account email in the body, not the URL, and closes client',
        () async {
      ApiSession.token = 'fixture-token';
      final client = TrackingClient((request) async {
        expect(request.method, 'DELETE');
        expect(request.url.path, endsWith('/scans/scan%201'));
        expect(request.url.query, isEmpty);
        expect(request.headers['authorization'], 'Bearer fixture-token');
        expect(request.headers['content-type'], startsWith('application/json'));
        expect(jsonDecode(request.body), {'email': 'farmer@example.test'});
        return http.Response('{"status":"success"}', 200);
      });
      final repository = ScanRepository(clientFactory: () => client);
      expect(
          await repository.deleteScan('scan 1',
              userEmail: 'farmer@example.test'),
          isTrue);
      expect(client.closed, isTrue);
    });

    test('a refused or failed delete reports false', () async {
      final clients = [
        for (final status in [400, 404, 500])
          TrackingClient((_) async => http.Response('{}', status)),
        TrackingClient((_) async {
          throw http.ClientException('fixture network failure');
        }),
      ];
      for (final client in clients) {
        final repository = ScanRepository(clientFactory: () => client);
        expect(
            await repository.deleteScan('scan-1',
                userEmail: 'farmer@example.test'),
            isFalse);
        expect(client.closed, isTrue);
      }
    });
  });

  group('saved classifier labels', () {
    test('generic Leaf Spots stays generic instead of a species diagnosis', () {
      final scan = ScanModel.fromJson({
        'id': 'saved',
        'predictedClass': '5. Leaf Spots',
        'diseaseName': '5. Leaf Spots',
        'confidence': 88.0,
        'differential': [
          {'name': '5. Leaf Spots', 'confidence': 88.0},
          {'name': 'Healthy sample', 'confidence': 12.0},
        ],
      });
      expect(scan.predictedClass, 'Leaf Spots');
      expect(scan.disease.id, 'leaf_spots');
      expect(scan.disease.getName(), 'Leaf Spots');
      expect(scan.disease.getName(true), 'تبقعات الأوراق');
      expect(scan.disease.scientificName, isEmpty);
      expect(scan.disease.severity, 'Unknown');
      expect(scan.disease.recommendedActionsEn, isEmpty);
      expect(scan.modelProbabilities.map((row) => row.name),
          ['Leaf Spots', 'Healthy']);
    });

    test('healthy rows stay healthy for counters; legacy library rows remain',
        () {
      final healthy = savedScan('healthy', healthy: true);
      expect(healthy.disease.id, 'healthy');
      expect(healthy.disease.getName(), 'Healthy');
      final legacy = ScanModel.fromJson(
          {'id': 'legacy', 'diseaseName': 'Graphiola Leaf Spot'});
      expect(legacy.disease.id, 'graphiola');
      expect(legacy.predictedClass, 'Graphiola Leaf Spot');
    });

    test("each model's answer is kept; bad entries are skipped", () {
      final scan = ScanModel.fromJson({
        'id': 'paper',
        'predictedClass': '4. Black Scorch',
        'individualPredictions': {
          'Vision Transformer (ViT-B/16)': {
            'predictedClass': '4. Black Scorch',
            'confidence': 91.25,
          },
          'YOLO11 (yolo11n-cls)': {
            'predictedClass': 'Healthy sample',
            'confidence': 55,
          },
          'Unknown class': {'predictedClass': 'Mystery', 'confidence': 80.0},
          'Bad score': {'predictedClass': 'Leaf spots', 'confidence': 140.0},
          'Not a map': 'Leaf spots',
        },
      });
      expect(scan.modelAnswers.map((a) => [a.model, a.label, a.confidence]), [
        ['Vision Transformer (ViT-B/16)', 'Black Scorch', 91.25],
        ['YOLO11 (yolo11n-cls)', 'Healthy', 55.0],
      ]);
      final restored =
          ScanModel.fromJson(jsonDecode(jsonEncode(scan.toJson())));
      expect(restored.modelAnswers.map((a) => [a.model, a.label, a.confidence]),
          scan.modelAnswers.map((a) => [a.model, a.label, a.confidence]));
      expect(scan.withImagePath('/kept.img').modelAnswers, scan.modelAnswers);
      expect(ScanModel.fromJson({'id': 'old'}).modelAnswers, isEmpty);
      expect(ScanModel.fromJson({'id': 'old'}).toJson(),
          isNot(contains('individualPredictions')));
    });

    test('the models disagree only when they chose different classes', () {
      ScanModel answered(List<String> classes) => ScanModel.fromJson({
            'id': 'paper',
            'individualPredictions': {
              for (final (index, name) in classes.indexed)
                'Model $index': {'predictedClass': name, 'confidence': 70.0},
            },
          });
      // The server's and the app's spellings of one class are the same class.
      expect(answered(['6. Fusarium Wilt', 'Fusarium Wilt']).modelsDisagree,
          isFalse);
      expect(
          answered(['Healthy', '6. Fusarium Wilt', '6. Fusarium Wilt'])
              .modelsDisagree,
          isTrue);
      expect(answered(['Healthy']).modelsDisagree, isFalse);
      expect(ScanModel.fromJson({'id': 'old'}).modelsDisagree, isFalse);
    });
  });

  group('saved scan time', () {
    String two(int value) => value.toString().padLeft(2, '0');

    test('zone-less backend createdAt is UTC and shown in local time', () {
      final scan = ScanModel.fromJson({
        'id': 'utc',
        'predictedClass': 'Leaf Spots',
        'dateLabel': '2026-10-21',
        'timeLabel': '22:28:18',
        'createdAt': '2026-10-21T22:28:18.123456',
      });
      final utc = DateTime.utc(2026, 10, 21, 22, 28, 18, 123, 456);
      expect(scan.savedAt, utc);
      expect(scan.savedAt!.isUtc, isTrue);
      final local = utc.toLocal();
      final date = '${local.year}-${two(local.month)}-${two(local.day)}';
      final time = '${two(local.hour)}:${two(local.minute)}';
      expect(scan.localDateLabel, date);
      expect(scan.localTimeLabel, time);
      expect(scan.localSavedLabel, '$date $time');
      if (local.timeZoneOffset != Duration.zero) {
        expect(scan.localTimeLabel, isNot('22:28'));
      }
    });

    test('older rows use UTC date and time labels; zones are respected', () {
      expect(
          ScanModel.fromJson({
            'id': 'labels',
            'dateLabel': '2026-10-21',
            'timeLabel': '22:28:18',
          }).savedAt,
          DateTime.utc(2026, 10, 21, 22, 28, 18));
      expect(
          ScanModel.fromJson({
            'id': 'zoned',
            'createdAt': '2026-10-22T01:28:18+03:00',
          }).savedAt,
          DateTime.utc(2026, 10, 21, 22, 28, 18));
    });

    test('unknown time keeps the server date label and no time', () {
      final scan = ScanModel.fromJson(
          {'id': 'no-time', 'dateLabel': '2026-10-21', 'createdAt': 'bad'});
      expect(scan.savedAt, isNull);
      expect(scan.localDateLabel, '2026-10-21');
      expect(scan.localTimeLabel, isEmpty);
      expect(scan.localSavedLabel, '2026-10-21');
    });

    test('saved time survives a JSON round trip', () {
      final scan = ScanModel.fromJson(
          {'id': 'trip', 'createdAt': '2026-10-25T20:00:07'});
      final restored = ScanModel.fromJson(scan.toJson());
      expect(restored.savedAt, DateTime.utc(2026, 10, 25, 20, 0, 7));
    });
  });

  group('shared account history', () {
    late HistoryRepository repository;
    late FixtureAuthRepository authRepository;
    late AuthCubit cubit;

    setUp(() {
      repository = HistoryRepository((_) async => []);
      authRepository = FixtureAuthRepository();
      cubit =
          AuthCubit(authRepository: authRepository, scanRepository: repository);
    });
    tearDown(() => cubit.close());

    test('login keeps the same fetched rows used for counters', () async {
      final rows = [savedScan('new'), savedScan('old', healthy: true)];
      repository.handler = (_) async => rows;
      await cubit.login(email: 'one@example.test', password: 'fixture');
      expect(cubit.state.status, AuthStatus.authenticated);
      expect(cubit.state.scanHistory, rows);
      expect(cubit.state.scanHistoryStatus, ScanHistoryStatus.ready);
      expect(cubit.state.user!.totalScans, 2);
      expect(cubit.state.user!.diseasesFound, 1);
      expect(repository.emails, ['one@example.test']);
      await Future<void>.delayed(Duration.zero);
    });

    test('login sends its token with history and saves it with the session',
        () async {
      String? tokenDuringHistory;
      repository.handler = (_) async {
        tokenDuringHistory = ApiSession.token;
        return [];
      };
      await cubit.login(email: 'one@example.test', password: 'fixture');
      expect(tokenDuringHistory, 'token-for-one@example.test');
      expect(ApiSession.token, 'token-for-one@example.test');
      await Future<void>.delayed(Duration.zero);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('session_token'), 'token-for-one@example.test');
    });

    test('sign-out forgets the token at once and asks the server to end it',
        () async {
      await cubit.login(email: 'one@example.test', password: 'fixture');
      await Future<void>.delayed(Duration.zero);
      final leaving = cubit.signOut();
      // Gone before the server has answered, or even been asked.
      expect(ApiSession.token, isNull);
      expect(authRepository.signedOutTokens, isEmpty);
      await leaving;
      expect(authRepository.signedOutTokens, ['token-for-one@example.test']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('session_token'), isNull);
      expect(prefs.getString('session_email'), isNull);
    });

    test('login history failure keeps login valid and reports history failure',
        () async {
      repository.handler =
          (_) async => throw Exception('fixture network error');
      await cubit.login(email: 'one@example.test', password: 'fixture');
      expect(cubit.state.status, AuthStatus.authenticated);
      expect(cubit.state.scanHistoryStatus, ScanHistoryStatus.failure);
      expect(cubit.state.scanHistory, isEmpty);
      await Future<void>.delayed(Duration.zero);
    });

    test('restored rows are ready without another fetch and owned immutably',
        () async {
      final rows = [savedScan('existing')];
      await cubit.restoreSession(user('one@example.test'), scanHistory: rows);
      rows.clear();
      expect(cubit.state.scanHistory.single.id, 'existing');
      expect(cubit.state.scanHistoryStatus, ScanHistoryStatus.ready);
      expect(cubit.state.user!.totalScans, 1);
      expect(repository.emails, isEmpty);
    });

    test(
        'refresh failures preserve saved rows and counters; empty success clears',
        () async {
      final rows = [savedScan('existing')];
      await cubit.restoreSession(user('one@example.test'), scanHistory: rows);
      repository.handler = (_) async => throw Exception('fixture failure');
      await cubit.refreshScanStats();
      expect(cubit.state.scanHistory, rows);
      expect(cubit.state.scanHistoryStatus, ScanHistoryStatus.failure);
      expect(cubit.state.user!.totalScans, 1);
      repository.handler = (_) async => [];
      await cubit.refreshScanStats();
      expect(cubit.state.scanHistory, isEmpty);
      expect(cubit.state.scanHistoryStatus, ScanHistoryStatus.ready);
      expect(cubit.state.user!.totalScans, 0);
      expect(cubit.state.user!.diseasesFound, 0);
    });

    test('newest request wins even when an older request finishes later',
        () async {
      await cubit.restoreSession(user('one@example.test'));
      final old = Completer<List<ScanModel>>();
      final latest = Completer<List<ScanModel>>();
      repository.handler =
          (_) => repository.emails.length == 1 ? old.future : latest.future;
      final first = cubit.refreshScanStats();
      final second = cubit.refreshScanStats();
      latest.complete([savedScan('new')]);
      await second;
      old.complete([savedScan('stale'), savedScan('extra')]);
      await first;
      expect(cubit.state.scanHistory.single.id, 'new');
      expect(cubit.state.user!.totalScans, 1);
    });

    test('refresh keeps profile edits made while fetching', () async {
      await cubit.restoreSession(user('one@example.test'));
      final pending = Completer<List<ScanModel>>();
      repository.handler = (_) => pending.future;
      final refresh = cubit.refreshScanStats();
      await cubit.updateProfile(fullName: 'Updated farmer', farmBlocks: 4);
      pending.complete([savedScan('new')]);
      await refresh;
      expect(cubit.state.user!.fullName, 'Updated farmer');
      expect(cubit.state.user!.farmBlocks, 4);
      expect(cubit.state.user!.totalScans, 1);
    });

    test('profile edits keep the account email, saved rows and history status',
        () async {
      final rows = [savedScan('existing')];
      await cubit.restoreSession(user('one@example.test'), scanHistory: rows);
      await cubit.updateProfile(fullName: 'Updated farmer');
      expect(cubit.state.user!.fullName, 'Updated farmer');
      expect(cubit.state.user!.email, 'one@example.test');
      expect(cubit.state.scanHistory, rows);
      expect(cubit.state.scanHistoryStatus, ScanHistoryStatus.ready);
      expect(authRepository.profileEmails, ['one@example.test']);
      await cubit.refreshScanStats();
      expect(repository.emails, ['one@example.test']);
    });

    test('recordScan refreshes matching owner without inventing rows or counts',
        () async {
      await cubit.restoreSession(user('one@example.test'));
      final pending = Completer<List<ScanModel>>();
      repository.handler = (_) => pending.future;
      cubit.recordScan(userEmail: 'other@example.test');
      cubit.recordScan(userEmail: '');
      expect(repository.emails, isEmpty);
      cubit.recordScan(userEmail: ' ONE@example.test ');
      expect(repository.emails, ['one@example.test']);
      expect(cubit.state.scanHistoryStatus, ScanHistoryStatus.loading);
      expect(cubit.state.scanHistory, isEmpty);
      expect(cubit.state.user!.totalScans, 0);
      final ready = cubit.stream.firstWhere(
          (state) => state.scanHistoryStatus == ScanHistoryStatus.ready);
      pending.complete([savedScan('saved')]);
      await ready;
      expect(cubit.state.scanHistory.single.id, 'saved');
      expect(cubit.state.user!.totalScans, 1);
    });

    test('late refresh cannot restore a signed-out account or its history',
        () async {
      await cubit.restoreSession(user('one@example.test'),
          scanHistory: [savedScan('old')]);
      final pending = Completer<List<ScanModel>>();
      final signOut = Completer<void>();
      repository.handler = (_) => pending.future;
      authRepository.onSignOut = () => signOut.future;
      final refresh = cubit.refreshScanStats();
      final leaving = cubit.signOut();
      expect(cubit.state.user, isNull);
      expect(cubit.state.scanHistory, isEmpty);
      pending.complete([savedScan('late')]);
      await refresh;
      expect(cubit.state.status, AuthStatus.unauthenticated);
      expect(cubit.state.scanHistory, isEmpty);
      signOut.complete();
      await leaving;
    });

    test('account replacement rejects old requests even for the same email',
        () async {
      await cubit.restoreSession(user('one@example.test'));
      final pending = Completer<List<ScanModel>>();
      repository.handler = (_) => pending.future;
      final refresh = cubit.refreshScanStats();
      await cubit.restoreSession(user('one@example.test'),
          scanHistory: [savedScan('new-session')]);
      pending.complete([savedScan('old-session')]);
      await refresh;
      expect(cubit.state.scanHistory.single.id, 'new-session');
    });

    test('account is cleared only after the server confirms deletion',
        () async {
      await cubit.restoreSession(user('one@example.test'),
          scanHistory: [savedScan('old')]);
      ApiSession.token = 'fixture-token';
      final pending = Completer<List<ScanModel>>();
      final deletion = Completer<void>();
      repository.handler = (_) => pending.future;
      authRepository.onDelete = () => deletion.future;
      final refresh = cubit.refreshScanStats();
      final deleting = cubit.deleteAccount();
      await Future<void>.delayed(Duration.zero);
      // Still signed in while the server has not answered.
      expect(cubit.state.user!.email, 'one@example.test');
      expect(ApiSession.token, 'fixture-token');
      deletion.complete();
      expect(await deleting, isTrue);
      expect(cubit.state.user, isNull);
      expect(cubit.state.scanHistory, isEmpty);
      expect(ApiSession.token, isNull);
      // A history reply arriving afterwards cannot bring the account back.
      pending.complete([savedScan('late')]);
      await refresh;
      expect(cubit.state.user, isNull);
      expect(cubit.state.scanHistory, isEmpty);
    });

    test('a failed deletion keeps the user signed in with their history',
        () async {
      SharedPreferences.setMockInitialValues({
        'session_email': 'one@example.test',
        'session_full_name': 'Fixture farmer',
        'session_token': 'fixture-token',
      });
      await cubit.restoreSession(user('one@example.test'),
          scanHistory: [savedScan('kept')]);
      ApiSession.token = 'fixture-token';
      authRepository.onDelete = () async => throw Exception('server down');
      expect(await cubit.deleteAccount(), isFalse);
      expect(cubit.state.user!.email, 'one@example.test');
      expect(cubit.state.scanHistory.single.id, 'kept');
      expect(ApiSession.token, 'fixture-token');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('session_email'), 'one@example.test');
      expect(prefs.getString('session_token'), 'fixture-token');
    });

    test('closing or having no account prevents late history emissions',
        () async {
      await cubit.refreshScanStats();
      expect(repository.emails, isEmpty);
      await cubit.restoreSession(user('one@example.test'));
      final pending = Completer<List<ScanModel>>();
      repository.handler = (_) => pending.future;
      final refresh = cubit.refreshScanStats();
      await cubit.close();
      pending.complete([savedScan('late')]);
      await refresh;
      expect(cubit.state.scanHistory, isEmpty);
    });
  });
}
