import 'package:ownkey/app/widgets/adaptive_layout.dart';
import 'package:ownkey/features/chat/widgets/composer.dart';
import 'package:ownkey/features/onboarding/onboarding_screen.dart';
import 'package:ownkey/l10n/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('класс устройства определяется по короткой стороне', () {
    expect(AppBreakpoints.isTablet(const Size(390, 844)), isFalse);
    expect(AppBreakpoints.isTablet(const Size(844, 390)), isFalse);
    expect(AppBreakpoints.isTablet(const Size(900, 1200)), isTrue);
    expect(AppBreakpoints.isTablet(const Size(1200, 900)), isTrue);

    expect(AppBreakpoints.isExpanded(const Size(390, 844)), isFalse);
    expect(AppBreakpoints.isExpanded(const Size(1200, 900)), isTrue);
  });

  test('в ландшафте с клавиатурой шапка убирается только на телефоне', () {
    const phoneLandscape = Size(900, 450);
    const phonePortrait = Size(450, 900);
    const tabletLandscape = Size(1200, 800);
    expect(
      AppBreakpoints.hideAppBarForKeyboard(phoneLandscape, keyboardOpen: true),
      isTrue,
    );
    expect(
      AppBreakpoints.hideAppBarForKeyboard(phoneLandscape, keyboardOpen: false),
      isFalse,
    );
    expect(
      AppBreakpoints.hideAppBarForKeyboard(phonePortrait, keyboardOpen: true),
      isFalse,
    );
    expect(
      AppBreakpoints.hideAppBarForKeyboard(tabletLandscape, keyboardOpen: true),
      isFalse,
    );
  });

  testWidgets('ReadableWidth центрирует и ограничивает контент на планшете', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ReadableWidth(
            maxWidth: 840,
            child: SizedBox(
              key: ValueKey('content'),
              width: double.infinity,
              height: 20,
            ),
          ),
        ),
      ),
    );

    final rect = tester.getRect(find.byKey(const ValueKey('content')));
    expect(rect.width, 840);
    expect(rect.left, (1200 - 840) / 2);
  });

  testWidgets('composer не переполняется на телефоне с крупным шрифтом', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final text = TextEditingController();
    addTearDown(text.dispose);

    await tester.pumpWidget(_composerApp(text));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
    expect(find.text('DeepThink'), findsOneWidget);
  });

  testWidgets('в горизонтальной ориентации поле ввода не растёт на 6 строк', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final text = TextEditingController();
    addTearDown(text.dispose);

    await tester.pumpWidget(_composerApp(text));
    await tester.pump();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.maxLines, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('онбординг помещается на планшете при шрифте 200%', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppStrings.supportedLocales,
          home: const OnboardingScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(FilledButton), findsWidgets);
  });
}

Widget _composerApp(TextEditingController text) {
  return MaterialApp(
    home: Scaffold(
      body: Composer(
        thinking: true,
        model: 'deepseek-flash',
        effort: 'high',
        webSearch: false,
        streaming: false,
        uploading: false,
        attachments: const [],
        uploads: const [],
        onSend: (_) async => true,
        onStop: () {},
        onThinkingChanged: (_) {},
        onModelChanged: (_) {},
        onEffortChanged: (_) {},
        onWebSearchChanged: (_) {},
        onPickAttachment: () {},
        onRemoveAttachment: (_) {},
        controller: text,
        listening: false,
        onMicTap: () {},
      ),
    ),
  );
}
