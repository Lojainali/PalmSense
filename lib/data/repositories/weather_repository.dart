import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../core/constants/api_constants.dart';
import '../models/weather_model.dart';

class WeatherUnavailable implements Exception {
  final String reason;
  const WeatherUnavailable(this.reason);

  @override
  String toString() => 'Weather unavailable: $reason';
}

class WeatherRepository {
  final http.Client Function() _clientFactory;

  WeatherRepository({http.Client Function()? clientFactory})
      : _clientFactory = clientFactory ?? http.Client.new;

  /// Current weather for the given location string (city or country name),
  /// via the backend (Open-Meteo geocoding + weather).
  /// Any failure throws [WeatherUnavailable]; no default values are substituted.
  Future<WeatherModel> fetchCurrentWeatherByLocation(String location) async {
    final url = Uri.parse('${ApiConstants.backendBaseUrl}/weather').replace(
      queryParameters: {'location': location},
    );
    final client = _clientFactory();
    try {
      final response =
          await client.get(url).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw WeatherUnavailable('HTTP ${response.statusCode}');
      }
      final data = jsonDecode(response.body);
      final location = data is Map ? data['location'] : null;
      final current = data is Map ? data['current'] : null;
      if (current is! Map ||
          current['temp_c'] is! num ||
          current['humidity'] is! num ||
          current['wind_kph'] is! num) {
        throw const WeatherUnavailable('incomplete response');
      }
      final condition = current['condition'];
      return WeatherModel(
        cityName: location is Map ? location['name']?.toString() ?? '' : '',
        tempC: (current['temp_c'] as num).toDouble(),
        humidity: (current['humidity'] as num).toInt(),
        conditionText:
            condition is Map ? condition['text']?.toString() ?? '' : '',
        conditionIcon:
            condition is Map ? condition['icon']?.toString() ?? '' : '',
        windKph: (current['wind_kph'] as num).toDouble(),
      );
    } on WeatherUnavailable {
      rethrow;
    } catch (error) {
      throw WeatherUnavailable('$error');
    } finally {
      client.close();
    }
  }
}
