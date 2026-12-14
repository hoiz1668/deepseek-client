import 'dart:convert';
import 'dart:io';

/// Максимальный объём `out.log` интерактивной сессии.
const int kSessionMaxOutputBytes = 2 * 1024 * 1024;

/// Файловый протокол интерактивного запуска.
///
/// Скрипт и Flutter общаются через обычные файлы в каталоге сессии:
/// `stdin.log` (ввод построчно), `stop.flag` (остановка), `eof.flag`
/// (закрыть ввод) и `out.log` (поток вывода). Такой протокол работает
/// одинаково для Python, JavaScript и Lua и не требует платформенных каналов.
String sessionChildPath(String directory, String name) => '$directory/$name';

void _markSessionOutputLimit(String path) {
  try {
    File('$path.limit').writeAsStringSync('1', flush: true);
  } catch (_) {}
}

/// Дописывает текст в файл вывода и сразу сбрасывает его на диск, соблюдая
/// байтовый лимит сессии. При превышении создаёт рядом `<path>.limit`.
void appendSessionText(String path, String text) {
  if (text.isEmpty) return;
  try {
    final file = File(path);
    final length = file.existsSync() ? file.lengthSync() : 0;
    if (length >= kSessionMaxOutputBytes) {
      _markSessionOutputLimit(path);
      return;
    }
    final bytes = utf8.encode(text);
    final remaining = kSessionMaxOutputBytes - length;
    if (bytes.length > remaining) {
      final cut = utf8.decode(bytes.sublist(0, remaining), allowMalformed: true);
      file.writeAsStringSync(cut, mode: FileMode.append, flush: true);
      _markSessionOutputLimit(path);
      return;
    }
    file.writeAsStringSync(text, mode: FileMode.append, flush: true);
  } catch (_) {}
}

/// Атомарно записывает JSON-результат запуска.
void writeSessionResult(String path, Map<String, Object?> payload) {
  final target = File(path);
  final temp = File('$path.tmp');
  temp.writeAsStringSync(jsonEncode(payload), flush: true);
  if (target.existsSync()) {
    try {
      target.deleteSync();
    } catch (_) {}
  }
  temp.renameSync(path);
}

/// Синхронное построчное чтение из растущего файла `stdin.log`.
///
/// Используется внутри изолятов JavaScript/Lua: там нельзя ждать Future,
/// но можно блокировать поток isolate через [sleep], пока пользователь
/// не отправит строку или не остановит программу.
class SyncLineReader {
  SyncLineReader({
    required this.inputPath,
    required this.stopPath,
    required this.eofPath,
    this.pollInterval = const Duration(milliseconds: 50),
  });

  final String inputPath;
  final String stopPath;
  final String eofPath;
  final Duration pollInterval;

  int _offset = 0;
  String _buffer = '';

  /// Возвращает следующую строку без завершающего перевода строки или
  /// `null`, если ввод закрыт (EOF/остановка).
  String? readLine() {
    while (true) {
      final index = _buffer.indexOf('\n');
      if (index >= 0) {
        var line = _buffer.substring(0, index);
        _buffer = _buffer.substring(index + 1);
        if (line.endsWith('\r')) {
          line = line.substring(0, line.length - 1);
        }
        return line;
      }
      if (_readMore()) continue;
      if (_isClosed) {
        if (_buffer.isEmpty) return null;
        final line = _buffer;
        _buffer = '';
        return line.endsWith('\r') ? line.substring(0, line.length - 1) : line;
      }
      sleep(pollInterval);
    }
  }

  bool _readMore() {
    try {
      final file = File(inputPath);
      if (!file.existsSync()) return false;
      final length = file.lengthSync();
      if (length <= _offset) return false;
      final handle = file.openSync(mode: FileMode.read);
      try {
        handle.setPositionSync(_offset);
        // Ограничиваем порцию чтения, чтобы ввод не раздувал память.
        final toRead = length - _offset > 64 * 1024
            ? 64 * 1024
            : length - _offset;
        final bytes = handle.readSync(toRead);
        if (bytes.isEmpty) return false;
        _offset += bytes.length;
        _buffer += utf8.decode(bytes, allowMalformed: true);
        return true;
      } finally {
        handle.closeSync();
      }
    } catch (_) {
      return false;
    }
  }

  bool get _isClosed =>
      File(stopPath).existsSync() || File(eofPath).existsSync();
}
