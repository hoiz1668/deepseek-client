import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Распознавание речи на устройстве (без обращения к платным API).
class VoiceService {
  final SpeechToText _speech = SpeechToText();
  bool _available = false;

  bool get isListening => _speech.isListening;

  Future<bool> ensureReady() async {
    if (_available) return true;
    try {
      _available = await _speech.initialize();
    } catch (_) {
      _available = false;
    }
    return _available;
  }

  /// Запускает запись. Результат приходит частями: `isFinal` у финального.
  Future<bool> listen({
    required void Function(String text, bool isFinal) onResult,
    void Function(String error)? onError,
  }) async {
    if (!await ensureReady()) return false;
    try {
      await _speech.listen(
        onResult: (SpeechRecognitionResult result) {
          onResult(result.recognizedWords, result.finalResult);
        },
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
        ),
      );
      return true;
    } catch (error) {
      onError?.call(error.toString());
      return false;
    }
  }

  Future<void> stop() async {
    try {
      await _speech.stop();
    } catch (_) {}
  }
}
