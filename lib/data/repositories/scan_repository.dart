import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../../core/constants/api_constants.dart';
import '../models/scan_model.dart';
import 'scan_photo_store.dart';

class ScanRepository {
  final http.Client Function() _clientFactory;
  final Future<String> Function() _discoverServer;
  final ScanPhotoStore _photoStore;
  final Duration requestTimeout;
  http.Client? _activeClient;
  int _attempt = 0;

  ScanRepository({
    http.Client Function()? clientFactory,
    Future<String> Function()? discoverServer,
    ScanPhotoStore? photoStore,
    this.requestTimeout = const Duration(seconds: 30),
  })  : _clientFactory = clientFactory ?? http.Client.new,
        _discoverServer = discoverServer ?? ApiConstants.autoDetectServer,
        _photoStore = photoStore ?? ScanPhotoStore();

  void cancelPending() {
    _attempt++;
    _activeClient?.close();
    _activeClient = null;
  }

  /// Uploads palm leaf image to the prediction endpoint and returns the result.
  /// The backend stores the scan in scans_db.json (SEPARATE from users_db.json).
  Future<Map<String, dynamic>> predictLeaf({
    required File imageFile,
    required String userEmail,
    String blockLabel = '',
  }) async {
    cancelPending();
    final attempt = _attempt;
    final client = _clientFactory();
    _activeClient = client;
    void checkActive() {
      if (attempt != _attempt) {
        throw const ScanRequestException('Scan cancelled.');
      }
    }

    Future<Map<String, dynamic>> perform() async {
      final baseUrl = await _discoverServer();
      checkActive();
      final request =
          http.MultipartRequest('POST', Uri.parse('$baseUrl/predict'))
            ..headers.addAll(ApiSession.headers)
            ..fields['userEmail'] = userEmail
            ..fields['blockLabel'] = blockLabel;
      request.files
          .add(await http.MultipartFile.fromPath('image', imageFile.path));
      checkActive();
      final streamedResponse = await client.send(request);
      final response = await http.Response.fromStream(streamedResponse);
      checkActive();
      if (response.statusCode != 200) {
        throw ScanRequestException(switch (response.statusCode) {
          400 =>
            'This image could not be read. Choose a JPEG, PNG or WebP image.',
          401 || 403 => 'Your sign-in has ended. Sign out and sign in again.',
          413 =>
            'This image is too large. Choose a smaller image (up to 10 MB).',
          503 =>
            'The image analysis service is not ready. Start the server and try again.',
          _ =>
            'The image analysis service could not complete the scan. Please try again.',
        });
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      return decoded;
    }

    try {
      final data = await perform().timeout(requestTimeout);
      // The server keeps only the photo's hash; keep the photo for History.
      final scan = data['scan'];
      if (scan is Map && scan['id'] is String) {
        await _photoStore.save(scan['id'] as String, imageFile);
      }
      return data;
    } finally {
      client.close();
      if (attempt == _attempt) {
        _attempt++;
        _activeClient = null;
      }
    }
  }

  /// Saves scan record — already persisted by backend /predict endpoint.
  Future<void> saveScanRecord(ScanModel scan) async {
    // Already persisted by backend endpoint
  }

  /// Fetches account history, distinguishing an empty history from a failure.
  Future<List<ScanModel>> fetchScanHistory({required String userEmail}) async {
    final email = userEmail.trim();
    if (email.isEmpty) {
      throw const ScanRequestException('Sign in to view scan history.');
    }
    final client = _clientFactory();
    try {
      final uri = Uri.parse(ApiConstants.scanHistory)
          .replace(queryParameters: {'email': email});
      final response = await client
          .get(uri, headers: ApiSession.headers)
          .timeout(ApiConstants.wait(5));
      if (response.statusCode != 200) {
        throw const ScanRequestException('Scan history could not be loaded.');
      }
      final data = jsonDecode(response.body);
      if (data is! Map<String, dynamic> ||
          data['status'] != 'success' ||
          data['scans'] is! List) {
        throw const FormatException('Invalid scan history response');
      }
      final scans = (data['scans'] as List).map((item) {
        if (item is! Map<String, dynamic> ||
            item['id'] is! String ||
            (item['id'] as String).isEmpty) {
          throw const FormatException('Invalid scan history record');
        }
        return ScanModel.fromJson(item);
      }).toList();
      final photos = await _photoStore.pathsFor(scans.map((scan) => scan.id));
      return List<ScanModel>.unmodifiable(scans.map((scan) {
        final photo = photos[scan.id];
        return photo == null ? scan : scan.withImagePath(photo);
      }));
    } finally {
      client.close();
    }
  }

  /// Compatibility helper for callers that only need best-effort scan counts.
  Future<List<ScanModel>> getScanHistory({String? userEmail}) async {
    try {
      return await fetchScanHistory(userEmail: userEmail ?? '');
    } catch (_) {
      return const [];
    }
  }

  /// Fetches scan history stream from scans_db.json (separate from users database).
  /// Optionally filter by user email.
  Stream<List<ScanModel>> getScanHistoryStream({String? userEmail}) async* {
    yield await getScanHistory(userEmail: userEmail);
  }

  /// Deletes one of the signed-in account's own scan records from
  /// scans_db.json; the server refuses another account's scan.
  Future<bool> deleteScan(String scanId, {required String userEmail}) async {
    final client = _clientFactory();
    try {
      final response = await client
          .delete(
            Uri.parse(
                '${ApiConstants.scanHistory}/${Uri.encodeComponent(scanId)}'),
            headers: {
              'Content-Type': 'application/json',
              ...ApiSession.headers
            },
            body: jsonEncode({'email': userEmail}),
          )
          .timeout(ApiConstants.wait(5));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }

  /// Deletes all of the signed-in account's scan records on the server and
  /// removes their locally cached photos.
  Future<bool> clearScanHistory({
    required String userEmail,
    Iterable<String> scanIds = const [],
  }) async {
    final client = _clientFactory();
    try {
      final response = await client
          .delete(
            Uri.parse(ApiConstants.scanHistory),
            headers: {
              'Content-Type': 'application/json',
              ...ApiSession.headers
            },
            body: jsonEncode({'email': userEmail}),
          )
          .timeout(ApiConstants.wait(10));
      if (response.statusCode != 200) return false;
      await _photoStore.deleteFor(scanIds);
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }
}

class ScanRequestException implements Exception {
  final String message;
  const ScanRequestException(this.message);
}
