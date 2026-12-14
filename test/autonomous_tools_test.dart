import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/tools/client_tools.dart';

void main() {
  group('Автономный агент: allowlist инструментов', () {
    test('инструменты Workspace разрешены, но запуск кода — отдельно', () {
      for (final name in [
        'workspace_list',
        'workspace_read',
        'workspace_search',
      ]) {
        expect(
          autonomousToolAllowed(
            name,
            autonomousAgent: true,
            allowCodeRun: false,
          ),
          isTrue,
          reason: name,
        );
      }
      expect(
        autonomousToolAllowed(
          'workspace_write',
          autonomousAgent: true,
          allowCodeRun: true,
        ),
        isFalse,
      );
      expect(
        autonomousToolAllowed(
          'workspace_run',
          autonomousAgent: true,
          allowCodeRun: false,
        ),
        isFalse,
      );
      expect(
        autonomousToolAllowed(
          'workspace_run',
          autonomousAgent: true,
          allowCodeRun: true,
        ),
        isTrue,
      );
    });

    test('инструменты вне Workspace не авто-одобряются', () {
      for (final name in [
        'save_file',
        'read_local_file',
        'get_current_time',
        'calculate',
        'future_tool',
      ]) {
        expect(
          autonomousToolAllowed(
            name,
            autonomousAgent: true,
            allowCodeRun: true,
          ),
          isFalse,
          reason: name,
        );
      }
    });

    test('при выключенном агенте ничего не разрешено', () {
      expect(
        autonomousToolAllowed(
          'workspace_write',
          autonomousAgent: false,
          allowCodeRun: true,
        ),
        isFalse,
      );
    });
  });
}
