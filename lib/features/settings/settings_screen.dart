import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_services.dart';
import '../../app/widgets/adaptive_layout.dart';
import '../../core/api/chat_provider.dart';
import '../../core/api/provider_registry.dart';
import '../../core/feedback/app_feedback.dart';
import '../../core/storage/settings_controller.dart';
import '../../l10n/app_strings.dart';
import 'advanced_settings_screen.dart';
import 'key_setup_sheet.dart';
import 'providers_screen.dart';
import 'widgets/settings_widgets.dart';

/// Базовый экран настроек: только то, что нужно для первого запуска и
/// повседневного использования. Всё остальное живёт в «Расширенных».
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final AppServices _services;
  String? _maskedKey;
  bool _loadingKey = true;
  String? _keyProviderId;

  @override
  void initState() {
    super.initState();
    _services = ref.read(appServicesProvider);
    _services.settings.addListener(_onSettingsChanged);
    _loadKey();
  }

  @override
  void dispose() {
    _services.settings.removeListener(_onSettingsChanged);
    super.dispose();
  }

  void _onSettingsChanged() {
    final id = _services.settings.providerId;
    if (id != _keyProviderId) _loadKey();
  }

  ChatProvider _currentProvider() =>
      _services.providers.providerOrDefault(_services.settings.providerId);

  String _hostOf(ChatProvider provider) {
    if (provider.id == ProviderRegistry.officialId) return 'DeepSeek';
    final host = Uri.tryParse(provider.normalizedBaseUrl)?.host ?? '';
    return host.isEmpty ? provider.normalizedBaseUrl : host;
  }

  Future<void> _loadKey() async {
    final provider = _currentProvider();
    _keyProviderId = provider.id;
    final key = await _services.readKeyForProvider(provider.id);
    if (!mounted) return;
    setState(() {
      _maskedKey = key == null ? null : _mask(key);
      _loadingKey = false;
    });
  }

  String _mask(String key) {
    if (key.length <= 12) return '••••••••';
    return '${key.substring(0, 7)}••••••${key.substring(key.length - 4)}';
  }

  Future<void> _replaceKey() async {
    final provider = _currentProvider();
    final saved = await showKeySetupDialog(
      context,
      _services,
      providerId: provider.id,
    );
    if (saved) {
      await _services.refreshHasKey();
      await _loadKey();
    }
  }

  Future<void> _deleteKey() async {
    final l10n = context.l10n;
    final provider = _currentProvider();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.t('settings.deleteKeyTitle')),
        content: Text(l10n.t('settings.deleteKeyBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.t('common.cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.t('common.delete')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _services.keyStore.deleteProvider(provider.id);
    if (provider.id == _services.settings.providerId) {
      _services.apiStatus.updateProviderKey(provider, null);
    }
    await _services.refreshHasKey();
    final registry = _services.providers;
    var anyKeyLeft = false;
    for (final id in registry.ids) {
      if (id == provider.id) continue;
      if (await _services.readKeyForProvider(id) != null) {
        anyKeyLeft = true;
        break;
      }
    }
    if (!anyKeyLeft) {
      // Удаление последнего ключа должно вернуть онбординг, иначе
      // пользователь останется в Home без понимания, почему нельзя
      // отправлять сообщения.
      await _services.settings.setOnboardingSkipped(false);
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      _services.hasKey.value = false;
      _services.hasAnyKey.value = false;
      return;
    }
    if (mounted) await _loadKey();
  }

  Future<void> _openProviders() async {
    final settings = _services.settings;
    if (!settings.experimentalProviders &&
        settings.providerId == ProviderRegistry.officialId) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(context.l10n.t('settings.providerEnableHint'))),
      );
      return;
    }
    AppFeedback.selection();
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const ProvidersScreen()));
    if (!mounted) return;
    await _services.refreshHasKey();
    await _loadKey();
  }

  String _themeValue(SettingsController settings) {
    if (settings.oled) return 'oled';
    return switch (settings.themeMode) {
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
      ThemeMode.dark => 'dark',
    };
  }

  Future<void> _setTheme(SettingsController settings, String value) async {
    switch (value) {
      case 'light':
        await settings.update(
          settings.settings.copyWith(themeMode: ThemeMode.light, oled: false),
        );
      case 'system':
        await settings.update(
          settings.settings.copyWith(themeMode: ThemeMode.system, oled: false),
        );
      case 'oled':
        await settings.update(
          settings.settings.copyWith(themeMode: ThemeMode.dark, oled: true),
        );
      default:
        await settings.update(
          settings.settings.copyWith(themeMode: ThemeMode.dark, oled: false),
        );
    }
  }

  String _advancedSummary(SettingsController settings, AppStrings l10n) {
    final effort = switch (settings.effort) {
      'low' => l10n.t('settings.effortLow'),
      'max' => l10n.t('settings.effortMax'),
      _ => l10n.t('settings.effortHigh'),
    };
    final tools = l10n.t(
      settings.tools ? 'settings.enabled' : 'settings.disabled',
    );
    final limit = settings.maxTokens >= 1024
        ? '${settings.maxTokens ~/ 1024}K'
        : '${settings.maxTokens}';
    return l10n.t('settings.advancedSummary', {
      'effort': effort,
      'tools': tools,
      'limit': limit,
    });
  }

  Future<void> _openAdvanced() async {
    AppFeedback.selection();
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const AdvancedSettingsScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final settings = _services.settings;
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.t('settings.title'))),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final provider = _currentProvider();
          return ReadableWidth(
            // Настройки — форма, а не лента: держим одну читаемую колонку,
            // но центрируем её и не растягиваем карточки на весь планшет.
            maxWidth: AppBreakpoints.formMaxWidth,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                AppBreakpoints.isExpanded(MediaQuery.sizeOf(context)) ? 24 : 16,
                8,
                AppBreakpoints.isExpanded(MediaQuery.sizeOf(context)) ? 24 : 16,
                32,
              ),
              children: [
                SettingsSectionTitle(l10n.t('settings.sectionApiKey')),
                SettingsCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.key_outlined),
                        title: Text(
                          _loadingKey
                              ? l10n.t('common.loading')
                              : _maskedKey ?? l10n.t('settings.keyNotSet'),
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          l10n.t('settings.keySubtitleProvider', {
                            'host': _hostOf(provider),
                          }),
                        ),
                      ),
                      Row(
                        children: [
                          TextButton(
                            onPressed: _replaceKey,
                            child: Text(
                              l10n.t(
                                _maskedKey == null
                                    ? 'settings.addKey'
                                    : 'settings.replaceKey',
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _maskedKey == null ? null : _deleteKey,
                            style: TextButton.styleFrom(
                              foregroundColor: Theme.of(context)
                                  .colorScheme
                                  .error,
                            ),
                            child: Text(l10n.t('common.delete')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                SettingsSectionTitle(
                  l10n.t('settings.sectionProviderModel'),
                  subtitle: l10n.t('settings.modelDefaults'),
                ),
                SettingsCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.cloud_outlined),
                        title: Text(l10n.t('settings.provider')),
                        subtitle: Text(
                          '${providerDisplayName(provider)} · '
                          '${_hostOf(provider)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Icon(
                          settings.experimentalProviders
                              ? Icons.chevron_right
                              : Icons.lock_outline,
                          size: 20,
                        ),
                        onTap: _openProviders,
                      ),
                      const Divider(height: 1),
                      SettingsModelTile(
                        title: l10n.t('settings.modelFlash'),
                        subtitle: provider.id == ProviderRegistry.officialId
                            ? l10n.t('settings.modelFlashSubtitle')
                            : '${l10n.t('settings.modelFlashSubtitle')}\n'
                                  '${l10n.t('providers.modelMapped', {'model': provider.resolveModel('deepseek-flash')})}',
                        selected: settings.model == 'deepseek-flash',
                        onTap: () => settings.setModel('deepseek-flash'),
                      ),
                      SettingsModelTile(
                        title: l10n.t('settings.modelPro'),
                        subtitle: provider.id == ProviderRegistry.officialId
                            ? l10n.t('settings.modelProSubtitle')
                            : '${l10n.t('settings.modelProSubtitle')}\n'
                                  '${l10n.t('providers.modelMapped', {'model': provider.resolveModel('deepseek-v4-pro')})}',
                        selected: settings.model == 'deepseek-v4-pro',
                        onTap: () => settings.setModel('deepseek-v4-pro'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SettingsCard(
                  child: ListTile(
                    leading: const Icon(Icons.tune),
                    title: Text(l10n.t('settings.advanced')),
                    subtitle: Text(_advancedSummary(settings, l10n)),
                    trailing: const Icon(Icons.chevron_right, size: 20),
                    onTap: _openAdvanced,
                  ),
                ),
                const SizedBox(height: 20),
                SettingsSectionTitle(l10n.t('settings.sectionAppearance')),
                SettingsCard(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: SettingsChoiceGroup<String>(
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        padding: WidgetStatePropertyAll(
                          EdgeInsets.symmetric(horizontal: 6),
                        ),
                      ),
                      options: [
                        SettingsChoice(
                          'system',
                          l10n.t('settings.themeSystem'),
                        ),
                        SettingsChoice('light', l10n.t('settings.themeLight')),
                        SettingsChoice('dark', l10n.t('settings.themeDark')),
                        SettingsChoice('oled', l10n.t('settings.themeOled')),
                      ],
                      selected: _themeValue(settings),
                      onSelected: (value) => _setTheme(settings, value),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                SettingsSectionTitle(l10n.t('settings.sectionLanguage')),
                SettingsCard(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: SettingsChoiceGroup<String>(
                      options: [
                        SettingsChoice(
                          'system',
                          l10n.t('settings.languageSystem'),
                        ),
                        SettingsChoice('ru', l10n.t('settings.languageRu')),
                        SettingsChoice('en', l10n.t('settings.languageEn')),
                      ],
                      selected: settings.locale,
                      onSelected: settings.setLocale,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                SettingsSectionTitle(l10n.t('settings.sectionHaptics')),
                SettingsCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SwitchListTile(
                        value: settings.haptics,
                        onChanged: (value) {
                          settings.setHaptics(value);
                          AppFeedback.configure(
                            haptics: value,
                            sounds: settings.sounds,
                          );
                          if (value) AppFeedback.medium();
                        },
                        title: Text(l10n.t('settings.haptics')),
                        subtitle: Text(l10n.t('settings.hapticsSubtitle')),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                        ),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        value: settings.sounds,
                        onChanged: (value) {
                          settings.setSounds(value);
                          AppFeedback.configure(
                            haptics: settings.haptics,
                            sounds: value,
                          );
                          if (value) AppFeedback.success();
                        },
                        title: Text(l10n.t('settings.sounds')),
                        subtitle: Text(l10n.t('settings.soundsSubtitle')),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Center(
                  child: Text(
                    l10n.t('settings.footer'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      height: 1.6,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
