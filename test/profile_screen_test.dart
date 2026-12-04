import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/data/models/scan_model.dart';
import 'package:palmsense/data/models/user_model.dart';
import 'package:palmsense/data/repositories/scan_repository.dart';
import 'package:palmsense/logic/auth/auth_cubit.dart';
import 'package:palmsense/logic/language/language_cubit.dart';
import 'package:palmsense/logic/theme/theme_cubit.dart';
import 'package:palmsense/presentation/profile/profile_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NoHistory extends ScanRepository {
  @override
  Future<List<ScanModel>> fetchScanHistory({required String userEmail}) async =>
      const [];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final arabic in [false, true]) {
    testWidgets(
        'disease counter is labelled as model results (Arabic: $arabic)',
        (tester) async {
      tester.view.physicalSize = const Size(600, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = AuthCubit(scanRepository: NoHistory());
      final language = LanguageCubit();
      final theme = ThemeCubit();
      addTearDown(auth.close);
      addTearDown(language.close);
      addTearDown(theme.close);
      if (arabic) await language.select('ar');
      await auth.restoreSession(
          const UserModel(
            fullName: 'Fixture farmer',
            email: 'farmer@example.test',
            farmName: 'Fixture farm',
            totalScans: 25,
            diseasesFound: 25,
            farmBlocks: 6,
          ),
          scanHistory: null);
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: auth),
          BlocProvider.value(value: language),
          BlocProvider.value(value: theme),
        ],
        child: const MaterialApp(home: Scaffold(body: ProfileScreen())),
      ));
      await tester.pumpAndSettle();
      expect(find.text(arabic ? 'فحوصات\nبنتيجة مرض' : 'Disease\nResults'),
          findsOneWidget);
      expect(find.text('Diseases\nFound'), findsNothing);
      expect(find.text('الإصابات\nالمكتشفة'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
