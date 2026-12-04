import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/repositories/device_speech.dart';

/// Reads one card of text aloud at a time. The state names the card being
/// read, or is null when nothing is.
class ReadAloudCubit extends Cubit<String?> {
  final DeviceSpeech _speech;
  int _request = 0;

  ReadAloudCubit({DeviceSpeech? speech})
      : _speech = speech ?? DeviceSpeech.shared,
        super(null);

  /// Starts reading [lines] as [card], or stops when [card] is being read.
  /// Completes once reading starts; false when the phone has no voice for
  /// the language.
  Future<bool> toggle(String card, List<String> lines,
      {required bool arabic}) async {
    if (state == card) {
      await stop();
      return true;
    }
    final reading = state != null;
    final request = ++_request;
    bool current() => !isClosed && request == _request;
    emit(card);
    if (reading) await _speech.stop();
    final voice = await _speech.useLanguage(arabic: arabic);
    if (!current()) return true;
    if (!voice) {
      emit(null);
      return false;
    }
    unawaited(_read(lines, current));
    return true;
  }

  Future<void> _read(List<String> lines, bool Function() current) async {
    for (final line in lines) {
      if (!current() || !await _speech.speak(line)) break;
    }
    if (current()) emit(null);
  }

  Future<void> stop() async {
    if (state == null) return;
    _request++;
    emit(null);
    await _speech.stop();
  }

  @override
  Future<void> close() async {
    _request++;
    if (state != null) await _speech.stop();
    return super.close();
  }
}
