import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/chat_provider.dart';
import '../../core/api/provider_registry.dart';
import '../../core/feedback/app_feedback.dart';
import '../../core/text/input_text.dart';
import '../../l10n/app_strings.dart';

/// Общий диалог добавления/замены API-ключа.
///
/// Возвращает `true`, если ключ сохранён. Используется в настройках, в чате
/// (когда ключа ещё нет) и в шторке со списком чатов.
Future<bool> showKeySetupDialog(
  BuildContext context,
  AppServices services, {
  String? title,
  String? providerId,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => KeySetupDialog(
      services: services,
      title: title,
      providerId: providerId,
    ),
  );
  return saved == true;
}

class KeySetupDialog extends StatefulWidget {
  const KeySetupDialog({
    super.key,
    required this.services,
    this.title,
    this.providerId,
  });

  final AppServices services;
  final String? title;

  /// Для какого провайдера вводится ключ. По умолчанию — провайдер из
  /// настроек (для новых чатов).
  final String? providerId;

  @override
  State<KeySetupDialog> createState() => _KeySetupDialogState();
}

class _KeySetupDialogState extends State<KeySetupDialog> {
  final _controller = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _isNetworkError(Object error) =>
      error is SocketException ||
      error is TimeoutException ||
      error is HandshakeException ||
      error is TlsException ||
      error is HttpException;

  Future<bool> _confirmSaveUnverified(String message) async {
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

  ChatProvider? _resolveProvider() {
    final services = widget.services;
    final id = widget.providerId ?? services.settings.providerId;
    final found = ProviderRegistry.fromSettings(services.settings.settings)
        .byId(id);
    if (found != null) return found;
    if (id == ProviderRegistry.officialId) return ProviderRegistry.deepSeek;
    return null;
  }

  Future<void> _saveKey(String key) async {
    final services = widget.services;
    final provider = _resolveProvider();
    if (provider == null) return;
    await services.keyStore.writeProvider(provider.id, key);
    final isCurrent = provider.id == services.settings.providerId;
    if (isCurrent) {
      await services.settings.setOnboardingSkipped(false);
    }
    await services.refreshHasKey();
    if (isCurrent) {
      services.apiStatus.updateProviderKey(provider, key);
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    final l10n = context.l10n;
    final provider = _resolveProvider();
    if (provider == null) {
      setState(() => _error = l10n.t('chat.providerMissing'));
      return;
    }
    final key = _controller.text.trim();
    if (isBlankText(key)) {
      setState(() => _error = l10n.t('onboarding.insertKey'));
      return;
    }
    if (!isValidProviderApiKey(key)) {
      setState(() => _error = l10n.t('providers.keyInvalid'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await widget.services.api.validateKey(key, provider: provider);
      await _saveKey(key);
      AppFeedback.success();
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(l10n.t('settings.keySaved'))));
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      final status = error.statusCode;
      if (status == 402 || status == 429) {
        final warning = status == 402
            ? l10n.t('onboarding.balanceWarning')
            : l10n.t('onboarding.rateLimitWarning');
        final save = await _confirmSaveUnverified(warning);
        if (save && mounted) {
          await _saveKey(key);
          if (!mounted) return;
          ScaffoldMessenger.maybeOf(
            context,
          )?.showSnackBar(SnackBar(content: Text(l10n.t('settings.keySaved'))));
          Navigator.of(context).pop(true);
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    } catch (error) {
      if (_isNetworkError(error)) {
        final save = await _confirmSaveUnverified(
          l10n.t('onboarding.networkWarning'),
        );
        if (save && mounted) {
          await _saveKey(key);
          if (!mounted) return;
          ScaffoldMessenger.maybeOf(
            context,
          )?.showSnackBar(SnackBar(content: Text(l10n.t('settings.keySaved'))));
          Navigator.of(context).pop(true);
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.t('onboarding.checkFailed');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = _resolveProvider();
    // title от вызывающего кода уже локализован; повторно искать его
    // в таблице строк нельзя — иначе assertion на отсутствующий ключ.
    return AlertDialog(
      title: Text(widget.title ?? l10n.t('settings.newKeyTitle')),
      content: SizedBox(
        width: (MediaQuery.sizeOf(context).width - 72)
            .clamp(240.0, 420.0)
            .toDouble(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              enabled: !_busy,
              obscureText: _obscure,
              autocorrect: false,
              enableSuggestions: false,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: l10n.t('onboarding.keyHint'),
                prefixIcon: const Icon(Icons.key_outlined),
                suffixIcon: IconButton(
                  tooltip: l10n.t(
                    _obscure ? 'onboarding.showKey' : 'onboarding.hideKey',
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            if (provider != null &&
                provider.id != ProviderRegistry.officialId) ...[
              const SizedBox(height: 10),
              Text(
                l10n.t('providers.keySentWarning', {
                  'url': provider.normalizedBaseUrl,
                }),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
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
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.t('common.cancel')),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.t('settings.saveKeyAction')),
        ),
      ],
    );
  }
}
