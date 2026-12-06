import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/storage/draft_autosave.dart';

void main() {
  test('дебаунс сохраняет последний текст, а не каждое нажатие', () async {
    final writes = <String, String>{};
    final saved = <String>[];
    final autosave = DraftAutosave(
      save: (id, text) async => writes[id] = text,
      onSaved: saved.add,
      debounce: const Duration(milliseconds: 20),
    );

    autosave.update('a', 'п');
    autosave.update('a', 'при');
    autosave.update('a', 'привет');
    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(writes, {'a': 'привет'});
    expect(saved, ['a']);
    await autosave.dispose();
  });

  test('flush сохраняет несколько чатов сразу', () async {
    final writes = <String, String>{};
    final autosave = DraftAutosave(
      save: (id, text) async => writes[id] = text,
      debounce: const Duration(seconds: 1),
    );

    autosave.update('a', 'один');
    autosave.update('b', 'два');
    await autosave.flush();

    expect(writes, {'a': 'один', 'b': 'два'});
    await autosave.dispose();
  });

  test('пустой текст тоже сохраняется и очищает черновик', () async {
    final writes = <String, String>{};
    final autosave = DraftAutosave(
      save: (id, text) async => writes[id] = text,
      debounce: const Duration(seconds: 1),
    );

    autosave.update('a', 'текст');
    await autosave.flush();
    autosave.update('a', '');
    await autosave.flush();

    expect(writes['a'], '');
    await autosave.dispose();
  });

  test('forget не пишет удалённый чат', () async {
    final writes = <String, String>{};
    final autosave = DraftAutosave(
      save: (id, text) async => writes[id] = text,
      debounce: const Duration(seconds: 1),
    );

    autosave.update('a', 'удалён');
    autosave.forget('a');
    await autosave.flush();

    expect(writes, isEmpty);
    await autosave.dispose();
  });

  test('запись во время flush не теряется', () async {
    final writes = <String, String>{};
    final firstSaveStarted = Completer<void>();
    final releaseFirst = Completer<void>();
    final autosave = DraftAutosave(
      save: (id, text) async {
        writes[id] = text;
        if (!firstSaveStarted.isCompleted) {
          firstSaveStarted.complete();
          await releaseFirst.future;
        }
      },
      debounce: const Duration(seconds: 1),
    );

    autosave.update('a', 'первый');
    final flush = autosave.flush();
    await firstSaveStarted.future;
    autosave.update('a', 'второй');
    releaseFirst.complete();
    await flush;

    expect(writes['a'], 'второй');
    await autosave.dispose();
  });
}
