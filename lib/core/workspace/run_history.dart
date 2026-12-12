import 'package:flutter/foundation.dart';

/// Откуда запустили код: вручную из редактора или через агента.
enum RunSource { editor, agent }

/// Один запуск JavaScript: когда, что и с каким результатом.
class RunRecord {
  const RunRecord({
    required this.id,
    required this.path,
    required this.source,
    required this.at,
    required this.ok,
    required this.timedOut,
    required this.duration,
    this.stopped = false,
    this.language = 'JavaScript',
    this.logs = const [],
    this.error,
  });

  final int id;
  final String path;
  final RunSource source;
  final String language;
  final DateTime at;
  final bool ok;
  final bool timedOut;
  final bool stopped;
  final Duration duration;
  final List<String> logs;
  final String? error;
}

/// Небольшая история запусков для панели консоли.
///
/// Хранится в памяти: история не секретна, но и не настолько ценна, чтобы
/// писать её на диск при каждом запуске. После перезапуска приложения она
/// начинается заново.
class RunHistory extends ChangeNotifier {
  RunHistory();

  static final RunHistory instance = RunHistory();

  static const int maxRecords = 50;

  final List<RunRecord> _records = [];
  int _nextId = 0;

  List<RunRecord> get records => List.unmodifiable(_records);

  bool get isEmpty => _records.isEmpty;

  void record({
    required String path,
    required RunSource source,
    required bool ok,
    required bool timedOut,
    required Duration duration,
    bool stopped = false,
    String language = 'JavaScript',
    List<String> logs = const [],
    String? error,
  }) {
    _records.insert(
      0,
      RunRecord(
        id: _nextId++,
        path: path,
        source: source,
        at: DateTime.now(),
        ok: ok,
        timedOut: timedOut,
        stopped: stopped,
        duration: duration,
        language: language,
        logs: List.unmodifiable(logs),
        error: error,
      ),
    );
    if (_records.length > maxRecords) {
      _records.removeRange(maxRecords, _records.length);
    }
    notifyListeners();
  }

  void clear() {
    if (_records.isEmpty) return;
    _records.clear();
    notifyListeners();
  }
}
