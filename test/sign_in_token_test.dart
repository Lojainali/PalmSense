import 'package:flutter_test/flutter_test.dart';
import 'package:palmsense/app.dart';
import 'package:palmsense/core/constants/api_constants.dart';
import 'package:palmsense/data/repositories/app_preferences.dart';
import 'package:palmsense/data/repositories/auth_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => ApiSession.token = null);

  test('a login reply must carry a sign-in token', () {
    final account = SignedInAccount.fromReply(
        '{"status":"success","user":{"email":"farmer@example.test"},"token":"abc"}');
    expect(account.token, 'abc');
    expect(account.user['email'], 'farmer@example.test');
    for (final reply in [
      '{"status":"success","user":{"email":"farmer@example.test"}}',
      '{"status":"success","user":{},"token":""}',
      '{"status":"success","user":{},"token":7}',
      '[]',
    ]) {
      expect(
          () => SignedInAccount.fromReply(reply),
          throwsA(predicate((error) =>
              error.toString().contains(SignedInAccount.missingTokenMessage))));
    }
  });

  test('requests carry the token only while signed in', () {
    expect(ApiSession.headers, isEmpty);
    ApiSession.token = 'abc';
    expect(ApiSession.headers, {'Authorization': 'Bearer abc'});
    ApiSession.token = '';
    expect(ApiSession.token, isNull);
    expect(ApiSession.headers, isEmpty);
  });

  test('the device session keeps the token until it is cleared', () async {
    SharedPreferences.setMockInitialValues({});
    await DeviceSessionService.saveSession(
        email: 'farmer@example.test', fullName: 'Fixture farmer', token: 'abc');
    expect((await DeviceSessionService.getSavedSession())!['token'], 'abc');
    await DeviceSessionService.clearSession();
    expect(await DeviceSessionService.getSavedSession(), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('session_token'), isNull);
  });

  testWidgets('a session saved before sign-in tokens must sign in again',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'session_email': 'farmer@example.test',
      'session_full_name': 'Fixture farmer',
    });
    final preferences = await AppPreferences.load();
    await tester.pumpWidget(PalmSenseApp(preferences: preferences));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(ApiSession.token, isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('session_email'), isNull);
    expect(tester.takeException(), isNull);
  });
}
