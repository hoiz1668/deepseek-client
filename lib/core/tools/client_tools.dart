import '../../l10n/app_strings.dart';
import '../storage/download_service.dart';
import '../workspace/run_history.dart';
import '../workspace/script_runner.dart';
import '../workspace/workspace_service.dart';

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
          'Сохраняет текст в файл в «Загрузки/Ownkey» на Android 10 и '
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
  {
    'type': 'function',
    'function': {
      'name': 'workspace_list',
      'description':
          'Возвращает список файлов в локальной рабочей области Ownkey. '
          'Это приватная папка приложения для кода и заметок.',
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
      'name': 'workspace_read',
      'description':
          'Читает текстовый файл из локальной рабочей области Ownkey.',
      'parameters': {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description':
                'Путь относительно корня workspace, например src/main.js',
          },
        },
        'required': ['path'],
      },
    },
  },
  {
    'type': 'function',
    'function': {
      'name': 'workspace_search',
      'description':
          'Ищет текст по файлам локальной рабочей области Ownkey и '
          'возвращает строки с путями и номерами строк.',
      'parameters': {
        'type': 'object',
        'properties': {
          'query': {'type': 'string', 'description': 'Что найти'},
        },
        'required': ['query'],
      },
    },
  },
  {
    'type': 'function',
    'function': {
      'name': 'workspace_write',
      'description':
          'Создаёт или перезаписывает текстовый файл в локальной рабочей '
          'области Ownkey. Пользователь должен подтвердить запись.',
      'parameters': {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Путь относительно корня workspace',
          },
          'content': {
            'type': 'string',
            'description': 'Полное содержимое файла',
          },
        },
        'required': ['path', 'content'],
      },
    },
  },
  {
    'type': 'function',
    'function': {
      'name': 'workspace_run',
      'description':
          'Запускает скрипт из локальной рабочей области и возвращает вывод, '
          'ошибки и время выполнения. Поддерживаются .js/.mjs/.cjs '
          '(QuickJS), .py (встроенный Python) и .lua (Lua 5.3). '
          'Если программе нужен ввод, передай строки в input. '
          'Пользователь должен подтвердить запуск.',
      'parameters': {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Путь к JS-файлу, например src/main.js',
          },
          'input': {
            'type': 'string',
            'description':
                'Необязательный стандартный ввод: строки через перевод '
                'строки. После последней строки ввод закрывается (EOF).',
          },
        },
        'required': ['path'],
      },
    },
  },
];

