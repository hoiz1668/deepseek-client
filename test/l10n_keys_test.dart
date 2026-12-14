import 'dart:io';

import 'package:ownkey/l10n/app_strings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('RU and EN localization maps have the same keys', () {
    final ru = debugAppStrings['ru']!;
    final en = debugAppStrings['en']!;
    expect(
      en.keys.toSet(),
      ru.keys.toSet(),
      reason: 'Every key must exist in both locales',
    );
  });

  test('Every RU/EN string has the same named placeholders', () {
    final ru = debugAppStrings['ru']!;
    final en = debugAppStrings['en']!;
    final placeholder = RegExp(r'\{([a-zA-Z0-9_]+)\}');
    Set<String> placeholders(String value) =>
        placeholder.allMatches(value).map((match) => match.group(1)!).toSet();
    final mismatches = <String>[];
    for (final key in ru.keys) {
      final ruSet = placeholders(ru[key]!);
      final enSet = placeholders(en[key] ?? '');
      if (ruSet.length != enSet.length || !ruSet.containsAll(enSet)) {
        mismatches.add('$key: ru=$ruSet en=$enSet');
      }
    }
    expect(mismatches, isEmpty, reason: mismatches.join('\n'));
  });

  test('Every RU plural family has one/few/many forms', () {
    final ru = debugAppStrings['ru']!;
    final bases = ru.keys
        .where((key) => key.endsWith('_one'))
        .map((key) => key.substring(0, key.length - 4))
        .toSet();
    for (final base in bases) {
      expect(ru.containsKey('${base}_few'), isTrue, reason: '${base}_few');
      expect(ru.containsKey('${base}_many'), isTrue, reason: '${base}_many');
    }
  });

  test('Every literal localization key used in lib exists', () {
    final ru = debugAppStrings['ru']!;
    final sources = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList();
    final keyPattern = RegExp(r"\.t\('([a-zA-Z0-9_.]+)'");
    final pluralPattern = RegExp(
      r"\.(?:plural|formatCount)\('([a-zA-Z0-9_.]+)'",
    );
    final missing = <String>{};

    for (final file in sources) {
      final content = file.readAsStringSync();
      for (final match in keyPattern.allMatches(content)) {
        final key = match.group(1)!;
        if (!ru.containsKey(key)) missing.add('$key (${file.path})');
      }
      for (final match in pluralPattern.allMatches(content)) {
        final base = match.group(1)!;
        for (final suffix in ['_one', '_few', '_many']) {
          final key = '$base$suffix';
          if (!ru.containsKey(key)) missing.add('$key (${file.path})');
        }
      }
    }

    expect(missing, isEmpty, reason: 'Missing keys: ${missing.join(', ')}');
  });
}
