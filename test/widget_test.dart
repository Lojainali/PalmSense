import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/app.dart';
import 'package:palmsense/data/repositories/app_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('a fresh installation opens the sign-in screen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await AppPreferences.load();
    await tester.pumpWidget(PalmSenseApp(preferences: preferences));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.byType(EditableText), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
