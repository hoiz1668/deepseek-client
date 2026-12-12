import 'package:flutter/material.dart';

import '../../core/billing/billing.dart';
import '../../core/db/chat_repository.dart';
import '../../core/models/model_names.dart';
import '../../core/storage/settings_controller.dart';
import '../../l10n/app_strings.dart';

/// Нижняя панель с общим расходом токенов и денег по всем чатам.
class StatsSheet extends StatefulWidget {
  const StatsSheet({
    super.key,
    required this.repository,
    required this.settings,
  });

  final ChatRepository repository;
  final SettingsController settings;

  @override
  State<StatsSheet> createState() => _StatsSheetState();
}

class _StatsSheetState extends State<StatsSheet> {
  late Future<GlobalUsage> _future = widget.repository.globalUsage();

  void _reload() {
    setState(() => _future = widget.repository.globalUsage());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: FutureBuilder<GlobalUsage>(
              future: _future,
              builder: (context, snapshot) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.t('stats.title'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.t('stats.subtitle'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (snapshot.connectionState != ConnectionState.done)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    else if (snapshot.hasError)
                      _ErrorBlock(onRetry: _reload)
                    else if (snapshot.data != null)
                      _buildUsage(context, snapshot.data!),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUsage(BuildContext context, GlobalUsage usage) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final total = usage.total;
    if (usage.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Text(
          l10n.t('stats.empty'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    final models = usage.byModel.entries.toList()
      ..sort((a, b) => b.value.costUsd.compareTo(a.value.costUsd));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Row(
          label: l10n.t('stats.chats'),
          value: formatTokens(usage.chats),
        ),
        _Row(
          label: l10n.t('stats.responses'),
          value: formatTokens(total.responses),
        ),
        _Row(
          label: l10n.t('chat.usageInput'),
          value:
              '${formatTokens(total.promptTokens)} ${l10n.plural('chat.tokens', total.promptTokens)}',
        ),
        if (total.cacheHitTokens > 0)
          _Row(
            label: l10n.t('chat.usageCache'),
            value:
                '${formatTokens(total.cacheHitTokens)} ${l10n.plural('chat.tokens', total.cacheHitTokens)}',
          ),
        _Row(
          label: l10n.t('chat.usageOutput'),
          value:
              '${formatTokens(total.completionTokens)} ${l10n.plural('chat.tokens', total.completionTokens)}',
        ),
        _Row(
          label: l10n.t('chat.usageTotal'),
          value:
              '${formatTokens(total.tokens)} ${l10n.plural('chat.tokens', total.tokens)}',
        ),
        const Divider(height: 24),
        _Row(
          label: l10n.t('chat.usageCost'),
          value: formatCost(
            usd: total.costUsd,
            code: widget.settings.currency,
            rates: widget.settings.rates,
          ),
          emphasized: true,
        ),
        if (models.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            l10n.t('stats.byModel'),
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          for (final entry in models)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      modelDisplayName(entry.key),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      '${formatTokens(entry.value.tokens)} '
                      '${l10n.plural('chat.tokens', entry.value.tokens)} · '
                      '${formatCost(usd: entry.value.costUsd, code: widget.settings.currency, rates: widget.settings.rates)}',
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
        const SizedBox(height: 12),
        Text(
          l10n.t('chat.usageDisclaimer', {
            'date': _formatPricingDate(kPricingVersion),
          }),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
      ],
    );
  }

  String _formatPricingDate(String value) {
    final parts = value.split('-');
    if (parts.length != 3) return value;
    return '${parts[2]}.${parts[1]}.${parts[0]}';
  }
}

class _ErrorBlock extends StatelessWidget {
  const _ErrorBlock({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l10n.t('stats.loadFailed'),
              style: theme.textTheme.bodyMedium,
            ),
          ),
          TextButton(
            onPressed: onRetry,
            child: Text(l10n.t('common.retry')),
          ),
        ],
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
