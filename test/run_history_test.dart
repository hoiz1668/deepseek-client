import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/workspace/run_history.dart';

void main() {
  test('история запусков хранит новые записи сверху', () {
    final history = RunHistory();
    history.record(
      path: 'main.js',
      source: RunSource.editor,
      ok: true,
      timedOut: false,
      duration: const Duration(milliseconds: 12),
      logs: const ['hello'],
    );
    history.record(
      path: 'agent.js',
      source: RunSource.agent,
      ok: false,
      timedOut: false,
      duration: const Duration(milliseconds: 30),
      error: 'Error: boom',
    );
    expect(history.records.length, 2);
    expect(history.records.first.path, 'agent.js');
    expect(history.records.first.error, 'Error: boom');
    expect(history.records.last.path, 'main.js');
  });

  test('история ограничена последними запусками', () {
    final history = RunHistory();
    for (var i = 0; i < RunHistory.maxRecords + 5; i++) {
      history.record(
        path: 'file$i.js',
        source: RunSource.editor,
        ok: true,
        timedOut: false,
        duration: Duration.zero,
      );
    }
    expect(history.records.length, RunHistory.maxRecords);
    expect(history.records.first.path, 'file${RunHistory.maxRecords + 4}.js');
  });

  test('очистка удаляет все записи', () {
    final history = RunHistory();
    history.record(
      path: 'main.js',
      source: RunSource.editor,
      ok: true,
      timedOut: false,
      duration: Duration.zero,
    );
    history.clear();
    expect(history.isEmpty, isTrue);
  });
}
