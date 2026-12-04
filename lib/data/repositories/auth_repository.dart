import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../core/constants/api_constants.dart';

class AuthRepository {
  final http.Client Function() _clientFactory;

  AuthRepository({http.Client Function()? clientFactory})
      : _clientFactory = clientFactory ?? http.Client.new;

  Future<SignedInAccount> signUp({
    required String email,
    required String password,
    required String fullName,
    required String farmName,
    required String location,
    int farmBlocks = 1,
    int totalPalmCount = 0,
  }) async {
    await ApiConstants.autoDetectServer();
    try {
      final response = await http
          .post(
            Uri.parse(ApiConstants.signUp),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'fullName': fullName,
              'email': email,
              'password': password,
              'farmName': farmName,
              'location': location,
              'farmBlocks': farmBlocks,
              'totalPalmCount': totalPalmCount,
            }),
          )
          .timeout(ApiConstants.wait(5));

      if (response.statusCode == 200 || response.statusCode == 201) {
        return SignedInAccount.fromReply(response.body);
      } else {
        final err = jsonDecode(response.body);
        final detail = err['detail'];
        if (detail is List && detail.isNotEmpty) {
          throw Exception(detail[0]['msg'] ?? 'Invalid input data.');
        }
        throw Exception(detail ?? 'Registration failed.');
      }
    } catch (e) {
      if (e is Exception && !e.toString().contains('Server connection')) {
        rethrow;
      }
      try {
        await ApiConstants.autoDetectServer();
        final retry = await http
            .post(
              Uri.parse(ApiConstants.signUp),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'fullName': fullName,
                'email': email,
                'password': password,
                'farmName': farmName,
                'location': location,
                'farmBlocks': farmBlocks,
                'totalPalmCount': totalPalmCount,
              }),
            )
            .timeout(ApiConstants.wait(5));
        if (retry.statusCode == 200 || retry.statusCode == 201) {
          return SignedInAccount.fromReply(retry.body);
        }
      } catch (_) {}
      throw Exception(
          'Server connection failed. Make sure PalmSense server is running on your network.');
    }
  }

  Future<SignedInAccount> signIn({
    required String email,
    required String password,
  }) async {
    // Ensure active server is detected across changing Wi-Fi networks
    await ApiConstants.autoDetectServer();
    final credentials = {'email': email, 'password': password};
    try {
      final response = await _postJson(ApiConstants.signIn, credentials);

      if (response.statusCode == 200) {
        return SignedInAccount.fromReply(response.body);
      } else {
        final err = jsonDecode(response.body);
        final detail = err['detail'];
        if (detail is List && detail.isNotEmpty) {
          throw Exception(detail[0]['msg'] ?? 'Invalid email or password.');
        }
        throw Exception(detail ?? 'Invalid email or password.');
      }
    } catch (e) {
      // The server's own answers are shown as they are, never retried.
      if (e.toString().contains('Invalid email or password') ||
          e.toString().contains('Email is already registered') ||
          e.toString().contains('Too many failed sign-ins') ||
          e.toString().contains(SignedInAccount.missingTokenMessage)) {
        rethrow;
      }
      // Re-detect server and retry once on network error
      try {
        await ApiConstants.autoDetectServer();
        final retry = await _postJson(ApiConstants.signIn, credentials);
        if (retry.statusCode == 200) {
          return SignedInAccount.fromReply(retry.body);
        }
      } catch (_) {}
      throw Exception(
          'Server connection error. Please make sure PalmSense server is running on your network.');
    }
  }

  Future<http.Response> _postJson(String url, Map<String, String> body) async {
    final client = _clientFactory();
    try {
      return await client
          .post(Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(body))
          .timeout(ApiConstants.wait(5));
    } finally {
      client.close();
    }
  }

  /// Completes only when the server confirms the save; otherwise throws
  /// [ProfileSaveException]. Null fields are not sent, so they stay unchanged.
  Future<void> updateProfile({
    required String email,
    String? fullName,
    String? farmName,
    String? location,
    int? farmBlocks,
    int? totalPalmCount,
  }) async {
    final client = _clientFactory();
    try {
      final response = await client
          .put(
            Uri.parse(ApiConstants.updateProfile),
            headers: {
              'Content-Type': 'application/json',
              ...ApiSession.headers
            },
            body: jsonEncode({
              'email': email,
              if (fullName != null) 'fullName': fullName,
              if (farmName != null) 'farmName': farmName,
              if (location != null) 'location': location,
              if (farmBlocks != null) 'farmBlocks': farmBlocks,
              if (totalPalmCount != null) 'totalPalmCount': totalPalmCount,
            }),
          )
          .timeout(ApiConstants.wait(8));
      final data =
          response.statusCode == 200 ? jsonDecode(response.body) : null;
      if (data is! Map || data['status'] != 'success') {
        throw ProfileSaveException(
            'Profile was not saved (HTTP ${response.statusCode}).');
      }
    } on ProfileSaveException {
      rethrow;
    } catch (error) {
      throw ProfileSaveException('Profile was not saved: $error');
    } finally {
      client.close();
    }
  }

  /// Asks the server to end the session of [token]. Best effort: the phone has
  /// already forgotten the token, and an unreachable server cannot undo that.
  Future<void> signOut({String? token}) async {
    if (token == null || token.isEmpty) return;
    final client = _clientFactory();
    try {
      await client.post(Uri.parse(ApiConstants.signOut), headers: {
        'Authorization': 'Bearer $token'
      }).timeout(ApiConstants.wait(5));
    } catch (_) {
      // The token still expires on the server after 30 days.
    } finally {
      client.close();
    }
  }

  /// Completes only when the server confirms the deletion; otherwise throws.
  Future<void> deleteAccount({required String email}) async {
    final client = _clientFactory();
    try {
      final response = await client
          .delete(
            Uri.parse(ApiConstants.deleteAccount),
            headers: {
              'Content-Type': 'application/json',
              ...ApiSession.headers
            },
            body: jsonEncode({'email': email}),
          )
          .timeout(ApiConstants.wait(8));
      final data =
          response.statusCode == 200 ? jsonDecode(response.body) : null;
      if (data is! Map || data['status'] != 'success') {
        throw Exception(
            'Account was not deleted (HTTP ${response.statusCode}).');
      }
    } finally {
      client.close();
    }
  }

  /// Fetches the signed-in user's profile with the saved sign-in token.
  /// Used by SplashScreen for silent session restoration.
  /// Returns null when the saved session is no longer valid: the account was
  /// deleted (HTTP 404) or the token was signed out or expired (401/403).
  Future<Map<String, dynamic>?> getUserDoc({required String email}) async {
    await ApiConstants.autoDetectServer();
    final uri = Uri.parse(
        '${ApiConstants.updateProfile}?email=${Uri.encodeComponent(email)}');
    final response = await http
        .get(uri, headers: ApiSession.headers)
        .timeout(ApiConstants.wait(6));
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data['user'] as Map<String, dynamic>? ?? {};
    } else if (const {401, 403, 404}.contains(response.statusCode)) {
      return null;
    }
    throw Exception('Failed to restore session: ${response.statusCode}');
  }
}

/// A signed-in account: its profile and the token that proves the sign-in on
/// later requests.
class SignedInAccount {
  final Map<String, dynamic> user;
  final String token;
  const SignedInAccount(this.user, this.token);

  static const missingTokenMessage =
      'The server did not return a sign-in token. Restart it with the latest version.';

  /// Reads a successful login or sign-up reply. A reply without a token comes
  /// from a server older than sign-in tokens, and is refused.
  factory SignedInAccount.fromReply(String body) {
    final data = jsonDecode(body);
    final token = data is Map ? data['token'] : null;
    if (token is! String || token.isEmpty) {
      throw Exception(missingTokenMessage);
    }
    final user = data['user'];
    return SignedInAccount(
        user is Map<String, dynamic> ? user : <String, dynamic>{}, token);
  }
}

class ProfileSaveException implements Exception {
  final String message;
  const ProfileSaveException(this.message);

  @override
  String toString() => message;
}
