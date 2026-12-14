import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/workspace/workspace_service.dart';
import 'package:ownkey/features/workspace/python_packages_screen.dart';

void main() {
  late Directory root;
  late WorkspaceService workspace;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ownkey-packages-ui-test');
    workspace = WorkspaceService(root: root);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  testWidgets('экран показывает встроенные библиотеки и диалог установки', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: PythonPackagesScreen(workspace: workspace)),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      if (find.textContaining('requests 2.34.2').evaluate().isNotEmpty) break;
    }
    expect(find.byType(CircularProgressIndicator), findsNothing);

    expect(find.text('Библиотеки Python'), findsOneWidget);
    expect(find.textContaining('requests 2.34.2'), findsOneWidget);
    expect(find.text('Встроенные библиотеки'), findsOneWidget);

    await tester.tap(find.text('Установить пакет'));
    await tester.pumpAndSettle();
    expect(find.text('Установить пакет с PyPI'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'six');
    await tester.pump();
    await tester.tap(find.text('Установить'));
    await tester.pumpAndSettle();

    expect(find.text('Установить six?'), findsOneWidget);
    expect(find.textContaining('с правами приложения'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
  });
}
