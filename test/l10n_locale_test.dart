import 'package:deepchat/l10n/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('English locale resolves localized UI strings', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppStrings.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppStrings.supportedLocales,
        home: Builder(
          builder: (context) => Text(context.l10n.t('chat.welcomeTitle')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('How can I help?'), findsOneWidget);
  });

  testWidgets('Russian locale resolves localized UI strings', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        localizationsDelegates: const [
          AppStrings.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppStrings.supportedLocales,
        home: Builder(
          builder: (context) => Text(context.l10n.t('chat.welcomeTitle')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Чем помочь?'), findsOneWidget);
  });
}
