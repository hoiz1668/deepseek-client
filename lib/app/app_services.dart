import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_status.dart';
import '../core/api/chat_provider.dart';
import '../core/api/deepseek_api.dart';
import '../core/api/provider_registry.dart';
import '../core/background/background_run_coordinator.dart';
import '../core/db/app_database.dart';
import '../core/db/chat_repository.dart';
import '../core/export/chat_export.dart';
import '../core/export/deepseek_importer.dart';
import '../core/storage/key_store.dart';
import '../core/storage/settings_controller.dart';
import '../core/update/update_controller.dart';
import '../core/update/update_service.dart';
import '../core/voice/tts_service.dart';
import '../core/voice/voice_service.dart';
import '../core/workspace/python_packages.dart';
import '../core/workspace/workspace_service.dart';

class AppServices {
  AppServices({
    required this.repository,
    required this.keyStore,
    required this.api,
    required this.apiStatus,
    required this.settings,
    required this.hasKey,
    required this.updates,
    required this.updateController,
    BackgroundRunCoordinator? backgroundRuns,
    ValueNotifier<bool>? hasAnyKey,
    required this.tts,
    required this.voice,
    required this.exporter,
    required this.deepSeekImporter,
    required this.workspace,
  }) : backgroundRuns = backgroundRuns ?? BackgroundRunCoordinator(),
       hasAnyKey = hasAnyKey ?? ValueNotifier<bool>(hasKey.value);

  final ChatRepository repository;
  final KeyStore keyStore;
  final DeepSeekApi api;
  final ApiStatusController apiStatus;
  final SettingsController settings;

  /// true, если есть API-ключ у провайдера по умолчанию (для плашки
  /// «Ключ не добавлен» и подсказок в текущих настройках).
  final ValueNotifier<bool> hasKey;

  /// true, если есть ключ хотя бы у одного провайдера. По нему решается,
  /// показывать ли онбординг: переключение на провайдера без ключа не должно
  /// выбрасывать в онбординг DeepSeek.
  final ValueNotifier<bool> hasAnyKey;

  /// Увеличивается после массового удаления/импорта истории. HomeScreen
  /// перезагружает список и закрывает устаревший ChatController.
  final ValueNotifier<int> historyRevision = ValueNotifier<int>(0);
  final UpdateService updates;
  final UpdateController updateController;
  final BackgroundRunCoordinator backgroundRuns;
  final TtsService tts;
  final VoiceService voice;
  final ChatExportService exporter;
  final DeepSeekImporter deepSeekImporter;
  final WorkspaceService workspace;

  /// Реестр провайдеров, собранный из текущих настроек. Встроенные профили
  /// постоянны, пользовательские и переопределения моделей читаются на лету.
  ProviderRegistry get providers =>
      ProviderRegistry.fromSettings(settings.settings);

  /// Активный провайдер по умолчанию (для новых чатов и индикатора статуса).
  ChatProvider get activeProvider =>
      providers.providerOrDefault(settings.providerId);

  /// Читает ключ именно этого провайдера. Для официального DeepSeek
  /// используется исторический метод `read()` (в нём же миграция старого
  /// ключа), чтобы не ломать совместимость с тестовыми хранилищами.
  Future<String?> readKeyForProvider(String providerId) async {
    try {
      if (providerId == ProviderRegistry.officialId) {
        return await keyStore.read();
      }
      return await keyStore.readProvider(providerId);
    } catch (_) {
      return null;
    }
  }

  /// Пересчитывает `hasKey` для провайдера по умолчанию и `hasAnyKey`
  /// по всем известным провайдерам.
  Future<void> refreshHasKey() async {
    final activeId = settings.providerId;
    final hasActive = await readKeyForProvider(activeId) != null;
    hasKey.value = hasActive;
    var any = hasActive;
    if (!any) {
      for (final id in providers.ids) {
        if (id == activeId) continue;
        if (await readKeyForProvider(id) != null) {
          any = true;
          break;
        }
      }
    }
    hasAnyKey.value = any;
  }

  bool _watchingSettings = false;
  String _lastProviderId = ProviderRegistry.officialId;

  void _watchSettings() {
    _lastProviderId = settings.providerId;
    if (_watchingSettings) return;
    _watchingSettings = true;
    settings.addListener(_onSettingsChanged);
  }

  void _onSettingsChanged() {
    final id = settings.providerId;
    if (id == _lastProviderId) return;
    _lastProviderId = id;
    unawaited(refreshHasKey());
  }

  static Future<AppServices> create() async {
    final keyStore = KeyStore();
    final databaseKey = await keyStore.databaseKey(
      databaseExists: await AppDatabase.hasEncryptedDatabase(),
    );
    final database = await AppDatabase.open(password: databaseKey);
    final settings = await SettingsController.load();
    final registry = ProviderRegistry.fromSettings(settings.settings);
    final initialProvider = registry.providerOrDefault(settings.providerId);
    final activeHasKey =
        await keyStore.readProvider(initialProvider.id) != null;
    var anyKey = activeHasKey;
    if (!anyKey) {
      for (final id in registry.ids) {
        if (id == initialProvider.id) continue;
        if (await keyStore.readProvider(id) != null) {
          anyKey = true;
          break;
        }
      }
    }
    unawaited(settings.maybeRefreshRates());
    unawaited(ChatExportService.cleanupTempFiles());
    await PythonPackagesManifest.load();
    final repository = ChatRepository(database);
    final updates = UpdateService();
    final updateController = await UpdateController.load(updates);
    final backgroundRuns = BackgroundRunCoordinator();
    try {
      await backgroundRuns.init();
    } catch (_) {
      // Нативный мост недоступен — уведомления просто не появятся.
    }
    final services = AppServices(
      repository: repository,
      keyStore: keyStore,
      api: DeepSeekApi(),
      apiStatus: ApiStatusController(),
      settings: settings,
      hasKey: ValueNotifier<bool>(activeHasKey),
      hasAnyKey: ValueNotifier<bool>(anyKey),
      updates: updates,
      updateController: updateController,
      backgroundRuns: backgroundRuns,
      tts: TtsService(),
      voice: VoiceService(),
      exporter: ChatExportService(repository),
      deepSeekImporter: DeepSeekImporter(repository),
      workspace: WorkspaceService(),
    );
    services._watchSettings();
    return services;
  }
}

final appServicesProvider = Provider<AppServices>(
  (ref) => throw UnimplementedError('AppServices не инициализированы'),
);