/// The same tool schemas with English descriptions for the English UI.
const List<Map<String, dynamic>> kClientToolsEn = [
  {
    'type': 'function',
    'function': {
      'name': 'get_current_time',
      'description': "Returns the user's current date and time.",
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
          'Evaluates an arithmetic expression: numbers, + - * / % and '
          'parentheses.',
      'parameters': {
        'type': 'object',
        'properties': {
          'expression': {
            'type': 'string',
            'description': 'For example: (17*23+5)/2',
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
          'Asks the user to choose a text file on the device and returns its '
          'contents.',
      'parameters': {
        'type': 'object',
        'properties': {
          'reason': {
            'type': 'string',
            'description': 'Why the model needs this file',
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
          'Saves text to a file in Downloads/Ownkey on Android 10+ or in '
          'the app folder on Android 9 and below. Returns the path.',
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
  {
    'type': 'function',
    'function': {
      'name': 'workspace_list',
      'description':
          'Lists files in the local Ownkey workspace — a private app folder '
          'for code and notes.',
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
      'name': 'workspace_read',
      'description': 'Reads a text file from the local Ownkey workspace.',
      'parameters': {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description':
                'Path relative to the workspace root, e.g. src/main.js',
          },
        },
        'required': ['path'],
      },
    },
  },
  {
    'type': 'function',
    'function': {
      'name': 'workspace_search',
      'description':
          'Searches text in the local Ownkey workspace and returns matching '
          'lines with paths and line numbers.',
      'parameters': {
        'type': 'object',
        'properties': {
          'query': {'type': 'string', 'description': 'Text to find'},
        },
        'required': ['query'],
      },
    },
  },
  {
    'type': 'function',
    'function': {
      'name': 'workspace_write',
      'description':
          'Creates or overwrites a text file in the local Ownkey workspace. '
          'The user must approve the write.',
      'parameters': {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Path relative to the workspace root',
          },
          'content': {'type': 'string', 'description': 'Full file contents'},
        },
        'required': ['path', 'content'],
      },
    },
  },
  {
    'type': 'function',
    'function': {
      'name': 'workspace_run',
      'description':
          'Runs a script from the local workspace and returns its output, '
          'errors and execution time. Supports .js/.mjs/.cjs (QuickJS), '
          '.py (embedded Python) and .lua (Lua 5.3). If the program needs '
          'input, pass lines in input. The user must approve the run.',
      'parameters': {
        'type': 'object',
        'properties': {
          'path': {
            'type': 'string',
            'description': 'Path to a JS file, e.g. src/main.js',
          },
          'input': {
            'type': 'string',
            'description':
                'Optional stdin text, one line per input. Stdin is closed '
                '(EOF) after the last line.',
          },
        },
        'required': ['path'],
      },
    },
  },
];

List<Map<String, dynamic>> clientToolsFor(String languageCode) =>
    languageCode == 'en' ? kClientToolsEn : kClientTools;

class ToolExecution {
  const ToolExecution(this.ok, this.content);

  final bool ok;
  final String content;
}

class ClientTools {
  static const int maxFileChars = 120000;
  static const int maxFileBytes = 512 * 1024;
  static const int maxExpressionChars = 1000;
  static const int maxExpressionDepth = 50;

  static Future<ToolExecution> execute(
    String name,
    Map<String, dynamic> arguments, {
    String? fileContent,
    String? fileName,
    WorkspaceService? workspace,
  }) async {
    switch (name) {
      case 'get_current_time':
        final now = DateTime.now();
        return ToolExecution(
          true,
          '${AppStrings.current.t('tool.now')} ${_format(now)} '
          '${AppStrings.current.t('tool.timezone')}',
        );

      case 'calculate':
        final expression = (arguments['expression'] as String? ?? '').trim();
        if (expression.isEmpty) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.emptyExpression'),
          );
        }
        if (expression.length > maxExpressionChars) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.calculateSyntax'),
          );
        }
        try {
          final value = _ExpressionParser(expression).parse();
          return ToolExecution(true, '$expression = ${_trimNumber(value)}');
        } catch (error) {
          if (error is FormatException) {
            return ToolExecution(
              false,
              AppStrings.current.t('tool.calculateSyntax'),
            );
          }
          return ToolExecution(
            false,
            AppStrings.current.t('tool.calculateFailed'),
          );
        }

      case 'read_local_file':
        if (fileContent == null) {
          return ToolExecution(false, AppStrings.current.t('tool.noFile'));
        }
        final text = fileContent.length > maxFileChars
            ? fileContent.substring(0, maxFileChars)
            : fileContent;
        return ToolExecution(
          true,
          AppStrings.current.t('tool.fileContent', {
            'name': fileName ?? '',
            'text': text,
          }),
        );

      case 'save_file':
        final filename = _safeName(
          arguments['filename'] as String? ?? 'file.txt',
        );
        final content = arguments['content'] as String? ?? '';
        if (content.isEmpty) {
          return ToolExecution(false, AppStrings.current.t('tool.emptyFile'));
        }
        try {
          final path = await DownloadService.saveText(
            filename: filename,
            content: content,
          );
          return ToolExecution(
            true,
            AppStrings.current.t('tool.saved', {
              'path': path,
              'count': content.length,
              'chars': AppStrings.current.plural('chat.chars', content.length),
            }),
          );
        } catch (_) {
          return ToolExecution(false, AppStrings.current.t('error.saveFailed'));
        }

      case 'workspace_list':
        if (workspace == null) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspaceUnavailable'),
          );
        }
        try {
          final entries = await workspace.list();
          if (entries.isEmpty) {
            return ToolExecution(
              true,
              AppStrings.current.t('tool.workspaceEmpty'),
            );
          }
          final lines = [
            for (final entry in entries)
              '${entry.path} (${_formatBytes(entry.size)})',
          ].join('\n');
          return ToolExecution(
            true,
            AppStrings.current.t('tool.workspaceFiles', {'files': lines}),
          );
        } on WorkspaceException catch (error) {
          return ToolExecution(false, error.message);
        } catch (_) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspaceUnavailable'),
          );
        }

      case 'workspace_read':
        if (workspace == null) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspaceUnavailable'),
          );
        }
        final relativePath = (arguments['path'] as String? ?? '').trim();
        if (relativePath.isEmpty) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspacePathRequired'),
          );
        }
        try {
          final content = await workspace.readText(relativePath);
          final text = content.length > maxFileChars
              ? content.substring(0, maxFileChars)
              : content;
          return ToolExecution(
            true,
            AppStrings.current.t('tool.workspaceContent', {
              'path': relativePath,
              'text': text,
            }),
          );
        } on WorkspaceException catch (error) {
          return ToolExecution(false, error.message);
        } catch (_) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspaceReadFailed'),
          );
        }

      case 'workspace_search':
        if (workspace == null) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspaceUnavailable'),
          );
        }
        final query = (arguments['query'] as String? ?? '').trim();
        if (query.isEmpty) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspaceQueryRequired'),
          );
        }
        try {
          final matches = await workspace.search(query);
          if (matches.isEmpty) {
            return ToolExecution(
              true,
              AppStrings.current.t('tool.workspaceNoMatches'),
            );
          }
          final lines = [
            for (final match in matches)
              '${match.path}:${match.line}: ${match.text}',
          ].join('\n');
          return ToolExecution(
            true,
            AppStrings.current.t('tool.workspaceMatches', {
              'count': matches.length,
              'matches': lines,
            }),
          );
        } on WorkspaceException catch (error) {
          return ToolExecution(false, error.message);
        } catch (_) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspaceReadFailed'),
          );
        }

      case 'workspace_write':
        if (workspace == null) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspaceUnavailable'),
          );
        }
        final path = (arguments['path'] as String? ?? '').trim();
        final content = arguments['content'] as String? ?? '';
        if (path.isEmpty) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspacePathRequired'),
          );
        }
        if (content.isEmpty) {
          return ToolExecution(false, AppStrings.current.t('tool.emptyFile'));
        }
        try {
          await workspace.writeText(path, content);
          return ToolExecution(
            true,
            AppStrings.current.t('tool.workspaceSaved', {
              'path': path,
              'count': content.length,
              'chars': AppStrings.current.plural('chat.chars', content.length),
            }),
          );
        } on WorkspaceException catch (error) {
          return ToolExecution(false, error.message);
        } catch (_) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspaceWriteFailed'),
          );
        }

      case 'workspace_run':
        if (workspace == null) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspaceUnavailable'),
          );
        }
        final scriptPath = (arguments['path'] as String? ?? '').trim();
        if (scriptPath.isEmpty) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspacePathRequired'),
          );
        }
        final language = ScriptLanguage.fromPath(scriptPath);
        if (language == null) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspaceRunUnsupported'),
          );
        }
        try {
          final source = await workspace.readText(scriptPath);
          final root = await workspace.root();
          final input = arguments['input'];
          final result = await ScriptRunnerRegistry.run(
            source,
            path: scriptPath,
            workingDirectory: root.path,
            standardInput: input is String ? input : null,
          );
          RunHistory.instance.record(
            path: scriptPath,
            source: RunSource.agent,
            language: language.label,
            ok: result.ok,
            timedOut: result.timedOut,
            duration: result.duration,
            logs: result.logs,
            error: result.error,
          );
          final logs = result.logs.isEmpty
              ? AppStrings.current.t('tool.workspaceNoOutput')
              : result.logs.join('\n');
          return ToolExecution(
            result.ok,
            result.ok
                ? AppStrings.current.t('tool.workspaceRunOk', {
                    'path': scriptPath,
                    'logs': logs,
                    'ms': result.duration.inMilliseconds,
                  })
                : AppStrings.current.t('tool.workspaceRunResult', {
                    'path': scriptPath,
                    'logs': logs,
                    'ms': result.duration.inMilliseconds,
                    'error': result.error ?? '',
                  }),
          );
        } on WorkspaceException catch (error) {
          return ToolExecution(false, error.message);
        } catch (_) {
          return ToolExecution(
            false,
            AppStrings.current.t('tool.workspaceRunFailed'),
          );
        }

      default:
        return ToolExecution(
          false,
          AppStrings.current.t('chat.toolUnknownName', {'name': name}),
        );
    }
  }

  static String _format(DateTime date) {
    String two(int value) => value.toString().padLeft(2, '0');
    final english = AppStrings.current.locale.languageCode == 'en';
    final weekdays = english
        ? const [
            'Monday',
            'Tuesday',
            'Wednesday',
            'Thursday',
            'Friday',
            'Saturday',
            'Sunday',
          ]
        : const [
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

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes Б';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} КБ';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} МБ';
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
  int _depth = 0;

  double parse() {
    final value = _expression();
    _skipSpaces();
    if (_index != source.length) {
      throw FormatException('лишние символы: ${source.substring(_index)}');
    }
    if (!value.isFinite) {
      throw const FormatException('результат не является числом');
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
        final divisor = _factor();
        if (divisor == 0) throw const FormatException('деление на ноль');
        value %= divisor;
      } else {
        return value;
      }
    }
  }

  double _factor() {
    _skipSpaces();
    if (_depth >= ClientTools.maxExpressionDepth) {
      throw const FormatException('слишком глубокое выражение');
    }
    _depth++;
    try {
      if (_consume('-')) return -_factor();
      if (_consume('+')) return _factor();
      if (_consume('(')) {
        final value = _expression();
        _skipSpaces();
        if (!_consume(')')) {
          throw const FormatException('нет закрывающей скобки');
        }
        return value;
      }
      return _number();
    } finally {
      _depth--;
    }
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
