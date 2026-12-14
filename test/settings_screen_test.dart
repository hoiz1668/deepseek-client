import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/app/app_services.dart';
import 'package:ownkey/core/api/api_status.dart';
import 'package:ownkey/core/api/deepseek_api.dart';
import 'package:ownkey/core/db/chat_repository.dart';
import 'package:ownkey/core/export/chat_export.dart';
import 'package:ownkey/core/export/deepseek_importer.dart';
import 'package:ownkey/core/storage/key_store.dart';
import 'package:ownkey/core/storage/settings_controller.dart';
import 'package:ownkey/core/update/update_controller.dart';
import 'package:ownkey/core/update/update_service.dart';
import 'package:ownkey/core/voice/tts_service.dart';
import 'package:ownkey/core/voice/voice_service.dart';
import 'package:ownkey/core/workspace/workspace_service.dart';
import 'package:ownkey/features/settings/key_setup_sheet.dart';
import 'package:ownkey/features/settings/settings_screen.dart';
import 'package:ownkey/l10n/app_strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeKeyStore implements KeyStore {
  @override
  Future<String?> read() async => 'sk-test-key-1234567890';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeApiStatus extends ChangeNotifier implements ApiStatusController {
  @override
  void updateApiKey(String? apiKey) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRepository implements ChatRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeApi implements DeepSeekApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUpdates extends UpdateService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTts implements TtsService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeVoice implements VoiceService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeExporter implements ChatExportService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeImporter implements DeepSeekImporter {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<AppServices> _services() async {
  SharedPreferences.setMockInitialValues({
    'app_settings_v1': jsonEncode(const AppSettings().toJson()),
    'fx_rates_v1': jsonEncode({
      'updated_at': 1,
      'rates': <String, double>{},
      'source': 'test',
    }),
  });
  final settings = await SettingsController.load();
  final updates = _FakeUpdates();
  final updateController = await UpdateController.load(updates);
  return AppServices(
    repository: _FakeRepository(),
    keyStore: _FakeKeyStore(),
    api: _FakeApi(),
    apiStatus: _FakeApiStatus(),
    settings: settings,
    hasKey: ValueNotifier(true),
    updates: updates,
    updateController: updateController,
    tts: _FakeTts(),
    voice: _FakeVoice(),
    exporter: _FakeExporter(),
    deepSeekImporter: _FakeImporter(),
    workspace: WorkspaceService(),
  );
}

Widget _app(AppServices services) {
  return ProviderScope(
    overrides: [appServicesProvider.overrideWithValue(services)],
    child: MaterialApp(
      locale: const Locale('ru'),
      localizationsDelegates: const [
        AppStrings.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppStrings.supportedLocales,
      builder: (context, child) {
        AppStrings.current = context.l10n;
        return child ?? const SizedBox.shrink();
      },
      home: const SettingsScreen(),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('базовый экран настроек не показывает расширенные опции', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final services = await _services();
    await tester.pumpWidget(_app(services));
    await tester.pumpAndSettle();

    expect(find.text('Расширенные настройки'), findsOneWidget);
    expect(find.text('Язык'.toUpperCase()), findsOneWidget);
    expect(find.text('Глубина размышлений'), findsNothing);
    expect(find.text('Лимит ответа'), findsNothing);
    expect(find.text('Инструкция для модели'), findsNothing);
    expect(find.text('Автономный агент'), findsNothing);
  });

  testWidgets('расширенные настройки открываются и меняют язык', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final services = await _services();
    await tester.pumpWidget(_app(services));
    await tester.pumpAndSettle();

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(services.settings.locale, 'en');
    expect(await services.keyStore.read(), isNotNull);

    await tester.tap(find.text('Расширенные настройки'));
    await tester.pumpAndSettle();
    expect(find.text('Автономный агент'), findsOneWidget);
    expect(find.text('Глубина размышлений'), findsOneWidget);
  });

  testWidgets(
    'экран провайдеров открывается по флагу и OpenRouter скрывает возможности',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final services = await _services();
      await services.settings.setExperimentalProviders(true);
      await tester.pumpWidget(_app(services));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Провайдер'));
      await tester.pumpAndSettle();
      expect(find.text('OpenRouter'), findsOneWidget);
      expect(find.text('SiliconFlow'), findsOneWidget);

      // Диалог добавления должен реально строиться (AlertDialog + IntrinsicWidth).
      await tester.tap(find.text('Добавить провайдера'));
      await tester.pumpAndSettle();
      expect(find.text('Новый провайдер'), findsOneWidget);
      expect(find.text('Базовый URL API'), findsOneWidget);
      expect(find.text('API-ключ'), findsOneWidget);
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('OpenRouter'));
      await tester.pumpAndSettle();
      expect(find.text('Веб-поиск'), findsOneWidget);
      expect(
        find.text('ID у провайдера: deepseek/deepseek-chat'),
        findsOneWidget,
      );
      expect(find.text('недоступно'), findsWidgets);
    },
  );

  testWidgets('диалог ключа не локализует уже готовый заголовок повторно', (
    tester,
  ) async {
    final services = await _services();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppStrings.supportedLocales,
          builder: (context, child) {
            AppStrings.current = context.l10n;
            return child ?? const SizedBox.shrink();
          },
          home: Scaffold(
            body: KeySetupDialog(
              services: services,
              title: 'Добавить API-ключ',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Добавить API-ключ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
