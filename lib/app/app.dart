import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/feedback/app_feedback.dart';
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
      builder: (context, _) {
        AppFeedback.configure(
          haptics: services.settings.haptics,
          sounds: services.settings.sounds,
        );
        return MaterialApp(
          title: 'DeepChat',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: services.settings.oled ? AppTheme.oled : AppTheme.dark,
          themeMode: services.settings.themeMode,
          themeAnimationDuration: const Duration(milliseconds: 320),
          themeAnimationCurve: Curves.easeOutCubic,
          home: ValueListenableBuilder<bool>(
            valueListenable: services.hasKey,
            builder: (context, hasKey, _) =>
                hasKey ? const HomeScreen() : const OnboardingScreen(),
          ),
        );
      },
    );
  }
}
