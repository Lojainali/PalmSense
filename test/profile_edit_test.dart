import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/models/user_model.dart';
import 'package:palmsense/data/repositories/auth_repository.dart';
import 'package:palmsense/data/repositories/avatar_store.dart';
import 'package:palmsense/data/repositories/scan_repository.dart';
import 'package:palmsense/logic/auth/auth_cubit.dart';
import 'package:palmsense/logic/auth/auth_state.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/presentation/profile/edit_profile_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const farmer = UserModel(
  fullName: 'Fixture farmer',
  email: 'farmer@example.test',
  farmName: 'Fixture farm',
  location: 'Egypt',
  totalScans: 1,
  diseasesFound: 1,
  farmBlocks: 1,
);

class RecordingAuth extends AuthRepository {
  final profileEmails = <String>[];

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

class NoFetchHistory extends ScanRepository {
  int fetches = 0;

  @override
  Future<List<ScanModel>> fetchScanHistory({required String userEmail}) async {
    fetches++;
    return const [];
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('email is read-only; saving keeps account and loaded history',
      (tester) async {
    final authRepository = RecordingAuth();
    final history = NoFetchHistory();
    final auth =
        AuthCubit(authRepository: authRepository, scanRepository: history);
    addTearDown(auth.close);
    final saved =
        ScanModel.fromJson({'id': 'saved', 'predictedClass': 'Leaf Spots'});
    await auth.restoreSession(farmer, scanHistory: [saved]);
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: auth),
        BlocProvider(create: (_) => LanguageCubit()),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const EditProfileScreen())),
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();

    final email = tester.widget<TextField>(
        find.widgetWithText(TextField, 'farmer@example.test'));
    expect(email.readOnly, isTrue);
    expect(email.enabled, isFalse);
    expect(find.text('Email address changes are not available yet.'),
        findsOneWidget);

    await tester.enterText(
        find.widgetWithText(TextField, 'Fixture farmer'), 'Updated farmer');
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    expect(auth.state.user!.fullName, 'Updated farmer');
    expect(auth.state.user!.email, farmer.email);
    expect(auth.state.scanHistory.single.id, 'saved');
    expect(auth.state.scanHistoryStatus, ScanHistoryStatus.ready);
    expect(authRepository.profileEmails, [farmer.email]);
    expect(history.fetches, 0);
    expect(find.text('Open editor'), findsOneWidget);
  });

  testWidgets('a picked picture is kept only after Save Changes',
      (tester) async {
    final authRepository = RecordingAuth();
    final avatars = FakeAvatars();
    final auth = AuthCubit(
        authRepository: authRepository,
        scanRepository: NoFetchHistory(),
        avatarStore: avatars);
    addTearDown(auth.close);
    await auth.restoreSession(farmer, scanHistory: const []);
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: auth),
        BlocProvider(create: (_) => LanguageCubit()),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => EditProfileScreen(
                          pickImagePath: () async => '/picked/leaf.jpg'))),
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    ));
    Future<void> openAndPick() async {
      await tester.tap(find.text('Open editor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change Profile Picture'));
      await tester.pump();
    }

    // Leaving without saving keeps the old (no) picture.
    await openAndPick();
    expect(find.byKey(const Key('avatar-pending-note')), findsOneWidget);
    expect(auth.state.user!.avatarPath, isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(auth.state.user!.avatarPath, isNull);
    expect(avatars.saved, isEmpty);

    // Save Changes keeps it; the unchanged name is not sent to the server.
    await openAndPick();
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(avatars.saved, ['/picked/leaf.jpg']);
    expect(auth.state.user!.avatarPath, '/kept/farmer@example.test.img');
    expect(authRepository.profileEmails, isEmpty);
    expect(find.text('Open editor'), findsOneWidget);
  });
}

class FakeAvatars extends AvatarStore {
  final saved = <String>[];

  @override
  Future<String?> pathFor(String email) async => null;

  @override
  Future<String?> save(String email, File picked) async {
    saved.add(picked.path);
    return '/kept/$email.img';
  }

  @override
  Future<void> delete(String email) async {}
}
