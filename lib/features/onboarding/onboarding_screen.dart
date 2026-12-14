import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_services.dart';
import '../../app/widgets/keyhole_logo.dart';
import '../../app/widgets/adaptive_layout.dart';
import '../../core/api/api_exception.dart';
import '../../core/legal/legal_links.dart';
import '../../core/network/safe_link_launcher.dart';
import '../../l10n/app_strings.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _controller = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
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

  Future<void> _saveKey(String key) async {
    final services = ref.read(appServicesProvider);
    await services.keyStore.write(key);
    services.hasKey.value = true;
    services.hasAnyKey.value = true;
  }

  Future<void> _submit() async {
    if (_busy) return;
    final l10n = context.l10n;
    final key = _controller.text.trim();
    if (key.isEmpty) {
      setState(() => _error = l10n.t('onboarding.insertKey'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await validateApiKey(key);
      await _saveKey(key);
    } on ApiException catch (error) {
      final status = error.statusCode;
      if (status == 402 || status == 429) {
        final warning = status == 402
            ? l10n.t('onboarding.balanceWarning')
            : l10n.t('onboarding.rateLimitWarning');
        if (!mounted) return;
        final save = await _confirmSaveUnverified(warning);
        if (save) {
          await _saveKey(key);
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _busy = false;
      });
      return;
    } catch (error) {
      if (_isNetworkError(error)) {
        if (!mounted) return;
        final save = await _confirmSaveUnverified(
          l10n.t('onboarding.networkWarning'),
        );
        if (save) {
          await _saveKey(key);
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _error = l10n.t('onboarding.checkFailed');
        _busy = false;
      });
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
  }

  Future<void> _skip() async {
    if (_busy) return;
    final services = ref.read(appServicesProvider);
    await services.settings.setOnboardingSkipped(true);
  }

  Future<void> _openLink(String url) async {
    final opened = await openSafeExternalLink(url);
    if (!mounted || opened) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.l10n.t('common.linkError'))));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final expanded = AppBreakpoints.isExpanded(MediaQuery.sizeOf(context));
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: expanded ? 48 : 24,
              vertical: 24,
            ),
            child: ConstrainedBox(
              // Форма ввода остаётся компактной и на планшете: растянутое
              // на 1000 px поле ключа читается и заполняется хуже.
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: const KeyholeLogo(size: 76)),
                  const SizedBox(height: 24),
                  Text(
                    'Ownkey Chat',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.t('onboarding.subtitle'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.t('onboarding.disclaimer'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 32),
                  TextField(
                    controller: _controller,
                    obscureText: _obscure,
                    autocorrect: false,
                    enableSuggestions: false,
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: l10n.t('onboarding.apiKey'),
                      hintText: l10n.t('onboarding.keyHint'),
                      prefixIcon: const Icon(Icons.key_outlined),
                      suffixIcon: IconButton(
                        tooltip: context.l10n.t(
                          _obscure
                              ? 'onboarding.showKey'
                              : 'onboarding.hideKey',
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
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      backgroundColor: theme.colorScheme.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: _busy
                        ? Semantics(
                            label: l10n.t('onboarding.checking'),
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: theme.colorScheme.onPrimary,
                              ),
                            ),
                          )
                        : Text(l10n.t('onboarding.validateStart')),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: _busy ? null : _skip,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(l10n.t('onboarding.skip')),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    l10n.t('onboarding.skipHint'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    l10n.t('onboarding.keyStorage'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.t('onboarding.cost'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton(
                      onPressed: () =>
                          _openLink('https://platform.deepseek.com/api_keys'),
                      child: Text(
                        l10n.t('onboarding.createKey'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: theme.colorScheme.primary),
                      ),
                    ),
                  ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 4,
                    children: [
                      TextButton(
                        onPressed: () => _openLink(privacyPolicyUrl),
                        child: Text(l10n.t('onboarding.privacy')),
                      ),
                      TextButton(
                        onPressed: () => _openLink(termsUrl),
                        child: Text(l10n.t('onboarding.terms')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
