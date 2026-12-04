import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/models/user_model.dart';
import 'package:palmsense/data/repositories/scan_repository.dart';
import 'package:palmsense/logic/auth/auth_cubit.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/logic/scan/scan_cubit.dart';
import 'package:palmsense/presentation/main_shell/main_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NoHistory extends ScanRepository {
  @override
  Future<List<ScanModel>> fetchScanHistory({required String userEmail}) async =>
      const [];
}

UserModel farm(int blocks) => UserModel(
      fullName: 'Fixture farmer',
      email: 'farmer@example.test',
      farmName: 'Fixture farm',
      totalScans: 0,
      diseasesFound: 0,
      farmBlocks: blocks,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('each farm block has a name, Block A first', () {
    expect(farm(1).blockLabels, ['Block A']);
    expect(farm(3).blockLabels, ['Block A', 'Block B', 'Block C']);
    expect(
        farm(28).blockLabels.sublist(25), ['Block Z', 'Block AA', 'Block AB']);
    expect(farm(0).blockLabels, ['Block A']);
    expect(farm(100000).blockLabels, hasLength(UserModel.maxBlockChoices));
    expect(farm(100000).blockLabels.last, 'Block CV');
  });

  var cameras = 0;
  var galleries = 0;

  /// The Scan button's sheet for a farm with [blocks] blocks, after an
  /// earlier scan was saved under [remembered].
  Future<ScanCubit> showSheet(WidgetTester tester,
      {int blocks = 3, bool arabic = false, String remembered = ''}) async {
    cameras = 0;
    galleries = 0;
    final auth = AuthCubit(scanRepository: NoHistory());
    final language = LanguageCubit();
    final scan = ScanCubit(authCubit: auth)..blockLabel = remembered;
    addTearDown(auth.close);
    addTearDown(language.close);
    addTearDown(scan.close);
    if (arabic) await language.select('ar');
    await auth.restoreSession(farm(blocks), scanHistory: null);
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: auth),
        BlocProvider.value(value: language),
        BlocProvider.value(value: scan),
      ],
      child: MaterialApp(
          home: Scaffold(
              body: ScanSourceSheet(
                  onCamera: () => cameras++, onGallery: () => galleries++))),
    ));
    await tester.pumpAndSettle();
    return scan;
  }

  testWidgets('new scans are saved under the block chosen on the sheet',
      (tester) async {
    final scan = await showSheet(tester);
    expect(find.byKey(const Key('scan-block')), findsOneWidget);
    expect(find.text("Palm's block"), findsOneWidget);
    expect(scan.blockLabel, 'Block A');

    await tester.tap(find.text('Block A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block C').last);
    await tester.pumpAndSettle();
    expect(scan.blockLabel, 'Block C');

    await tester.tap(find.text('Camera'));
    await tester.tap(find.text('Gallery'));
    expect((cameras, galleries), (1, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a farm with one block has no choice; scans go to Block A',
      (tester) async {
    final scan = await showSheet(tester, blocks: 1);
    expect(find.byKey(const Key('scan-block')), findsNothing);
    expect(find.text('Camera'), findsOneWidget);
    expect(scan.blockLabel, 'Block A');
  });

  testWidgets('the last block chosen stays selected', (tester) async {
    final scan = await showSheet(tester, remembered: 'Block B');
    expect(find.text('Block B'), findsOneWidget);
    expect(scan.blockLabel, 'Block B');
  });

  testWidgets('a block the farm no longer has falls back to Block A',
      (tester) async {
    final scan = await showSheet(tester, blocks: 2, remembered: 'Block E');
    expect(find.text('Block A'), findsOneWidget);
    expect(scan.blockLabel, 'Block A');
  });

  testWidgets('the block choice is in Arabic too', (tester) async {
    await showSheet(tester, arabic: true);
    expect(find.text('كتلة النخلة'), findsOneWidget);
    expect(find.text('الكاميرا'), findsOneWidget);
  });
}
