import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/core/routes/app_routes.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/repositories/auth_repository.dart';
import 'package:palmsense/data/repositories/scan_repository.dart';
import 'package:palmsense/logic/auth/auth_cubit.dart';
import 'package:palmsense/logic/auth/auth_state.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/presentation/auth/login_screen.dart';
import 'package:palmsense/presentation/auth/signup_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class OfflineHistory extends ScanRepository {
  int fetches = 0;

  @override
  Future<List<ScanModel>> fetchScanHistory({required String userEmail}) async {
    fetches++;
    throw Exception('fixture offline');
  }
}

class FixtureAuth extends AuthRepository {
  @override
  Future<SignedInAccount> signIn({
    required String email,
    required String password,
  }) async =>
      SignedInAccount(
          {'email': email, 'fullName': 'Fixture farmer'}, 'fixture-token');

  @override
  Future<SignedInAccount> signUp({
    required String email,
    required String password,
    required String fullName,
    required String farmName,
    required String location,
    int farmBlocks = 1,
    int totalPalmCount = 0,
  }) async =>
      SignedInAccount({'email': email}, 'fixture-token');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<List<String?>> showAuthScreen(
      WidgetTester tester, AuthCubit auth, Widget screen) async {
    final pushed = <String?>[];
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: auth),
        BlocProvider(create: (_) => LanguageCubit()),
      ],
      child: MaterialApp(
        home: screen,
        onGenerateRoute: (settings) {
          pushed.add(settings.name);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('Main shell')),
          );
        },
      ),
    ));
    return pushed;
  }

  testWidgets('login opens Home once; later history updates do not navigate',
      (tester) async {
    final history = OfflineHistory();
    final auth =
        AuthCubit(authRepository: FixtureAuth(), scanRepository: history);
    addTearDown(auth.close);
    final pushed = await showAuthScreen(tester, auth, const LoginScreen());
    await auth.login(email: 'farmer@example.test', password: 'fixture');
    expect(auth.state.status, AuthStatus.authenticated);
    expect(auth.state.scanHistoryStatus, ScanHistoryStatus.failure);
    await tester.pump();
    // Home retries the failed history while Login is still animating out.
    await auth.refreshScanStats();
    await tester.pump();
    await auth.refreshScanStats();
    await tester.pumpAndSettle();
    expect(history.fetches, 3);
    expect(pushed, [AppRoutes.mainShell]);
    expect(find.text('Main shell'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('login validation errors still show each message',
      (tester) async {
    final auth = AuthCubit(
        authRepository: FixtureAuth(), scanRepository: OfflineHistory());
    addTearDown(auth.close);
    final pushed = await showAuthScreen(tester, auth, const LoginScreen());
    await auth.login(email: '', password: '');
    await tester.pump();
    expect(find.text('Please fill in all fields'), findsOneWidget);
    await auth.login(email: 'not-an-email', password: 'fixture');
    await tester.pump();
    expect(find.textContaining('valid email address'), findsOneWidget);
    expect(pushed, isEmpty);
  });

  testWidgets('signup opens Home once; later history updates do not navigate',
      (tester) async {
    final history = OfflineHistory();
    final auth =
        AuthCubit(authRepository: FixtureAuth(), scanRepository: history);
    addTearDown(auth.close);
    final pushed = await showAuthScreen(tester, auth, const SignUpScreen());
    await auth.signUp(
      fullName: 'Fixture farmer',
      email: 'farmer@example.test',
      password: 'fixture',
      confirmPassword: 'fixture',
      farmName: 'Fixture farm',
      location: 'Egypt',
    );
    expect(auth.state.status, AuthStatus.authenticated);
    await tester.pump();
    await auth.refreshScanStats();
    await tester.pump();
    await auth.refreshScanStats();
    await tester.pumpAndSettle();
    expect(history.fetches, 2);
    expect(pushed, [AppRoutes.mainShell]);
    expect(find.text('Main shell'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
