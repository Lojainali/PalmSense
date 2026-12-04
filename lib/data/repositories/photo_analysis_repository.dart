import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../../core/constants/api_constants.dart';
import '../models/photo_analysis_model.dart';

class PhotoAnalysisCancelled implements Exception {
  const PhotoAnalysisCancelled();
}

/// Owns its connection independently of the classifier's upload connection.
class PhotoAnalysisRepository {
  final http.Client Function() _clientFactory;
  final Future<String> Function() _discoverServer;
  final Duration requestTimeout;
  http.Client? _activeClient;
  http.Client? _checkClient;
  Completer<PhotoAnalysis>? _cancellation;
  int _attempt = 0;

  PhotoAnalysisRepository({
    http.Client Function()? clientFactory,
    Future<String> Function()? discoverServer,
    this.requestTimeout = const Duration(seconds: 45),
  })  : _clientFactory = clientFactory ?? http.Client.new,
        _discoverServer = discoverServer ?? ApiConstants.autoDetectServer;

  void cancelPending() {
    _attempt++;
    _activeClient?.close();
    _activeClient = null;
    _checkClient?.close();
    _checkClient = null;
    final cancellation = _cancellation;
    _cancellation = null;
    if (cancellation != null && !cancellation.isCompleted) {
      cancellation.completeError(const PhotoAnalysisCancelled());
    }
  }

  /// [userEmail] is the signed-in account; the server answers only for that
  /// account's own scans.
  Future<PhotoAnalysis> analyze({
    required String scanId,
    required File imageFile,
    required String userEmail,
  }) async {
    cancelPending();
    final attempt = _attempt;
    final client = _clientFactory();
    final cancellation = Completer<PhotoAnalysis>();
    _activeClient = client;
    _cancellation = cancellation;
    void checkActive() {
      if (attempt != _attempt) throw const PhotoAnalysisCancelled();
    }

    Future<PhotoAnalysis> perform() async {
      final baseUrl = await _discoverServer();
      checkActive();
      final request = http.MultipartRequest(
          'POST',
          Uri.parse(
              '$baseUrl/scans/${Uri.encodeComponent(scanId)}/photo-analysis'))
        ..headers.addAll(ApiSession.headers)
        ..fields['userEmail'] = userEmail;
      request.files
          .add(await http.MultipartFile.fromPath('image', imageFile.path));
      checkActive();
      final streamed = await client.send(request);
      final response = await http.Response.fromStream(streamed);
      checkActive();
      if (response.statusCode != 200) {
        return PhotoAnalysis.unavailable(switch (response.statusCode) {
          400 || 413 => 'invalid_image',
          404 => 'legacy_scan',
          409 => 'image_mismatch',
          401 || 403 => 'auth_error',
          429 => 'rate_limit',
          _ => 'service_error',
        });
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map || data['status'] != 'success') {
        throw const FormatException('Invalid photo analysis response');
      }
      return PhotoAnalysis.fromJson(data['photoAnalysis']);
    }

    try {
      return await Future.any([perform(), cancellation.future])
          .timeout(requestTimeout);
    } on PhotoAnalysisCancelled {
      rethrow;
    } on TimeoutException {
      return const PhotoAnalysis.unavailable('timeout');
    } on FormatException {
      return const PhotoAnalysis.unavailable('invalid_response');
    } on FileSystemException {
      return const PhotoAnalysis.unavailable('invalid_image');
    } catch (_) {
      checkActive();
      return const PhotoAnalysis.unavailable('service_error');
    } finally {
      client.close();
      if (attempt == _attempt) {
        _attempt++;
        _activeClient = null;
        _cancellation = null;
      }
    }
  }

  /// Asks the server to compare the saved photo description with the typical
  /// signs of the predicted disease. Text only: the photo is not sent again.
  Future<PredictionCheck> checkPrediction(String scanId,
      {required String userEmail}) async {
    _checkClient?.close();
    final client = _clientFactory();
    _checkClient = client;
    try {
      final baseUrl = await _discoverServer();
      final response = await client
          .post(
            Uri.parse(
                '$baseUrl/scans/${Uri.encodeComponent(scanId)}/prediction-check'),
            headers: {
              'Content-Type': 'application/json',
              ...ApiSession.headers
            },
            body: jsonEncode({'email': userEmail}),
          )
          .timeout(requestTimeout);
      if (response.statusCode != 200) {
        return const PredictionCheck.unavailable('service_error');
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map || data['status'] != 'success') {
        throw const FormatException('Invalid prediction check response');
      }
      return PredictionCheck.fromJson(data['predictionCheck']);
    } on TimeoutException {
      return const PredictionCheck.unavailable('timeout');
    } on FormatException {
      return const PredictionCheck.unavailable('invalid_response');
    } catch (_) {
      return const PredictionCheck.unavailable('service_error');
    } finally {
      client.close();
      if (identical(_checkClient, client)) _checkClient = null;
    }
  }
}
