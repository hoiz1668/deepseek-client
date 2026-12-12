import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_status.dart';
import '../core/api/deepseek_api.dart';
import '../core/db/app_database.dart';
import '../core/db/chat_repository.dart';
import '../core/export/chat_export.dart';
import '../core/export/deepseek_importer.dart';
import '../core/storage/key_store.dart';
import '../core/storage/settings_controller.dart';
import '../core/update/update_service.dart';
import '../core/voice/tts_service.dart';
import '../core/voice/voice_service.dart';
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
    required this.tts,
    required this.voice,
    required this.exporter,
    required this.deepSeekImporter,
    required this.workspace,
  });

  final ChatRepository repository;
  final KeyStore keyStore;
  final DeepSeekApi api;
  final ApiStatusController apiStatus;
  final SettingsController settings;

  /// true, если в хранилище есть API-ключ. От этого зависит, показывать
  /// онбординг или само приложение.
  final ValueNotifier<bool> hasKey;

  /// Увеличивается после массового удаления/импорта истории. HomeScreen
  /// перезагружает список и закрывает устаревший ChatController.
  final ValueNotifier<int> historyRevision = ValueNotifier<int>(0);
  final UpdateService updates;
  final TtsService tts;
  final VoiceService voice;
  final ChatExportService exporter;
  final DeepSeekImporter deepSeekImporter;
  final WorkspaceService workspace;

  static Future<AppServices> create() async {
    final keyStore = KeyStore();
    final databaseKey = await keyStore.databaseKey(
      databaseExists: await AppDatabase.hasEncryptedDatabase(),
    );
    final database = await AppDatabase.open(password: databaseKey);
    final settings = await SettingsController.load();
    final hasKey = await keyStore.hasKey();
    unawaited(settings.maybeRefreshRates());
    unawaited(ChatExportService.cleanupTempFiles());
    final repository = ChatRepository(database);
    return AppServices(
      repository: repository,
      keyStore: keyStore,
      api: DeepSeekApi(),
      apiStatus: ApiStatusController(),
      settings: settings,
      hasKey: ValueNotifier<bool>(hasKey),
      updates: UpdateService(),
      tts: TtsService(),
      voice: VoiceService(),
      exporter: ChatExportService(repository),
      deepSeekImporter: DeepSeekImporter(repository),
      workspace: WorkspaceService(),
    );
  }
}

final appServicesProvider = Provider<AppServices>(
  (ref) => throw UnimplementedError('AppServices не инициализированы'),
);
