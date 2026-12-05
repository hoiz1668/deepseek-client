import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/deepseek_api.dart';
import '../core/db/app_database.dart';
import '../core/db/chat_repository.dart';
import '../core/storage/key_store.dart';
import '../core/storage/settings_controller.dart';
import '../core/update/update_service.dart';

class AppServices {
  AppServices({
    required this.repository,
    required this.keyStore,
    required this.api,
    required this.settings,
    required this.hasKey,
    required this.updates,
  });

  final ChatRepository repository;
  final KeyStore keyStore;
  final DeepSeekApi api;
  final SettingsController settings;

  /// true, если в хранилище есть API-ключ. От этого зависит, показывать
  /// онбординг или само приложение.
  final ValueNotifier<bool> hasKey;
  final UpdateService updates;

  static Future<AppServices> create() async {
    final database = await AppDatabase.open();
    final settings = await SettingsController.load();
    final keyStore = KeyStore();
    final hasKey = await keyStore.hasKey();
    unawaited(settings.maybeRefreshRates());
    return AppServices(
      repository: ChatRepository(database),
      keyStore: keyStore,
      api: DeepSeekApi(),
      settings: settings,
      hasKey: ValueNotifier<bool>(hasKey),
      updates: UpdateService(),
    );
  }
}

final appServicesProvider = Provider<AppServices>(
  (ref) => throw UnimplementedError('AppServices не инициализированы'),
);
