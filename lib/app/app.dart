import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/feedback/app_feedback.dart';
import '../l10n/app_strings.dart';
import '../features/home/home_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import 'app_services.dart';
import 'theme.dart';
import 'widgets/adaptive_layout.dart';

class OwnkeyApp extends ConsumerWidget {
  const OwnkeyApp({super.key});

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
          onGenerateTitle: (context) => context.l10n.t('app.title'),
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: services.settings.oled ? AppTheme.oled : AppTheme.dark,
          themeMode: services.settings.themeMode,
          themeAnimationDuration: const Duration(milliseconds: 320),
          themeAnimationCurve: Curves.easeOutCubic,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppStrings.supportedLocales,
          builder: (context, child) {
            final strings = context.l10n;
            AppStrings.current = strings;
            final brightness = Theme.of(context).brightness;
            final overlay =
                (brightness == Brightness.dark
                        ? SystemUiOverlayStyle.light
                        : SystemUiOverlayStyle.dark)
                    .copyWith(
                      statusBarColor: Colors.transparent,
                      systemNavigationBarColor: Theme.of(context)
                          .scaffoldBackgroundColor,
                      systemNavigationBarIconBrightness:
                          brightness == Brightness.dark
                          ? Brightness.light
                          : Brightness.dark,
                    );
            // Snackbar'ы на планшете не должны растягиваться на всю
            // ширину и перекрывать список чатов. На телефоне оставляем
            // стандартные отступы (width: null).
            final wide = AppBreakpoints.isTablet(MediaQuery.sizeOf(context));
            final theme = Theme.of(context);
            return Theme(
              data: theme.copyWith(
                snackBarTheme: theme.snackBarTheme.copyWith(
                  width: wide ? 560 : null,
                ),
              ),
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: overlay,
                child: child ?? const SizedBox.shrink(),
              ),
            );
          },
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
