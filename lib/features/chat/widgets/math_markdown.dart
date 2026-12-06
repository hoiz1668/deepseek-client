import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

import '../../../core/network/safe_link_launcher.dart';
import 'code_block.dart';

/// Рендерит markdown и превращает формулы LaTeX в настоящие формулы.
/// Поддерживает `$$...$$`, `\[...\]`, `\(...\)` и `$...$`.
class MarkdownWithMath extends StatelessWidget {
  const MarkdownWithMath({
    super.key,
    required this.data,
    required this.styleSheet,
    this.selectable = true,
    this.mathEnabled = true,
  });

  final String data;
  final MarkdownStyleSheet styleSheet;
  final bool selectable;

  /// Для очень длинного живого ответа формулы временно не разбираем:
  /// четыре regex-прохода по всему растущему тексту заметно дороже, чем
  /// показать LaTeX как есть до завершения стрима.
  final bool mathEnabled;

  @override
  Widget build(BuildContext context) {
    final bundle = mathEnabled
        ? _MathBundle.extract(data)
        : _MathBundle(data, const {});

    return MarkdownBody(
      data: _escapeRawHtml(bundle.markdown),
      selectable: selectable,
      styleSheet: styleSheet,
      onTapLink: (text, href, title) {
        if (href != null && href.isNotEmpty) {
          openSafeExternalLink(href);
        }
      },
      // Ответ модели не должен автоматически тянуть изображения с
      // произвольных URL или читать локальные file:// файлы.
      imageBuilder: (uri, title, alt) => const SizedBox.shrink(),
      extensionSet: bundle.segments.isEmpty
          ? null
          : md.ExtensionSet(md.ExtensionSet.gitHubFlavored.blockSyntaxes, [
              ...md.ExtensionSet.gitHubFlavored.inlineSyntaxes,
              _MathTokenSyntax(),
            ]),
      builders: {
        'pre': CodeBlockBuilder(styleSheet),
        if (bundle.segments.isNotEmpty)
          'math': _MathBuilder(bundle.segments, styleSheet),
      },
    );
  }
}

class _MathSegment {
  const _MathSegment(this.tex, this.display);
  final String tex;
  final bool display;
}

class _MathBundle {
  const _MathBundle(this.markdown, this.segments);

  final String markdown;
  final Map<String, _MathSegment> segments;

  static _MathBundle extract(String input) {
    final segments = <String, _MathSegment>{};
    var counter = 0;

    String store(String tex, bool display) {
      final key = 'mathtex${counter++}';
      segments[key] = _MathSegment(tex.trim(), display);
      return ':$key:';
    }

    // Код (fenced и inline) нельзя трогать math-преобразованием: иначе
    // `echo "$HOME"` или `\(` в примере кода превращаются в mathtex.
    final code = <String, String>{};
    var codeIndex = 0;
    var text = input.replaceAllMapped(
      RegExp(r'```[\s\S]*?```|~~~[\s\S]*?~~~|`[^`\n]*`'),
      (match) {
        final token = '\u0000ownkey_code_${codeIndex++}\u0000';
        code[token] = match.group(0)!;
        return token;
      },
    );

    text = text.replaceAllMapped(
      RegExp(r'\$\$([\s\S]+?)\$\$'),
      (m) => store(m.group(1)!, true),
    );
    text = text.replaceAllMapped(
      RegExp(r'\\\[([\s\S]+?)\\\]'),
      (m) => store(m.group(1)!, true),
    );
    text = text.replaceAllMapped(
      RegExp(r'\\\(([\s\S]+?)\\\)'),
      (m) => store(m.group(1)!, false),
    );
    // Одиночные $...$ берём только если внутри похоже на TeX,
    // чтобы не ломать обычные цены вроде «$5».
    text = text.replaceAllMapped(RegExp(r'(?<!\\)\$([^\n$]{1,400}?)\$'), (m) {
      final body = m.group(1)!;
      if (!RegExp(r'[\\^_{}=]').hasMatch(body)) return m.group(0)!;
      return store(body, false);
    });

    for (final entry in code.entries) {
      text = text.replaceAll(entry.key, entry.value);
    }

    return _MathBundle(text, segments);
  }
}

class _MathTokenSyntax extends md.InlineSyntax {
  _MathTokenSyntax() : super(r':mathtex(\d+):');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(md.Element.text('math', 'mathtex${match.group(1)}'));
    return true;
  }
}

class _MathBuilder extends MarkdownElementBuilder {
  _MathBuilder(this.segments, this.styleSheet);

  final Map<String, _MathSegment> segments;
  final MarkdownStyleSheet styleSheet;

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final segment = segments[element.textContent];
    if (segment == null) return Text(element.textContent);

    final baseStyle = (styleSheet.p ?? const TextStyle()).copyWith(
      fontSize: segment.display ? 18 : null,
    );

    return Padding(
      padding: EdgeInsets.symmetric(vertical: segment.display ? 6 : 0),
      child: Math.tex(
        segment.tex,
        mathStyle: segment.display ? MathStyle.display : MathStyle.text,
        textStyle: baseStyle,
        onErrorFallback: (error) => Text(
          segment.tex,
          style: baseStyle.copyWith(fontFamily: 'monospace', fontSize: 13),
        ),
      ),
    );
  }
}

/// Экранирует «сырые» HTML-теги вне блоков кода.
///
/// Стандартный markdown-рендерер не поддерживает HTML и может выбросить
/// такой блок целиком: ответ модели с `<script>…</script>` выглядел пустым,
/// хотя был оплачен и сохранён. Экранирование показывает теги обычным
/// текстом (XSS при этом не выполняется).
String _escapeRawHtml(String input) {
  final code = <String, String>{};
  var codeIndex = 0;
  var text = input.replaceAllMapped(
    RegExp(r'```[\s\S]*?```|~~~[\s\S]*?~~~|`[^`\n]*`'),
    (match) {
      final token = '\u0000ownkey_html_${codeIndex++}\u0000';
      code[token] = match.group(0)!;
      return token;
    },
  );

  text = text.replaceAllMapped(
    RegExp(r'</?[a-zA-Z][a-zA-Z0-9-]*(?:\s[^<>]*)?/?>'),
    (match) => match.group(0)!.replaceAll('<', '&lt;').replaceAll('>', '&gt;'),
  );

  for (final entry in code.entries) {
    text = text.replaceAll(entry.key, entry.value);
  }
  return text;
}
