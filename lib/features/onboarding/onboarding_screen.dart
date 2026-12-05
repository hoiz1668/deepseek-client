import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_services.dart';
import '../../app/theme.dart';
import '../../core/api/api_exception.dart';
import '../../core/legal/legal_links.dart';
import '../../core/network/safe_link_launcher.dart';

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

  Future<void> _submit() async {
    final key = _controller.text.trim();
    if (key.isEmpty) {
      setState(() => _error = 'Вставьте API-ключ');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });

    final services = ref.read(appServicesProvider);
    try {
      await validateApiKey(key);
      await services.keyStore.write(key);
      services.hasKey.value = true;
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is ApiException
            ? error.message
            : 'Не удалось проверить ключ. Проверьте интернет и повторите.';
        _busy = false;
      });
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
  }

  Future<void> _openPrivacyPolicy() async {
    final opened = await openSafeExternalLink(privacyPolicyUrl);
    if (!mounted || opened) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Не удалось открыть ссылку')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        gradient: const LinearGradient(
                          colors: [Color(0xFF4D6BFE), Color(0xFF7A5CFF)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: const Icon(
                        Icons.auto_awesome,
                        color: Colors.white,
                        size: 36,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'DeepChat',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Неофициальный клиент DeepSeek на вашем API-ключе',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.darkMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Не связан с DeepSeek и не поддерживается компанией DeepSeek.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.darkMuted,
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
                      labelText: 'API-ключ',
                      hintText: 'sk-...',
                      prefixIcon: const Icon(Icons.key_outlined),
                      suffixIcon: IconButton(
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
                        color: const Color(0xFFFF6B6B),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      backgroundColor: AppColors.accent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Проверить и начать'),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Ключ хранится на устройстве в защищённом хранилище Android '
                    'и передаётся только в api.deepseek.com. Приложение '
                    'отправляет запросы напрямую в DeepSeek и не имеет '
                    'своего сервера.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.darkMuted,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Запросы расходуют баланс вашего аккаунта DeepSeek по его '
                    'тарифам. Ответы генерирует ИИ: они могут быть неточными, '
                    'проверяйте важную информацию.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.darkMuted,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: Text(
                      'Ключ можно создать на platform.deepseek.com',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _openPrivacyPolicy,
                    child: const Text('Политика конфиденциальности'),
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
