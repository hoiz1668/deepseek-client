import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/workspace/run_session_io.dart';

void main() {
  late Directory root;
  late String inputPath;
  late String stopPath;
  late String eofPath;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ownkey-session-io');
    inputPath = '${root.path}/stdin.log';
    stopPath = '${root.path}/stop.flag';
    eofPath = '${root.path}/eof.flag';
    File(inputPath).writeAsStringSync('');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('SyncLineReader отдаёт строки и null после EOF', () {
    final reader = SyncLineReader(
      inputPath: inputPath,
      stopPath: stopPath,
      eofPath: eofPath,
    );
    File(inputPath)
        .writeAsStringSync('привет\nвторая\n', mode: FileMode.append);
    File(eofPath).writeAsStringSync('1');

    expect(reader.readLine(), 'привет');
    expect(reader.readLine(), 'вторая');
    expect(reader.readLine(), isNull);
  });

  test('SyncLineReader останавливается по флагу', () {
    final reader = SyncLineReader(
      inputPath: inputPath,
      stopPath: stopPath,
      eofPath: eofPath,
    );
    File(inputPath).writeAsStringSync('без перевода строки');
    File(stopPath).writeAsStringSync('1');

    expect(reader.readLine(), 'без перевода строки');
    expect(reader.readLine(), isNull);
  });

  test('appendSessionText дописывает поток вывода', () {
    final outputPath = '${root.path}/out.log';
    appendSessionText(outputPath, 'первая\n');
    appendSessionText(outputPath, 'вторая\n');
    expect(File(outputPath).readAsStringSync(), 'первая\nвторая\n');
  });
}
