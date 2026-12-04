import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../core/constants/api_constants.dart';
import '../models/chat_message.dart';
import '../models/weather_model.dart';

/// Asks the server's assistant; the conversation stays on the phone.
class AssistantRepository {
  /// The most turns the server accepts, newest last.
  static const maxTurns = 12;

  final http.Client Function() _clientFactory;
  final Future<String> Function() _discoverServer;
  final Duration requestTimeout;

  AssistantRepository({
    http.Client Function()? clientFactory,
    Future<String> Function()? discoverServer,
    this.requestTimeout = const Duration(seconds: 45),
  })  : _clientFactory = clientFactory ?? http.Client.new,
        _discoverServer = discoverServer ?? ApiConstants.autoDetectServer;

  /// The weather Home shows, without the place name, within the server's
  /// bounds; null when there is none to send.
  static Map<String, dynamic>? _weatherJson(WeatherModel? weather) {
    if (weather == null ||
        !weather.tempC.isFinite ||
        weather.tempC.abs() > 60 ||
        weather.humidity < 0 ||
        weather.humidity > 100 ||
        !weather.windKph.isFinite ||
        weather.windKph < 0 ||
        weather.windKph > 400) {
      return null;
    }
    String cut(String text, int limit) =>
        text.length > limit ? text.substring(0, limit) : text;
    return {
      'tempC': weather.tempC,
      'humidity': weather.humidity,
      'windKph': weather.windKph,
      'condition': cut(weather.conditionText, 80),
      'riskLevel': cut(weather.riskLevel, 40),
      'advice': cut(weather.actionRecommendationEn, 400),
    };
  }

  /// Sends the latest turns of [conversation], which ends with the farmer's
  /// question, and the [weather] Home shows. [arabic] is the app language,
  /// used when the question's own language is unclear.
  Future<AssistantReply> ask(List<ChatMessage> conversation,
      {required bool arabic, WeatherModel? weather}) async {
    final weatherNow = _weatherJson(weather);
    final turns = conversation.length > maxTurns
        ? conversation.sublist(conversation.length - maxTurns)
        : conversation;
    final client = _clientFactory();
    try {
      final baseUrl = await _discoverServer();
      final response = await client
          .post(
            Uri.parse('$baseUrl/assistant/chat'),
            headers: {
              'Content-Type': 'application/json',
              ...ApiSession.headers
            },
            body: jsonEncode({
              'messages': turns.map((turn) => turn.toJson()).toList(),
              'language': arabic ? 'ar' : 'en',
              // The server lists the farmer's scans in the phone's time.
              'utcOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
              if (weatherNow != null) 'weather': weatherNow,
            }),
          )
          .timeout(requestTimeout);
      // The provider's own 'auth_error' means a bad server key, not this.
      if (response.statusCode == 401 || response.statusCode == 403) {
        return const AssistantReply.unavailable('signed_out');
      }
      if (response.statusCode != 200) {
        return const AssistantReply.unavailable('service_error');
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map || data['status'] != 'success') {
        throw const FormatException('Invalid assistant response');
      }
      return AssistantReply.fromJson(data['assistant']);
    } on TimeoutException {
      return const AssistantReply.unavailable('timeout');
    } on FormatException {
      return const AssistantReply.unavailable('invalid_response');
    } catch (_) {
      return const AssistantReply.unavailable('service_error');
    } finally {
      client.close();
    }
  }
}
