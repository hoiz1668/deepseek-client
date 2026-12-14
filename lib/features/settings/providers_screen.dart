import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_services.dart';
import '../../app/widgets/adaptive_layout.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/chat_provider.dart';
import '../../core/api/provider_registry.dart';
import '../../core/errors/friendly_error.dart';
import '../../core/feedback/app_feedback.dart';
import '../../l10n/app_strings.dart';
import 'key_setup_sheet.dart';
import 'widgets/settings_widgets.dart';

IconData _providerIcon(ChatProvider provider) => switch (provider.id) {
  ProviderRegistry.officialId => Icons.cloud_done_outlined,
  'openrouter' => Icons.hub_outlined,
  'siliconflow' => Icons.bolt_outlined,
  _ => Icons.dns_outlined,
};

String _hostOf(String baseUrl) {
  final uri = Uri.tryParse(baseUrl);
  final host = uri?.host ?? '';
  return host.isEmpty ? baseUrl : host;
}

String _mask(String key) {
  if (key.length <= 12) return '••••••••';
  return '${key.substring(0, 7)}••••••${key.substring(key.length - 4)}';
}

/// Список провайдеров: встроенные DeepSeek/OpenRouter/SiliconFlow и
/// пользовательские OpenAI-совместимые шлюзы.
class ProvidersScreen extends ConsumerStatefulWidget {
  const ProvidersScreen({super.key});

  @override
  ConsumerState<ProvidersScreen> createState() => _ProvidersScreenState();
}

