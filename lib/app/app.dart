import 'dart:async';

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

class OwnkeyApp extends ConsumerStatefulWidget {
  const OwnkeyApp({super.key});

  @override
  ConsumerState<OwnkeyApp> createState() => _OwnkeyAppState();
}

class _OwnkeyAppState extends ConsumerState<OwnkeyApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    final services = ref.read(appServicesProvider);
    WidgetsBinding.instance.addObserver(this);
    AppFeedback.preload();
    // Тихая проверка обновлений без модалки на старте. Ошибки не
    // показываются: точка/строка появятся только если апдейт найден.
    unawaited(services.updateController.checkSilently());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final services = ref.read(appServicesProvider);
    services.backgroundRuns.setAppInForeground(
      state == AppLifecycleState.resumed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = ref.watch(appServicesProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([
        services.settings,
        services.hasKey,
        services.hasAnyKey,
      ]),
      builder: (context, _) {
        final appSettings = services.settings.settings;
        AppFeedback.configure(
          haptics: appSettings.haptics,
          sounds: appSettings.sounds,
        );
        services.backgroundRuns.configure(
          backgroundWork: appSettings.backgroundWork,
          notifyOnComplete: appSettings.notifyOnComplete,
        );
        final locale = appSettings.locale;
        final showOnboarding =
            !services.hasAnyKey.value && !appSettings.onboardingSkipped;
        return MaterialApp(
          onGenerateTitle: (context) => context.l10n.t('app.title'),
          debugShowCheckedModeBanner: false,
          locale: locale == 'system' ? null : Locale(locale),
          theme: AppTheme.light,
          darkTheme: appSettings.oled ? AppTheme.oled : AppTheme.dark,
          themeMode: appSettings.themeMode,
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
          home: showOnboarding ? const OnboardingScreen() : const HomeScreen(),
        );
      },
    );
  }
}
