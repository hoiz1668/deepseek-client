import 'package:flutter/material.dart';

import '../../../core/billing/billing.dart';
import '../../../core/models/model_names.dart';
import '../../../core/models/models.dart';
import '../../../core/storage/settings_controller.dart';
import '../../../l10n/app_strings.dart';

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
    final l10n = context.l10n;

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

    final models = messages
        .map((message) => message.usage?.model ?? '')
        .where((model) => model.isNotEmpty)
        .toSet();
    final modelLabel = models.length == 1
        ? modelDisplayName(models.first)
        : models.isEmpty
        ? modelDisplayName(conversation.model)
        : l10n.t('chat.multipleModels');

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          // На планшете нижняя панель не растягивается на всю ширину.
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.t('chat.usage'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.t('chat.usageAllBranches'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                _Row(label: l10n.t('common.model'), value: modelLabel),
                _Row(
                  label: l10n.t('chat.usageInput'),
                  value:
                      '${formatTokens(prompt)} ${l10n.plural('chat.tokens', prompt)}',
                ),
                if (cacheHit > 0)
                  _Row(
                    label: l10n.t('chat.usageCache'),
                    value:
                        '${formatTokens(cacheHit)} ${l10n.plural('chat.tokens', cacheHit)}',
                  ),
                _Row(
                  label: l10n.t('chat.usageOutput'),
                  value:
                      '${formatTokens(completion)} ${l10n.plural('chat.tokens', completion)}',
                ),
                _Row(
                  label: l10n.t('chat.usageTotal'),
                  value:
                      '${formatTokens(total)} ${l10n.plural('chat.tokens', total)}',
                ),
                const Divider(height: 24),
                _Row(
                  label: l10n.t('chat.usageCost'),
                  value: formatCost(
                    usd: cost,
                    code: settings.currency,
                    rates: settings.rates,
                  ),
                  emphasized: true,
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.t(
                    conversation.providerId == 'deepseek'
                        ? 'chat.usageDisclaimer'
                        : 'chat.usageDisclaimerProvider',
                    {'date': _formatPricingDate(kPricingVersion)},
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatPricingDate(String value) {
    final parts = value.split('-');
    if (parts.length != 3) return value;
    return '${parts[2]}.${parts[1]}.${parts[0]}';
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
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              style: style,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