class _ProvidersScreenState extends ConsumerState<ProvidersScreen> {
  late final AppServices _services;
  final Map<String, String?> _keys = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _services = ref.read(appServicesProvider);
    _loadKeys();
  }

  Future<void> _loadKeys() async {
    final registry = _services.providers;
    final next = <String, String?>{};
    for (final provider in registry.all) {
      next[provider.id] = await _services.readKeyForProvider(provider.id);
    }
    if (!mounted) return;
    setState(() {
      _keys
        ..clear()
        ..addAll(next);
      _loading = false;
    });
  }

  Future<void> _addProvider() async {
    AppFeedback.selection();
    final id = await showDialog<String>(
      context: context,
      builder: (_) => _CustomProviderDialog(services: _services),
    );
    if (id == null || !mounted) return;
    await _loadKeys();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ProviderDetailScreen(providerId: id)),
    );
    if (mounted) await _loadKeys();
  }

  Future<void> _openDetail(ChatProvider provider) async {
    AppFeedback.selection();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ProviderDetailScreen(providerId: provider.id),
      ),
    );
    if (mounted) await _loadKeys();
  }

  @override
  Widget build(BuildContext context) {
    final settings = _services.settings;
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.t('providers.title'))),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final registry = ProviderRegistry.fromSettings(settings.settings);
          return ReadableWidth(
            maxWidth: AppBreakpoints.formMaxWidth,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                AppBreakpoints.isExpanded(MediaQuery.sizeOf(context)) ? 24 : 16,
                8,
                AppBreakpoints.isExpanded(MediaQuery.sizeOf(context)) ? 24 : 16,
                32,
              ),
              children: [
                Text(
                  l10n.t('providers.securityHint'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                for (final provider in registry.all) ...[
                  SettingsCard(
                    child: ListTile(
                      leading: Icon(_providerIcon(provider)),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              providerDisplayName(provider),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (provider.id == settings.providerId) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.primary
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                l10n.t('providers.defaultBadge'),
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        '${provider.normalizedBaseUrl}\n'
                        '${_loading ? l10n.t('common.loading') : (_keys[provider.id] == null ? l10n.t('providers.keyNotSet') : l10n.t('providers.keySet'))} · '
                        '${provider.supportsWebSearch ? l10n.t('providers.capAvailable') : l10n.t('providers.capUnavailable')} ${l10n.t('providers.capWebSearch').toLowerCase()}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                      isThreeLine: true,
                      trailing: const Icon(Icons.chevron_right, size: 20),
                      onTap: () => _openDetail(provider),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: _addProvider,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(l10n.t('providers.add')),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Экран одного провайдера: ключ, модели, проверка соединения, умолчание.
class ProviderDetailScreen extends ConsumerStatefulWidget {
  const ProviderDetailScreen({super.key, required this.providerId});

  final String providerId;

  @override
  ConsumerState<ProviderDetailScreen> createState() =>
      _ProviderDetailScreenState();
}

class _ProviderDetailScreenState extends ConsumerState<ProviderDetailScreen> {
  late final AppServices _services;
  String? _key;
  bool _loadingKey = true;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _services = ref.read(appServicesProvider);
    _loadKey();
  }

  ChatProvider? _provider() =>
      ProviderRegistry.fromSettings(_services.settings.settings)
          .byId(widget.providerId);

  Future<void> _loadKey() async {
    final key = await _services.readKeyForProvider(widget.providerId);
    if (!mounted) return;
    setState(() {
      _key = key;
      _loadingKey = false;
    });
  }

  Future<void> _replaceKey(ChatProvider provider) async {
    final saved = await showKeySetupDialog(
      context,
      _services,
      providerId: provider.id,
    );
    if (saved && mounted) await _loadKey();
  }

  Future<void> _deleteKey(ChatProvider provider) async {
    final l10n = context.l10n;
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
    if (mounted) await _loadKey();
  }

  Future<void> _makeDefault(ChatProvider provider) async {
    AppFeedback.selection();
    await _services.settings.selectProvider(
      provider.id,
      defaultModel: 'deepseek-flash',
    );
    await _services.refreshHasKey();
    final key = await _services.readKeyForProvider(provider.id);
    _services.apiStatus.updateProviderKey(provider, key);
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(context.l10n.t('providers.saved'))));
  }

  Future<void> _testConnection(ChatProvider provider) async {
    if (_checking) return;
    final l10n = context.l10n;
    final key = _key;
    if (key == null || key.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(l10n.t('providers.connectionNoKey'))),
      );
      return;
    }
    setState(() => _checking = true);
    try {
      await _services.api.validateKey(key, provider: provider);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(l10n.t('providers.connectionOk'))),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            friendlyError(error, fallback: l10n.t('onboarding.checkFailed')),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _pickModel(
    ChatProvider provider,
    String appModel,
    String label,
  ) async {
    final l10n = context.l10n;
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _ModelPickerDialog(
        services: _services,
        provider: provider,
        title: l10n.t('providers.pickModelTitle', {'model': label}),
        initial: provider.resolveModel(appModel),
      ),
    );
    if (result == null || !mounted) return;
    await _services.settings.setProviderAlias(provider.id, appModel, result);
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(l10n.t('providers.aliasSaved'))));
  }

  Future<void> _editCustom(ChatProvider provider) async {
    final id = await showDialog<String>(
      context: context,
      builder: (_) =>
          _CustomProviderDialog(services: _services, existing: provider),
    );
    if (id != null && mounted) await _loadKey();
  }

  Future<void> _deleteCustom(ChatProvider provider) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.t('providers.deleteTitle')),
        content: Text(
          l10n.t('providers.deleteBody', {
            'name': providerDisplayName(provider),
          }),
        ),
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
    final settings = _services.settings;
    final wasDefault = settings.providerId == provider.id;
    await _services.keyStore.deleteProvider(provider.id);
    final nextCustom = ProviderRegistry.removeCustom(
      settings.customProviders,
      provider.id,
    );
    final nextAliases = Map<String, Map<String, String>>.from(
      settings.providerAliases,
    )..remove(provider.id);
    await settings.update(
      settings.settings.copyWith(
        customProviders: nextCustom,
        providerAliases: nextAliases,
      ),
    );
    if (wasDefault) {
      await settings.selectProvider(
        ProviderRegistry.officialId,
        defaultModel: 'deepseek-flash',
      );
    }
    await _services.refreshHasKey();
    // Не оставляем в ApiStatusController удалённый ключ/URL.
    final activeSettings = _services.settings.settings;
    final activeProvider = ProviderRegistry.fromSettings(activeSettings)
        .providerOrDefault(activeSettings.providerId);
    final activeKey = await _services.readKeyForProvider(activeProvider.id);
    _services.apiStatus.updateProviderKey(activeProvider, activeKey);
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger?.showSnackBar(
      SnackBar(content: Text(l10n.t('providers.deleted'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = _services.settings;
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final provider = _provider();
        if (provider == null) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(child: Text(l10n.t('providers.notFound'))),
          );
        }
        final isDefault = settings.providerId == provider.id;
        final custom = !provider.builtIn;
        final flashModel = provider.resolveModel('deepseek-flash');
        final proModel = provider.resolveModel('deepseek-v4-pro');
        final scheme = Theme.of(context).colorScheme;
        return Scaffold(
          appBar: AppBar(
            title: Text(providerDisplayName(provider)),
            actions: [
              if (custom)
                IconButton(
                  tooltip: l10n.t('providers.edit'),
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _editCustom(provider),
                ),
            ],
          ),
          body: ReadableWidth(
            maxWidth: AppBreakpoints.formMaxWidth,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                AppBreakpoints.isExpanded(MediaQuery.sizeOf(context)) ? 24 : 16,
                8,
                AppBreakpoints.isExpanded(MediaQuery.sizeOf(context)) ? 24 : 16,
                32,
              ),
              children: [
                if (!provider.builtIn) ...[
                  Material(
                    color: scheme.errorContainer.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        l10n.t('providers.customWarning'),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurface, height: 1.4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                SettingsSectionTitle(l10n.t('providers.sectionDefault')),
                SettingsCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        leading: Icon(
                          isDefault
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          color: isDefault ? scheme.primary : null,
                        ),
                        title: Text(
                          isDefault
                              ? l10n.t('providers.isDefault')
                              : l10n.t('providers.makeDefault'),
                        ),
                        subtitle: Text(l10n.t('providers.defaultHint')),
                      ),
                      if (!isDefault)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          child: FilledButton.tonal(
                            onPressed: () => _makeDefault(provider),
                            child: Text(l10n.t('providers.makeDefault')),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                SettingsSectionTitle(l10n.t('providers.apiKey')),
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
                              : _key == null
                              ? l10n.t('providers.keyNotSet')
                              : _mask(_key!),
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          l10n.t('settings.keySubtitleProvider', {
                            'host': _hostOf(provider.normalizedBaseUrl),
                          }),
                        ),
                      ),
                      if (provider.id != ProviderRegistry.officialId)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                          child: Text(
                            l10n.t('providers.keySentWarning', {
                              'url': provider.normalizedBaseUrl,
                            }),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  height: 1.35,
                                ),
                          ),
                        ),
                      Row(
                        children: [
                          TextButton(
                            onPressed: () => _replaceKey(provider),
                            child: Text(
                              l10n.t(
                                _key == null
                                    ? 'settings.addKey'
                                    : 'settings.replaceKey',
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _key == null
                                ? null
                                : () => _deleteKey(provider),
                            style: TextButton.styleFrom(
                              foregroundColor: scheme.error,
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
                  l10n.t('providers.sectionModels'),
                  subtitle: l10n.t('providers.modelsHint'),
                ),
                SettingsCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        dense: true,
                        title: Text(l10n.t('providers.modelFlash')),
                        subtitle: Text(
                          l10n.t('providers.modelMapped', {
                            'model': flashModel,
                          }),
                        ),
                        trailing: const Icon(Icons.chevron_right, size: 20),
                        onTap: () => _pickModel(
                          provider,
                          'deepseek-flash',
                          l10n.t('providers.modelFlash'),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        dense: true,
                        title: Text(l10n.t('providers.modelPro')),
                        subtitle: Text(
                          l10n.t('providers.modelMapped', {'model': proModel}),
                        ),
                        trailing: const Icon(Icons.chevron_right, size: 20),
                        onTap: () => _pickModel(
                          provider,
                          'deepseek-v4-pro',
                          l10n.t('providers.modelPro'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                SettingsSectionTitle(l10n.t('providers.sectionCapabilities')),
                SettingsCard(
                  child: Column(
                    children: [
                      _CapabilityRow(
                        label: l10n.t('providers.capWebSearch'),
                        available: provider.capabilities.serverTools,
                        l10n: l10n,
                      ),
                      _CapabilityRow(
                        label: l10n.t('providers.capFiles'),
                        available: provider.capabilities.filesApi,
                        l10n: l10n,
                      ),
                      _CapabilityRow(
                        label: l10n.t('providers.capImages'),
                        available: provider.supportsImages,
                        l10n: l10n,
                      ),
                      _CapabilityRow(
                        label: l10n.t('providers.capThinking'),
                        available: provider.capabilities.thinkingObject,
                        l10n: l10n,
                      ),
                      _CapabilityRow(
                        label: l10n.t('providers.capReasoningObject'),
                        available: provider.capabilities.reasoningObject,
                        l10n: l10n,
                      ),
                      _CapabilityRow(
                        label: l10n.t('providers.capReasoningEffort'),
                        available: provider.capabilities.reasoningEffort,
                        l10n: l10n,
                      ),
                      _CapabilityRow(
                        label: l10n.t('providers.capEnableThinking'),
                        available: provider.capabilities.enableThinkingBool,
                        l10n: l10n,
                      ),
                      _CapabilityRow(
                        label: l10n.t('providers.capCache'),
                        available: provider.capabilities.usageCacheTokens,
                        l10n: l10n,
                      ),
                      _CapabilityRow(
                        label: l10n.t('providers.capStreamUsage'),
                        available: provider.capabilities.streamUsage,
                        l10n: l10n,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                SettingsSectionTitle(l10n.t('providers.sectionConnection')),
                SettingsCard(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: FilledButton.tonalIcon(
                      onPressed: _checking
                          ? null
                          : () => _testConnection(provider),
                      icon: _checking
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.network_check, size: 18),
                      label: Text(
                        _checking
                            ? l10n.t('providers.checking')
                            : l10n.t('providers.testConnection'),
                      ),
                    ),
                  ),
                ),
                if (custom) ...[
                  const SizedBox(height: 20),
                  SettingsCard(
                    child: ListTile(
                      leading: Icon(Icons.delete_outline, color: scheme.error),
                      title: Text(
                        l10n.t('providers.delete'),
                        style: TextStyle(color: scheme.error),
                      ),
                      onTap: () => _deleteCustom(provider),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CapabilityRow extends StatelessWidget {
  const _CapabilityRow({
    required this.label,
    required this.available,
    required this.l10n,
  });

  final String label;
  final bool available;
  final AppStrings l10n;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: Icon(
        available ? Icons.check_circle_outline : Icons.cancel_outlined,
        size: 20,
        color: available ? scheme.primary : scheme.onSurfaceVariant,
      ),
      title: Text(label),
      trailing: Text(
        l10n.t(
          available ? 'providers.capAvailable' : 'providers.capUnavailable',
        ),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: available ? scheme.primary : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ModelPickerDialog extends StatefulWidget {
  const _ModelPickerDialog({
    required this.services,
    required this.provider,
    required this.title,
    required this.initial,
  });

  final AppServices services;
  final ChatProvider provider;
  final String title;
  final String initial;

  @override
  State<_ModelPickerDialog> createState() => _ModelPickerDialogState();
}

class _ModelPickerDialogState extends State<_ModelPickerDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );
  bool _loading = false;
  String? _error;
  List<String> _models = const [];

  @override
  void initState() {
    super.initState();
    _loadModels();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadModels() async {
    final key = await widget.services.readKeyForProvider(widget.provider.id);
    if (!mounted) return;
    if (key == null || key.isEmpty) {
      setState(() => _error = context.l10n.t('providers.connectionNoKey'));
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final models = await widget.services.api.fetchDeepSeekModels(
        apiKey: key,
        provider: widget.provider,
      );
      if (!mounted) return;
      setState(() {
        _models = models;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      final l10n = context.l10n;
      setState(() {
        _loading = false;
        _error = l10n.t('providers.modelsFailed', {
          'error': friendlyError(
            error,
            fallback: l10n.t('onboarding.checkFailed'),
          ),
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: (MediaQuery.sizeOf(context).width - 72)
            .clamp(260.0, 440.0)
            .toDouble(),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _controller,
                autofocus: false,
                decoration: InputDecoration(
                  labelText: l10n.t('providers.manualModel'),
                  hintText: l10n.t('providers.aliasHint'),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _loading ? null : _loadModels,
                icon: const Icon(Icons.download_outlined, size: 18),
                label: Text(l10n.t('providers.loadModels')),
              ),
              const SizedBox(height: 10),
              if (_loading)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Text(l10n.t('providers.modelsLoading')),
                    ],
                  ),
                )
              else if (_error != null)
                Text(
                  _error!,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                )
              else if (_models.isEmpty)
                Text(
                  l10n.t('providers.modelsEmpty'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final model in _models)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            model,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 13,
                            ),
                          ),
                          onTap: () {
                            setState(() => _controller.text = model);
                          },
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.t('common.cancel')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, ''),
          child: Text(l10n.t('providers.resetModel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text(l10n.t('common.save')),
        ),
      ],
    );
  }
}

class _CustomProviderDialog extends StatefulWidget {
  const _CustomProviderDialog({required this.services, this.existing});

  final AppServices services;
  final ChatProvider? existing;

  @override
  State<_CustomProviderDialog> createState() => _CustomProviderDialogState();
}

class _CustomProviderDialogState extends State<_CustomProviderDialog> {
  late final TextEditingController _label = TextEditingController(
    text: widget.existing?.label ?? '',
  );
  late final TextEditingController _baseUrl = TextEditingController(
    text: widget.existing?.baseUrl ?? '',
  );
  final TextEditingController _apiKey = TextEditingController();
  late final TextEditingController _flash = TextEditingController(
    text: widget.existing?.resolveModel('deepseek-flash') ?? '',
  );
  late final TextEditingController _pro = TextEditingController(
    text: widget.existing?.resolveModel('deepseek-v4-pro') ?? '',
  );
  late ProviderAuth _auth = widget.existing?.auth ?? ProviderAuth.bearer;
  late bool _thinking = widget.existing?.capabilities.thinkingObject ?? false;
  late bool _reasoningObject =
      widget.existing?.capabilities.reasoningObject ?? true;
  late bool _reasoning = widget.existing?.capabilities.reasoningEffort ?? false;
  late bool _enableThinking =
      widget.existing?.capabilities.enableThinkingBool ?? false;
  late bool _serverTools = widget.existing?.capabilities.serverTools ?? false;
  late bool _files = widget.existing?.capabilities.filesApi ?? false;
  late bool _images = widget.existing?.capabilities.imageInput ?? true;
  late bool _streamUsage = widget.existing?.capabilities.streamUsage ?? true;
  // Для нового провайдера по умолчанию пробуем бесплатный GET /models;
  // если шлюз его не поддерживает — пользователь снимает галочку и ключ
  // проверяется коротким запросом к /chat/completions.
  late bool _validateModels =
      widget.existing == null ||
      widget.existing!.validation == ProviderValidation.models;
  bool _obscureKey = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    _baseUrl.dispose();
    _apiKey.dispose();
    _flash.dispose();
    _pro.dispose();
    super.dispose();
  }

  String? _urlError(ProviderUrlError error, AppStrings l10n) => switch (error) {
    ProviderUrlError.empty => l10n.t('providers.urlEmpty'),
    ProviderUrlError.invalid => l10n.t('providers.urlInvalid'),
    ProviderUrlError.notHttps => l10n.t('providers.urlNotHttps'),
    ProviderUrlError.userInfo => l10n.t('providers.urlUserInfo'),
    ProviderUrlError.missingHost => l10n.t('providers.urlHost'),
    ProviderUrlError.nonStandardPort => l10n.t('providers.urlPort'),
    ProviderUrlError.queryOrFragment => l10n.t('providers.urlQuery'),
    ProviderUrlError.privateHost => l10n.t('providers.urlPrivate'),
  };

  Future<bool> _confirmUnverified(String message) async {
    if (!mounted) return false;
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.t('onboarding.saveKeyTitle')),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.t('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.t('common.saveAnyway')),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _persist(
    String id, {
    required String key,
    required List<Map<String, dynamic>> nextCustom,
    required Map<String, Map<String, String>> nextAliases,
  }) async {
    if (key.isNotEmpty) {
      await widget.services.keyStore.writeProvider(id, key);
      await widget.services.refreshHasKey();
    }
    final settings = widget.services.settings;
    await settings.update(
      settings.settings.copyWith(
        customProviders: nextCustom,
        providerAliases: nextAliases,
      ),
    );
    // Если редактировали провайдера по умолчанию, синхронизируем ключ и
    // профиль в мониторе статуса, иначе старый URL/ключ останутся в памяти.
    if (settings.settings.providerId == id) {
      final updated = ProviderRegistry.fromSettings(settings.settings).byId(id);
      final activeKey = await widget.services.readKeyForProvider(id);
      if (updated != null) {
        widget.services.apiStatus.updateProviderKey(updated, activeKey);
      } else {
        widget.services.apiStatus.updateProviderKey(
          widget.services.activeProvider,
          activeKey,
        );
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop(id);
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = context.l10n;
    final label = _label.text.trim();
    if (label.isEmpty) {
      setState(() => _error = l10n.t('providers.labelRequired'));
      return;
    }
    final url = _baseUrl.text.trim();
    final urlError = validateProviderBaseUrl(url);
    if (urlError != null) {
      setState(() => _error = _urlError(urlError, l10n));
      return;
    }
    final settings = widget.services.settings;
    final id = widget.existing?.id ?? ProviderRegistry.newCustomId();
    final profile = ChatProvider(
      id: id,
      label: label,
      baseUrl: url.replaceAll(RegExp(r'/+$'), ''),
      chatPath: widget.existing?.chatPath ?? '/chat/completions',
      modelsPath: widget.existing?.modelsPath ?? '/models',
      auth: _auth,
      capabilities: ProviderCapabilities(
        thinkingObject: _thinking,
        reasoningObject: _reasoningObject,
        reasoningEffort: _reasoning,
        enableThinkingBool: _enableThinking,
        serverTools: _serverTools,
        filesApi: _files,
        balance: false,
        imageInput: _images,
        usageCacheTokens:
            widget.existing?.capabilities.usageCacheTokens ?? true,
        streamUsage: _streamUsage,
      ),
      modelAliases: const {},
      validation: _validateModels
          ? ProviderValidation.models
          : ProviderValidation.chat,
      builtIn: false,
    );
    final nextCustom = ProviderRegistry.upsertCustom(
      settings.customProviders,
      profile,
    );
    final nextAliases = <String, Map<String, String>>{
      for (final entry in settings.providerAliases.entries)
        entry.key: Map<String, String>.from(entry.value),
    };
    final models = <String, String>{};
    if (_flash.text.trim().isNotEmpty) {
      models['deepseek-flash'] = _flash.text.trim();
    }
    if (_pro.text.trim().isNotEmpty) {
      models['deepseek-v4-pro'] = _pro.text.trim();
    }
    if (models.isEmpty) {
      nextAliases.remove(id);
    } else {
      nextAliases[id] = models;
    }
    final key = _apiKey.text.trim();
    if (key.isNotEmpty && !isValidProviderApiKey(key)) {
      setState(() => _error = l10n.t('providers.keyInvalid'));
      return;
    }
    // Старый ключ привязан к прежнему адресу. Если пользователь меняет
    // base_url и оставляет поле ключа пустым, не отправляем сохранённый ключ
    // на новый хост: требуем ввести ключ заново.
    if (key.isEmpty && widget.existing != null) {
      final previousUrl = widget.existing!.normalizedBaseUrl;
      final nextUrl = profile.normalizedBaseUrl;
      if (previousUrl != nextUrl) {
        final storedKey = await widget.services.readKeyForProvider(id);
        if (storedKey != null && storedKey.isNotEmpty) {
          if (!mounted) return;
          setState(() => _error = l10n.t('providers.urlChangedKeyRequired'));
          return;
        }
      }
    }
    if (key.isNotEmpty) {
      setState(() {
        _saving = true;
        _error = null;
      });
      try {
        final merged = profile.withAliasOverrides(models);
        await widget.services.api.validateKey(key, provider: merged);
      } on ApiException catch (error) {
        final status = error.statusCode;
        if (status == 402 || status == 429) {
          final save = await _confirmUnverified(
            l10n.t('providers.saveUnverifiedBody'),
          );
          if (save) {
            await _persist(
              id,
              key: key,
              nextCustom: nextCustom,
              nextAliases: nextAliases,
            );
            return;
          }
        }
        if (!mounted) return;
        setState(() {
          _saving = false;
          _error = error.message;
        });
        return;
      } catch (error) {
        if (kDebugMode) {
          // Не пишем в лог текст ошибки/ответа провайдера: там могут быть
          // фрагменты запроса или ключа. Для отладки достаточно типа.
          debugPrint('Provider key validation failed: ${error.runtimeType}');
        }
        final save = await _confirmUnverified(
          l10n.t('onboarding.networkWarning'),
        );
        if (save) {
          await _persist(
            id,
            key: key,
            nextCustom: nextCustom,
            nextAliases: nextAliases,
          );
          return;
        }
        if (!mounted) return;
        setState(() {
          _saving = false;
          _error = friendlyError(
            error,
            fallback: l10n.t('onboarding.checkFailed'),
          );
        });
        return;
      }
    }
    await _persist(
      id,
      key: key,
      nextCustom: nextCustom,
      nextAliases: nextAliases,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(
        l10n.t(
          widget.existing == null
              ? 'providers.addTitle'
              : 'providers.editTitle',
        ),
      ),
      content: SizedBox(
        width: (MediaQuery.sizeOf(context).width - 72)
            .clamp(260.0, 440.0)
            .toDouble(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.t('providers.customWarning'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _label,
              decoration: InputDecoration(
                labelText: l10n.t('providers.label'),
                hintText: l10n.t('providers.labelHint'),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _baseUrl,
              autocorrect: false,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: l10n.t('providers.baseUrl'),
                hintText: l10n.t('providers.baseUrlHint'),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _apiKey,
              enabled: !_saving,
              obscureText: _obscureKey,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: l10n.t('providers.apiKey'),
                hintText: l10n.t('onboarding.keyHint'),
                helperText: widget.existing == null
                    ? l10n.t('providers.keyOptionalHint')
                    : l10n.t('providers.keyReplaceOptionalHint'),
                helperMaxLines: 2,
                prefixIcon: const Icon(Icons.key_outlined),
                suffixIcon: IconButton(
                  tooltip: l10n.t(
                    _obscureKey ? 'onboarding.showKey' : 'onboarding.hideKey',
                  ),
                  onPressed: () => setState(() => _obscureKey = !_obscureKey),
                  icon: Icon(
                    _obscureKey
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.t('providers.auth'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            // AlertDialog оборачивает содержимое в IntrinsicWidth, а
            // LayoutBuilder (внутри SettingsChoiceGroup) не умеет отдавать
            // intrinsic-размеры — из-за этого диалог не отрисовывался.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: Text(l10n.t('providers.authBearer')),
                  selected: _auth == ProviderAuth.bearer,
                  onSelected: (_) =>
                      setState(() => _auth = ProviderAuth.bearer),
                ),
                ChoiceChip(
                  label: Text(l10n.t('providers.authApiKey')),
                  selected: _auth == ProviderAuth.apiKeyHeader,
                  onSelected: (_) =>
                      setState(() => _auth = ProviderAuth.apiKeyHeader),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              l10n.t('providers.aliasesSection'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _flash,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.t('providers.flashAlias'),
                hintText: l10n.t('providers.aliasHint'),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _pro,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.t('providers.proAlias'),
                hintText: l10n.t('providers.aliasHint'),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.t('providers.capabilitiesSection'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _reasoningObject,
              onChanged: (value) => setState(() => _reasoningObject = value),
              title: Text(l10n.t('providers.capReasoningObjectSubtitle')),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _thinking,
              onChanged: (value) => setState(() => _thinking = value),
              title: Text(
                l10n.t('providers.capThinkingSubtitle', {
                  'type': 'enabled|disabled',
                }),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _reasoning,
              onChanged: (value) => setState(() => _reasoning = value),
              title: Text(l10n.t('providers.capReasoningSubtitle')),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _enableThinking,
              onChanged: (value) => setState(() => _enableThinking = value),
              title: Text(l10n.t('providers.capEnableThinkingSubtitle')),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _serverTools,
              onChanged: (value) => setState(() => _serverTools = value),
              title: Text(l10n.t('providers.capServerToolsSubtitle')),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _files,
              onChanged: (value) => setState(() {
                _files = value;
                if (value) _images = true;
              }),
              title: Text(l10n.t('providers.capFilesSubtitle')),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _images,
              onChanged: _files
                  ? null
                  : (value) => setState(() => _images = value),
              title: Text(l10n.t('providers.capImageSubtitle')),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _streamUsage,
              onChanged: (value) => setState(() => _streamUsage = value),
              title: Text(l10n.t('providers.capStreamUsage')),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _validateModels,
              onChanged: (value) => setState(() => _validateModels = value),
              title: Text(l10n.t('providers.validateModels')),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text(l10n.t('common.cancel')),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.t('common.save')),
        ),
      ],
    );
  }
}
