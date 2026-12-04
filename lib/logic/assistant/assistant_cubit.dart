import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/models/chat_message.dart';
import '../../data/models/weather_model.dart';
import '../../data/repositories/assistant_repository.dart';
import '../../data/repositories/device_listening.dart';
import 'assistant_state.dart';

/// A conversation with the server's assistant, typed or spoken. It lives
/// only on the phone and ends when the screen closes.
class AssistantCubit extends Cubit<AssistantState> {
  /// The longest question the server accepts.
  static const maxQuestionLength = 800;

  final AssistantRepository _repository;
  final DeviceListening _listening;

  /// The weather Home shows when a question is asked, if any.
  final WeatherModel? Function()? _weather;
  int _request = 0;
  bool _listeningInArabic = false;

  AssistantCubit(
      {AssistantRepository? repository,
      DeviceListening? listening,
      WeatherModel? Function()? weather})
      : _repository = repository ?? AssistantRepository(),
        _listening = listening ?? DeviceListening(),
        _weather = weather,
        super(const AssistantState());

  /// Sends [question]. The reply to a [spoken] question is marked to be read
  /// aloud. [arabic] is the app language.
  Future<void> ask(String question,
      {required bool arabic, bool spoken = false}) async {
    var text = question.trim();
    if (text.isEmpty || state.waiting) return;
    if (text.length > maxQuestionLength) {
      text = text.substring(0, maxQuestionLength);
    }
    emit(state.copyWith(messages: [
      ...state.messages,
      ChatMessage(fromFarmer: true, text: text)
    ], waiting: true));
    await _answer(arabic: arabic, spoken: spoken);
  }

  /// Asks the last question again after it got no reply.
  Future<void> retry({required bool arabic}) async {
    if (state.waiting ||
        state.problem == null ||
        state.messages.isEmpty ||
        !state.messages.last.fromFarmer) {
      return;
    }
    emit(state.copyWith(waiting: true));
    await _answer(arabic: arabic, spoken: false);
  }

  Future<void> _answer({required bool arabic, required bool spoken}) async {
    final request = ++_request;
    final reply = await _repository.ask(state.messages,
        arabic: arabic, weather: _weather?.call());
    if (isClosed || request != _request) return;
    if (!reply.isReady) {
      emit(state.copyWith(
          waiting: false,
          problem: reply.reason,
          retryAfterSeconds: reply.retryAfterSeconds));
      return;
    }
    final messages = [
      ...state.messages,
      ChatMessage(fromFarmer: false, text: reply.text!)
    ];
    emit(state.copyWith(
        messages: messages,
        waiting: false,
        replyToRead: spoken ? messages.length - 1 : null));
  }

  /// Turns the microphone on in the app language. When the farmer stops
  /// speaking, the words are sent as a spoken question. False when the phone
  /// cannot listen.
  Future<bool> startListening({required bool arabic}) async {
    if (state.listening || state.waiting) return true;
    _listeningInArabic = arabic;
    emit(state.copyWith(listening: true, heard: ''));
    final started = await _listening.start(
        arabic: arabic,
        onWords: (words) {
          if (!isClosed && state.listening) emit(state.copyWith(heard: words));
        },
        onDone: _heard);
    if (!started && !isClosed && state.listening) {
      emit(state.copyWith(listening: false, heard: ''));
    }
    return started;
  }

  void _heard() {
    if (isClosed || !state.listening) return;
    final words = state.heard;
    emit(state.copyWith(listening: false, heard: ''));
    unawaited(ask(words, arabic: _listeningInArabic, spoken: true));
  }

  /// Stops listening; what was heard so far is sent.
  Future<void> stopListening() => _listening.stop();

  /// Starts a new conversation.
  Future<void> clear() async {
    _request++;
    final listening = state.listening;
    emit(const AssistantState());
    if (listening) await _listening.cancel();
  }

  @override
  Future<void> close() async {
    _request++;
    if (state.listening) await _listening.cancel();
    return super.close();
  }
}
