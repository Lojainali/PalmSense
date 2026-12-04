import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:palmsense/core/constants/api_constants.dart';
import 'package:palmsense/data/repositories/auth_repository.dart';

void main() {
  // A cloud build's address; no local server is looked for.
  setUp(() => ApiConstants.setServerUrl('https://palmsense.example.test'));
  tearDown(() => ApiConstants.setServerUrl('http://127.0.0.1:8000'));

  Future<void> expectSignInError(MockClient client, String message) =>
      expectLater(
        AuthRepository(clientFactory: () => client)
            .signIn(email: 'farmer@example.com', password: 'secret'),
        throwsA(predicate((error) => error.toString().contains(message))),
      );

  test('a cloud address is kept instead of a server on the local network',
      () async {
    expect(await ApiConstants.autoDetectServer(),
        'https://palmsense.example.test/api/v1');
  });

  test('a sign-in locked after failures shows the reason and is not retried',
      () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      expect(request.url.toString(),
          'https://palmsense.example.test/api/v1/auth/login');
      return http.Response(
          jsonEncode(
              {'detail': 'Too many failed sign-ins. Try again in 15 minutes.'}),
          429);
    });
    await expectSignInError(
        client, 'Too many failed sign-ins. Try again in 15 minutes.');
    expect(calls, 1);
  });

  test('a wrong password is not retried', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response(
          jsonEncode({'detail': 'Invalid email or password.'}), 401);
    });
    await expectSignInError(client, 'Invalid email or password.');
    expect(calls, 1);
  });

  test('a cloud server, which may first have to start, is given longer',
      () {
    expect(ApiConstants.wait(5), const Duration(seconds: 20));
    ApiConstants.setServerUrl('http://127.0.0.1:8000');
    expect(ApiConstants.wait(5), const Duration(seconds: 5));
  });

  test('no answer is tried once more, then reported as a connection error',
      () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      throw http.ClientException('offline');
    });
    await expectSignInError(client, 'Server connection error');
    expect(calls, 2);
  });
}
