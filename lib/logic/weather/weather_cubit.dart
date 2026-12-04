import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/constants/countries.dart';
import '../../data/repositories/device_location.dart';
import '../../data/repositories/weather_repository.dart';
import 'weather_state.dart';

class WeatherCubit extends Cubit<WeatherState> {
  final WeatherRepository _repository;
  int _request = 0;

  WeatherCubit({WeatherRepository? repository})
      : _repository = repository ?? WeatherRepository(),
        super(const WeatherInitial());

  /// Weather for the user's saved farm location (country / city string).
  /// If [location] is empty, emits [WeatherLocationNeeded].
  Future<void> fetchWeather({String location = ''}) async {
    final request = ++_request;
    bool current() => !isClosed && request == _request;

    final trimmed = AppCountries.normalizeToEnglish(location);
    if (trimmed.isEmpty) {
      if (current()) {
        emit(const WeatherLocationNeeded(LocationIssue.noLocation));
      }
      return;
    }

    emit(const WeatherLoading());
    try {
      final weather =
          await _repository.fetchCurrentWeatherByLocation(trimmed);
      if (current()) emit(WeatherLoaded(weather));
    } catch (error) {
      if (current()) emit(WeatherError(error.toString()));
    }
  }
}
