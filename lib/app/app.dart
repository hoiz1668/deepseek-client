import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/home/home_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import 'app_services.dart';
import 'theme.dart';

class DeepChatApp extends ConsumerWidget {
  const DeepChatApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ref.watch(appServicesProvider);
    return ListenableBuilder(
      listenable: services.settings,
      builder: (context, _) => MaterialApp(
        title: 'DeepChat',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: services.settings.oled ? AppTheme.oled : AppTheme.dark,
        themeMode: services.settings.themeMode,
        home: ValueListenableBuilder<bool>(
          valueListenable: services.hasKey,
          builder: (context, hasKey, _) =>
              hasKey ? const HomeScreen() : const OnboardingScreen(),
        ),
      ),
    );
  }
}
