import 'dart:async';
import 'package:flutter_tts/flutter_tts.dart';

/// Reads text aloud with the phone's own text-to-speech voices, so it needs
/// neither the server nor the internet. The phone has one speech engine, so
/// the app shares [shared].
class DeviceSpeech {
  static final shared = DeviceSpeech();

  static const _googleEngine = 'com.google.android.tts';

  /// Speech rates on flutter_tts's scale, where the engine's normal is 0.5.
  /// English is a little slower for listening in the field; Arabic at 0.45
  /// sounded too slow on the owner's phone, so it keeps the normal rate.
  static const _englishRate = 0.45;
  static const _arabicRate = 0.5;

  FlutterTts? _tts;
  bool _onGoogleEngine = false;
  Completer<bool>? _line;

  Future<FlutterTts> _ready() async {
    final ready = _tts;
    if (ready != null) return ready;
    final tts = FlutterTts();
    // speak() then completes when the line ends (1) or is stopped (0).
    await tts.awaitSpeakCompletion(true);
    // An engine error ends the line without completing speak().
    tts.setErrorHandler((_) => _end(_line));
    return _tts = tts;
  }

  /// Picks an Arabic or English voice and its speed; false when the phone
  /// has no voice for the language.
  Future<bool> useLanguage({required bool arabic}) async {
    final tts = await _ready();
    final language = arabic ? 'ar' : 'en-US';
    if (await tts.setLanguage(language) != 1) {
      // The engine Android gives the app may lack the language; Google's,
      // when installed, usually has both.
      if (_onGoogleEngine || await tts.getDefaultEngine == _googleEngine) {
        return false;
      }
      final engines = await tts.getEngines;
      if (engines is! List || !engines.contains(_googleEngine)) return false;
      await tts.setEngine(_googleEngine);
      _onGoogleEngine = true;
      if (await tts.setLanguage(language) != 1) return false;
    }
    await tts.setSpeechRate(arabic ? _arabicRate : _englishRate);
    return true;
  }

  /// Speaks one line; true when it was read to the end, false when it was
  /// stopped or failed.
  Future<bool> speak(String line) async {
    final tts = await _ready();
    final done = _line = Completer<bool>();
    tts.speak(line).then((result) => _end(done, finished: result == 1),
        onError: (Object _) => _end(done));
    return done.future;
  }

  void _end(Completer<bool>? line, {bool finished = false}) {
    if (line != null && !line.isCompleted) line.complete(finished);
  }

  Future<void> stop() async {
    _end(_line);
    await _tts?.stop();
  }
}
