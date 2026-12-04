import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/models/user_model.dart';
import 'package:palmsense/data/repositories/auth_repository.dart';
import 'package:palmsense/data/repositories/avatar_store.dart';
import 'package:palmsense/data/repositories/scan_repository.dart';
import 'package:palmsense/logic/auth/auth_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';

UserModel user(String email) => UserModel(
      fullName: 'Fixture farmer',
      email: email,
      farmName: 'Fixture farm',
      totalScans: 0,
      diseasesFound: 0,
      farmBlocks: 1,
    );

class NoHistory extends ScanRepository {
  @override
  Future<List<ScanModel>> fetchScanHistory({required String userEmail}) async =>
      const [];
}

class OfflineAuth extends AuthRepository {
  @override
  Future<void> deleteAccount({required String email}) async {}
}

void main() {
  late Directory base;
  late AvatarStore store;
  late File picked;

  setUp(() async {
    SharedPreferences.setMockInitialValues(
        {'avatar_path': 'old-shared-cache-photo.jpg'});
    base = await Directory.systemTemp.createTemp('palmsense_avatar_');
    store = AvatarStore(baseDirectory: () async => base);
    picked = await File('${base.path}/picked.jpg').writeAsBytes([1, 2, 3]);
  });
  tearDown(() => base.delete(recursive: true));

  test('keeps a private copy per account and replaces the old picture',
      () async {
    final first = await store.save('One@Example.test ', picked);
    expect(first, isNotNull);
    expect(first, startsWith('${base.path}${Platform.pathSeparator}avatars'));
    expect(await File(first!).readAsBytes(), [1, 2, 3]);
    // Deleting the picker's cache file does not lose the picture.
    await picked.delete();
    expect(await store.pathFor('one@example.test'), first);
    expect(await store.pathFor('two@example.test'), isNull);

    final newer = await File('${base.path}/newer.jpg').writeAsBytes([4]);
    final second = await store.save('one@example.test', newer);
    expect(second, isNot(first));
    expect(await File(first).exists(), isFalse);
    expect(await store.pathFor('one@example.test'), second);

    await store.delete('one@example.test');
    expect(await store.pathFor('one@example.test'), isNull);
  });

  test('each account restores only its own picture, never the shared one',
      () async {
    final auth = AuthCubit(
        authRepository: OfflineAuth(),
        scanRepository: NoHistory(),
        avatarStore: store);
    addTearDown(auth.close);
    await auth.restoreSession(user('one@example.test'), scanHistory: const []);
    expect(auth.state.user!.avatarPath, isNull);
    expect(await auth.saveAvatar(picked), isTrue);
    final saved = auth.state.user!.avatarPath;
    expect(saved, isNotNull);

    await auth.restoreSession(
        user('two@example.test').copyWith(avatarPath: saved),
        scanHistory: const []);
    expect(auth.state.user!.avatarPath, isNull);

    await auth.restoreSession(user('one@example.test'), scanHistory: const []);
    expect(auth.state.user!.avatarPath, saved);

    await auth.deleteAccount();
    expect(await store.pathFor('one@example.test'), isNull);
  });

  test('a picture that cannot be copied is not saved', () async {
    final auth = AuthCubit(
        authRepository: OfflineAuth(),
        scanRepository: NoHistory(),
        avatarStore: store);
    addTearDown(auth.close);
    await auth.restoreSession(user('one@example.test'), scanHistory: const []);
    expect(await auth.saveAvatar(File('${base.path}/missing.jpg')), isFalse);
    expect(auth.state.user!.avatarPath, isNull);
  });
}
