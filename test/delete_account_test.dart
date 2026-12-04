import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:palmsense/core/routes/app_routes.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/models/user_model.dart';
import 'package:palmsense/data/repositories/auth_repository.dart';
import 'package:palmsense/data/repositories/scan_repository.dart';
import 'package:palmsense/logic/auth/auth_cubit.dart';
import 'package:palmsense/logic/auth/auth_state.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/logic/theme/theme_cubit.dart';
import 'package:palmsense/presentation/profile/edit_profile_screen.dart';
import 'package:palmsense/presentation/profile/profile_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const farmer = UserModel(
  fullName: 'Fixture farmer',
  email: 'farmer@example.test',
  farmName: 'Fixture farm',
  totalScans: 0,
  diseasesFound: 0,
  farmBlocks: 1,
);

class DeletingAuth extends AuthRepository {
  int deletes = 0;
  Object? failure;

  @override
  Future<void> deleteAccount({required String email}) async {
    deletes++;
    if (failure != null) throw failure!;
  }
}

class NoHistory extends ScanRepository {
  @override
  Future<List<ScanModel>> fetchScanHistory({required String userEmail}) async =>
      const [];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('AuthRepository.deleteAccount', () {
    test('succeeds only on a confirmed server reply and closes the client',
        () async {
      final replies = <http.Response>[
        http.Response(jsonEncode({'status': 'success'}), 200),
        http.Response('{"detail":"Account not found."}', 404),
        http.Response('not json', 200),
      ];
      for (final reply in replies) {
        var closed = false;
        late http.Request sent;
        final repository = AuthRepository(
            clientFactory: () => _Closing(MockClient((request) async {
                  sent = request;
                  return reply;
                }), () => closed = true));
        final result = repository.deleteAccount(email: 'farmer@example.test');
        if (identical(reply, replies.first)) {
          await result;
          expect(sent.method, 'DELETE');
          expect(jsonDecode(sent.body), {'email': 'farmer@example.test'});
        } else {
          await expectLater(result, throwsA(isA<Exception>()));
        }
        expect(closed, isTrue);
      }
    });
  });

  group('screens', () {
    late DeletingAuth authRepository;
    late AuthCubit auth;

    Future<void> show(WidgetTester tester, Widget home) async {
      tester.view.physicalSize = const Size(600, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      authRepository = DeletingAuth();
      auth = AuthCubit(
          authRepository: authRepository, scanRepository: NoHistory());
      final theme = ThemeCubit();
      addTearDown(auth.close);
      addTearDown(theme.close);
      await auth.restoreSession(farmer, scanHistory: const []);
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: auth),
          BlocProvider(create: (_) => LanguageCubit()),
          BlocProvider.value(value: theme),
        ],
        child: MaterialApp(
          home: home,
          onGenerateRoute: (settings) => MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => Scaffold(body: Text('route ${settings.name}')),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    final deleteButton = find.byKey(const Key('delete-account-button'));

    testWidgets('Profile has Sign Out but no Delete Account', (tester) async {
      await show(tester, const Scaffold(body: ProfileScreen()));
      expect(find.text('Sign Out'), findsOneWidget);
      expect(find.text('Delete Account'), findsNothing);
    });

    testWidgets(
        'Edit Profile has a separate delete section; Cancel does nothing',
        (tester) async {
      await show(tester, const EditProfileScreen());
      expect(find.text('Delete account'), findsOneWidget);
      await tester.ensureVisible(deleteButton);
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      expect(find.text('Delete permanently'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(authRepository.deletes, 0);
      expect(auth.state.status, AuthStatus.authenticated);
    });

    testWidgets('a failed deletion stays signed in and on the page',
        (tester) async {
      await show(tester, const EditProfileScreen());
      authRepository.failure = Exception('server down');
      await tester.ensureVisible(deleteButton);
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete permanently'));
      await tester.pumpAndSettle();
      expect(authRepository.deletes, 1);
      expect(
          find.textContaining('The account was not deleted'), findsOneWidget);
      expect(find.text('Account permanently deleted'), findsNothing);
      expect(auth.state.user!.email, farmer.email);
      expect(deleteButton, findsOneWidget);
    });

    testWidgets('a confirmed deletion signs out and opens Login',
        (tester) async {
      await show(tester, const EditProfileScreen());
      await tester.ensureVisible(deleteButton);
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete permanently'));
      await tester.pumpAndSettle();
      expect(authRepository.deletes, 1);
      expect(auth.state.user, isNull);
      expect(find.text('route ${AppRoutes.login}'), findsOneWidget);
      expect(find.text('Account permanently deleted'), findsOneWidget);
    });
  });
}

class _Closing extends http.BaseClient {
  final http.Client inner;
  final void Function() onClose;
  _Closing(this.inner, this.onClose);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      inner.send(request);

  @override
  void close() {
    onClose();
    inner.close();
  }
}
