import 'dart:async';

/// Сохраняет черновики с дебаунсом, не блокируя ввод.
///
/// Сам текст живёт в памяти HomeScreen для мгновенного показа. Этот класс
/// отвечает только за запись в зашифрованную БД: при наборе — редко, при
/// уходе в фон/смене чата — принудительно.
class DraftAutosave {
  DraftAutosave({
    required this.save,
    this.onSaved,
    this.debounce = const Duration(milliseconds: 450),
  });

  final Future<void> Function(String conversationId, String text) save;
  final void Function(String conversationId)? onSaved;
  final Duration debounce;

  final Map<String, String> _pending = {};
  Timer? _timer;
  Future<void>? _flushFuture;

  void update(String conversationId, String text) {
    _pending[conversationId] = text;
    _timer?.cancel();
    _timer = Timer(debounce, () {
      _timer = null;
      unawaited(flush());
    });
  }

  /// Забыть чат без записи: используется после удаления разговора.
  void forget(String conversationId) {
    _pending.remove(conversationId);
  }

  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    final running = _flushFuture;
    if (running != null) {
      await running;
      if (_pending.isEmpty) return;
    }
    final future = _drain();
    _flushFuture = future;
    try {
      await future;
    } finally {
      if (identical(_flushFuture, future)) _flushFuture = null;
    }
    if (_pending.isNotEmpty && _timer == null) {
      _timer = Timer(debounce, () {
        _timer = null;
        unawaited(flush());
      });
    }
  }

  Future<void> _drain() async {
    while (_pending.isNotEmpty) {
      final batch = Map<String, String>.of(_pending);
      _pending.clear();
      for (final entry in batch.entries) {
        await save(entry.key, entry.value);
        onSaved?.call(entry.key);
      }
    }
  }

  Future<void> dispose() async {
    _timer?.cancel();
    _timer = null;
    await flush();
  }
}
