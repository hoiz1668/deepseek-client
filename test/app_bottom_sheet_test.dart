import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/app/widgets/adaptive_layout.dart';
import 'package:ownkey/app/widgets/app_bottom_sheet.dart';

void main() {
  testWidgets('на планшете шторка привязана к панели чата', (tester) async {
    const size = Size(1200, 900);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (value) {
              context = value;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );

    unawaited(
      showAppBottomSheet<void>(
        context: context,
        builder: (_) =>
            const SizedBox(height: 120, child: Center(child: Text('sheet'))),
      ),
    );
    await tester.pumpAndSettle();

    // Панель чата начинается после сайдбара; шторка не должна
    // центрироваться по всему экрану и наезжать на список чатов.
    final sidebar = AppBreakpoints.sidebarWidth(size);
    final sheet = tester.getRect(find.text('sheet'));
    expect(sheet.left, greaterThan(sidebar));
  });
}
