import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/app_services.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final services = await AppServices.create();
    runApp(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: const DeepChatApp(),
      ),
    );
  } catch (error) {
    // Ошибка Keystore/БД/миграции не должна оставлять пустой экран.
    // Сырые детали пишем только в debug-лог: в интерфейсе они могут
    // содержать пути, SQL и другую внутреннюю информацию.
    if (kDebugMode) {
      debugPrint('DeepChat startup failure: $error');
    }
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 40),
                    const SizedBox(height: 16),
                    const Text(
                      'Не удалось открыть локальные данные приложения.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Код ошибки: DB-INIT',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Закройте и откройте приложение снова. Не очищайте '
                      'данные приложения сразу: это удалит историю. Если '
                      'ошибка повторится, сначала сделайте резервную копию '
                      'или обратитесь за помощью.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
