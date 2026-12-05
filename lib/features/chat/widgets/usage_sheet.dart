import 'package:flutter/material.dart';

import '../../../core/billing/billing.dart';
import '../../../core/models/model_names.dart';
import '../../../core/models/models.dart';
import '../../../core/storage/settings_controller.dart';
import '../../../core/text/plural.dart';

/// Нижняя панель с расходом токенов и стоимостью текущего чата.
class UsageSheet extends StatelessWidget {
  const UsageSheet({
    super.key,
    required this.conversation,
    required this.messages,
    required this.settings,
  });

  final Conversation conversation;
  final List<ChatMessage> messages;
  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    var prompt = 0;
    var completion = 0;
    var total = 0;
    var cost = 0.0;
    var cacheHit = 0;

    for (final message in messages) {
      final usage = message.usage;
      if (usage == null) continue;
      prompt += usage.promptTokens;
      completion += usage.completionTokens;
      total += usage.totalTokens;
      cost += usage.costUsd;
      cacheHit += usage.cacheHitTokens;
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Расход по чату',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            _Row(label: 'Модель', value: modelDisplayName(conversation.model)),
            _Row(
              label: 'Вход',
              value:
                  '${formatTokens(prompt)} ${pluralRu(prompt, 'токен', 'токена', 'токенов')}',
            ),
            if (cacheHit > 0)
              _Row(
                label: 'из кэша',
                value:
                    '${formatTokens(cacheHit)} ${pluralRu(cacheHit, 'токен', 'токена', 'токенов')}',
              ),
            _Row(
              label: 'Выход',
              value:
                  '${formatTokens(completion)} ${pluralRu(completion, 'токен', 'токена', 'токенов')}',
            ),
            _Row(
              label: 'Всего',
              value:
                  '${formatTokens(total)} ${pluralRu(total, 'токен', 'токена', 'токенов')}',
            ),
            const Divider(height: 24),
            _Row(
              label: 'Стоимость',
              value: formatCost(
                usd: cost,
                code: settings.currency,
                rates: settings.rates,
              ),
              emphasized: true,
            ),
            const SizedBox(height: 12),
            Text(
              'Учтены все ответы диалога, включая перегенерированные. '
              'Оценка по тарифам DeepSeek от $kPricingVersion с учётом '
              'пиковых часов; это не официальный счёт DeepSeek. '
              'Курс валют обновляется автоматически.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = emphasized
        ? theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)
        : theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}
