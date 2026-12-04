import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Turns the farmer's speech into text with the phone's own speech
/// recognizer. The recognizer may send the audio to its provider (usually
/// Google); the app itself keeps no recording.
class DeviceListening {
  final _speech = SpeechToText();
  bool _ready = false;
  void Function()? _onDone;

  void _finish() {
    final done = _onDone;
    _onDone = null;
    done?.call();
  }

  /// Listens until the farmer pauses or [stop] is called. [onWords] gets the
  /// words heard so far; [onDone] runs once when listening ends for any
  /// reason. False when the microphone is not allowed or the phone has no
  /// recognizer.
  Future<bool> start(
      {required bool arabic,
      required void Function(String words) onWords,
      required void Function() onDone}) async {
    if (!_ready) {
      _ready = await _speech.initialize(
          onStatus: (status) {
            if (status == SpeechToText.doneStatus ||
                status == SpeechToText.notListeningStatus) {
              _finish();
            }
          },
          onError: (SpeechRecognitionError _) => _finish());
    }
    if (!_ready) return false;
    _onDone = onDone;
    try {
      await _speech.listen(
          onResult: (SpeechRecognitionResult result) {
            onWords(result.recognizedWords);
            if (result.finalResult) _finish();
          },
          listenOptions: SpeechListenOptions(
              localeId: await _localeFor(arabic),
              partialResults: true,
              cancelOnError: true,
              listenFor: const Duration(seconds: 30),
              pauseFor: const Duration(seconds: 3)));
      return true;
    } catch (_) {
      _onDone = null;
      return false;
    }
  }

  /// Egyptian Arabic first, then any Arabic, as the phone names them; the
  /// recognizer's own choice when it lists none.
  Future<String> _localeFor(bool arabic) async {
    final wanted = arabic ? ['ar-eg', 'ar'] : ['en-us', 'en'];
    final ids = (await _speech.locales()).map((locale) => locale.localeId);
    for (final prefix in wanted) {
      for (final id in ids) {
        if (id.replaceAll('_', '-').toLowerCase().startsWith(prefix)) {
          return id;
        }
      }
    }
    return arabic ? 'ar-EG' : 'en-US';
  }

  /// Ends listening; the words heard so far become the final ones.
  Future<void> stop() => _speech.stop();

  /// Ends listening and drops the words.
  Future<void> cancel() async {
    _onDone = null;
    await _speech.cancel();
  }
}
