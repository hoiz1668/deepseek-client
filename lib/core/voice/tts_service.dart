import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Озвучка ответов системным TTS.
class TtsService extends ChangeNotifier {
  final FlutterTts _tts = FlutterTts();
  String? _speakingId;
  bool _ready = false;

  String? get speakingId => _speakingId;
  bool isSpeaking(String id) => _speakingId == id;

  Future<void> _ensureReady() async {
    if (_ready) return;
    try {
      await _tts.setSpeechRate(0.48);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(false);
      _tts.setCompletionHandler(_reset);
      _tts.setCancelHandler(_reset);
      _tts.setErrorHandler((_) => _reset());
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  void _reset() {
    _speakingId = null;
    notifyListeners();
  }

  /// Если этот ответ уже читается — останавливает, иначе начинает читать.
  Future<void> toggle(String id, String text) async {
    await _ensureReady();
    if (_speakingId == id) {
      await stop();
      return;
    }
    try {
      await _tts.stop();
    } catch (_) {}
    _speakingId = id;
    notifyListeners();
    try {
      await _tts.speak(_plainText(text));
    } catch (_) {
      _reset();
    }
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
    _reset();
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  /// Убирает markdown-разметку, чтобы TTS не читал звёздочки и решётки.
  String _plainText(String markdown) {
    return markdown
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' ')
        .replaceAll(RegExp(r'`([^`]*)`'), r'$1')
        .replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), ' ')
        .replaceAll(RegExp(r'\[([^\]]*)\]\([^)]*\)'), r'$1')
        .replaceAll(RegExp(r'[#>*_~]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
