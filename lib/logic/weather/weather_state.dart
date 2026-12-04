import '../../data/models/weather_model.dart';
import '../../data/repositories/device_location.dart';

abstract class WeatherState {
  const WeatherState();
}

class WeatherInitial extends WeatherState {
  const WeatherInitial();
}

class WeatherLoading extends WeatherState {
  const WeatherLoading();
}

class WeatherLoaded extends WeatherState {
  final WeatherModel weather;
  const WeatherLoaded(this.weather);
}

/// The user's profile location is empty, so no weather can be shown.
class WeatherLocationNeeded extends WeatherState {
  final LocationIssue issue;
  const WeatherLocationNeeded(this.issue);
}

class WeatherError extends WeatherState {
  final String message;
  const WeatherError(this.message);
}
