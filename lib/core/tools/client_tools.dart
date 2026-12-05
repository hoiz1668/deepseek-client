import '../storage/download_service.dart';

/// Описание клиентских функций, которые модель может попросить выполнить.
const List<Map<String, dynamic>> kClientTools = [
  {
    'type': 'function',
    'function': {
      'name': 'get_current_time',
      'description': 'Возвращает текущие дату и время устройства пользователя.',
      'parameters': {
        'type': 'object',
        'properties': <String, dynamic>{},
        'required': <String>[],
      },
    },
  },
  {
    'type': 'function',
    'function': {
      'name': 'calculate',
      'description':
          'Вычисляет арифметическое выражение: числа, + - * / % и скобки.',
      'parameters': {
        'type': 'object',
        'properties': {
          'expression': {
            'type': 'string',
            'description': 'Например: (17*23+5)/2',
          },
        },
        'required': ['expression'],
      },
    },
  },
  {
    'type': 'function',
    'function': {
      'name': 'read_local_file',
      'description':
          'Просит пользователя выбрать текстовый файл на устройстве и '
          'возвращает его содержимое.',
      'parameters': {
        'type': 'object',
        'properties': {
          'reason': {
            'type': 'string',
            'description': 'Зачем модели нужен этот файл',
          },
        },
        'required': ['reason'],
      },
    },
  },
  {
    'type': 'function',
    'function': {
      'name': 'save_file',
      'description':
          'Сохраняет текст в файл в «Загрузки/DeepChat» на Android 10 и '
          'новее или в папке приложения на Android 9 и ниже. '
          'Возвращает путь.',
      'parameters': {
        'type': 'object',
        'properties': {
          'filename': {'type': 'string'},
          'content': {'type': 'string'},
        },
        'required': ['filename', 'content'],
      },
    },
  },
];

class ToolExecution {
  const ToolExecution(this.ok, this.content);

  final bool ok;
  final String content;
}

class ClientTools {
  static const int maxFileChars = 120000;
  static const int maxFileBytes = 512 * 1024;

  static Future<ToolExecution> execute(
    String name,
    Map<String, dynamic> arguments, {
    String? fileContent,
    String? fileName,
  }) async {
    switch (name) {
      case 'get_current_time':
        final now = DateTime.now();
        return ToolExecution(
          true,
          'Сейчас ${_format(now)} (часовой пояс устройства).',
        );

      case 'calculate':
        final expression = (arguments['expression'] as String? ?? '').trim();
        if (expression.isEmpty) {
          return const ToolExecution(false, 'Пустое выражение');
        }
        try {
          final value = _ExpressionParser(expression).parse();
          return ToolExecution(true, '$expression = ${_trimNumber(value)}');
        } catch (error) {
          if (error is FormatException) {
            return const ToolExecution(
              false,
              'Не удалось вычислить выражение. Проверьте синтаксис.',
            );
          }
          return const ToolExecution(false, 'Не удалось вычислить выражение.');
        }

      case 'read_local_file':
        if (fileContent == null) {
          return const ToolExecution(false, 'Пользователь не выбрал файл');
        }
        final text = fileContent.length > maxFileChars
            ? fileContent.substring(0, maxFileChars)
            : fileContent;
        return ToolExecution(true, 'Файл ${fileName ?? ''}:\n$text');

      case 'save_file':
        final filename = _safeName(
          arguments['filename'] as String? ?? 'file.txt',
        );
        final content = arguments['content'] as String? ?? '';
        if (content.isEmpty) {
          return const ToolExecution(false, 'Нечего сохранять: файл пустой');
        }
        try {
          final path = await DownloadService.saveText(
            filename: filename,
            content: content,
          );
          return ToolExecution(
            true,
            'Сохранено: $path (${content.length} символов)',
          );
        } catch (_) {
          return const ToolExecution(
            false,
            'Не удалось сохранить файл. Попробуйте другое имя.',
          );
        }

      default:
        return ToolExecution(false, 'Неизвестный инструмент: $name');
    }
  }

  static String _format(DateTime date) {
    String two(int value) => value.toString().padLeft(2, '0');
    const weekdays = [
      'понедельник',
      'вторник',
      'среда',
      'четверг',
      'пятница',
      'суббота',
      'воскресенье',
    ];
    return '${two(date.day)}.${two(date.month)}.${date.year} '
        '${two(date.hour)}:${two(date.minute)}, ${weekdays[date.weekday - 1]}';
  }

  static String _trimNumber(double value) {
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value.toStringAsFixed(6).replaceFirst(RegExp(r'0+$'), '');
  }

  static String _safeName(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .trim();
    if (cleaned.isEmpty) return 'file.txt';
    return cleaned.length > 80 ? cleaned.substring(0, 80) : cleaned;
  }
}

/// Небольшой рекурсивный парсер арифметики: + - * / % и скобки.
class _ExpressionParser {
  _ExpressionParser(this.source);

  final String source;
  int _index = 0;

  double parse() {
    final value = _expression();
    _skipSpaces();
    if (_index != source.length) {
      throw FormatException('лишние символы: ${source.substring(_index)}');
    }
    return value;
  }

  double _expression() {
    var value = _term();
    while (true) {
      _skipSpaces();
      if (_consume('+')) {
        value += _term();
      } else if (_consume('-')) {
        value -= _term();
      } else {
        return value;
      }
    }
  }

  double _term() {
    var value = _factor();
    while (true) {
      _skipSpaces();
      if (_consume('*')) {
        value *= _factor();
      } else if (_consume('/')) {
        final divisor = _factor();
        if (divisor == 0) throw const FormatException('деление на ноль');
        value /= divisor;
      } else if (_consume('%')) {
        value %= _factor();
      } else {
        return value;
      }
    }
  }

  double _factor() {
    _skipSpaces();
    if (_consume('-')) return -_factor();
    if (_consume('+')) return _factor();
    if (_consume('(')) {
      final value = _expression();
      _skipSpaces();
      if (!_consume(')')) throw const FormatException('нет закрывающей скобки');
      return value;
    }
    return _number();
  }

  double _number() {
    _skipSpaces();
    final start = _index;
    while (_index < source.length &&
        (RegExp(r'[0-9.]').hasMatch(source[_index]))) {
      _index++;
    }
    if (start == _index) {
      throw FormatException('ожидалось число в позиции $start');
    }
    final text = source.substring(start, _index);
    final value = double.tryParse(text);
    if (value == null) throw FormatException('плохое число: $text');
    return value;
  }

  bool _consume(String char) {
    if (_index < source.length && source[_index] == char) {
      _index++;
      return true;
    }
    return false;
  }

  void _skipSpaces() {
    while (_index < source.length && source[_index].trim().isEmpty) {
      _index++;
    }
  }
}
