import 'package:flutter/material.dart';

import '../../../core/network/safe_link_launcher.dart';
import '../../../app/widgets/rotation_instant.dart';
import '../../../l10n/app_strings.dart';

/// Панель шагов веб-поиска и чтения ссылок.
/// Показывает, что модель искала, какие страницы открыла и что нашла.
class ToolCallsPanel extends StatefulWidget {
  const ToolCallsPanel({super.key, required this.calls, this.live = false});

  final List<Map<String, dynamic>> calls;
  final bool live;

  @override
  State<ToolCallsPanel> createState() => _ToolCallsPanelState();
}

class _ToolCallsPanelState extends State<ToolCallsPanel>
    with SkipLayoutAnimationOnRotation {
  bool? _manualExpanded;

  bool get _expanded =>
      _manualExpanded ?? (widget.live || widget.calls.length == 1);

  @override
  void didUpdateWidget(covariant ToolCallsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.live && !widget.live) _manualExpanded = null;
  }

  int get _sourceCount {
    var count = 0;
    for (final call in widget.calls) {
      final sources = call['sources'];
      if (sources is List) count += sources.length;
    }
    return count;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final muted = theme.colorScheme.onSurfaceVariant;

    final sourcesWord = l10n.plural('chat.source', _sourceCount);
    final label = _sourceCount == 0
        ? l10n.t('chat.toolPanel')
        : l10n.t('chat.toolSources', {
            'count': _sourceCount,
            'sources': sourcesWord,
          });

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor),
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.35,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _manualExpanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(Icons.travel_explore, size: 17, color: muted),
                    const SizedBox(width: 8),
                    Text(
                      label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const Spacer(),
                    if (widget.live)
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 1.5),
                      )
                    else
                      Icon(
                        _expanded ? Icons.expand_less : Icons.expand_more,
                        size: 18,
                        color: muted,
                      ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: skipLayoutAnimationOnRotation
                ? Duration.zero
                : const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final call in widget.calls) _CallTile(call: call),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _CallTile extends StatefulWidget {
  const _CallTile({required this.call});

  final Map<String, dynamic> call;

  @override
  State<_CallTile> createState() => _CallTileState();
}

class _CallTileState extends State<_CallTile> {
  static const int _collapsedSources = 4;

  bool _showAll = false;

  Map<String, dynamic> get _call => widget.call;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final muted = theme.colorScheme.onSurfaceVariant;

    final action = _call['action'];
    final actionMap = action is Map<String, dynamic> ? action : const {};
    final type = actionMap['type'] as String? ?? '';
    final status = _call['status'] as String? ?? 'completed';
    final failed = status == 'failed';

    final (icon, title) = switch (type) {
      'search' => (Icons.search, _queries(actionMap['queries'], l10n)),
      'open_page' => (Icons.public, _host(actionMap['url'] as String?)),
      'find_in_page' => (
        Icons.find_in_page_outlined,
        l10n.t('chat.toolFind', {'pattern': actionMap['pattern'] ?? ''}),
      ),
      'read_link' => (Icons.link, _host(actionMap['url'] as String?)),
      _ => (Icons.travel_explore, l10n.t('chat.toolStep')),
    };

    final page = _call['page'];
    final pageTitle = page is Map ? page['title'] as String? : null;
    final pageUrl = page is Map ? page['url'] as String? : null;

    final rawSources = _call['sources'];
    final sources = rawSources is List
        ? rawSources.whereType<Map<String, dynamic>>().toList()
        : const <Map<String, dynamic>>[];
    final visibleSources = _showAll ? sources : sources.take(_collapsedSources);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                failed ? Icons.error_outline : icon,
                size: 14,
                color: failed ? theme.colorScheme.error : muted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  failed ? l10n.t('chat.toolFailed', {'title': title}) : title,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: muted,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          if (pageTitle != null && pageTitle.isNotEmpty)
            _SourceRow(
              title: pageTitle,
              subtitle: pageUrl == null ? null : _host(pageUrl),
              url: pageUrl,
            ),
          for (final source in visibleSources)
            _SourceRow(
              title: (source['title'] as String? ?? '').trim(),
              subtitle:
                  (source['site_name'] as String?) ??
                  _host(source['url'] as String?),
              url: source['url'] as String?,
            ),
          if (sources.length > _collapsedSources)
            Padding(
              padding: const EdgeInsets.only(left: 20, top: 2),
              child: TextButton(
                onPressed: () => setState(() => _showAll = !_showAll),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(fontSize: 12),
                ),
                child: Text(
                  _showAll
                      ? l10n.t('common.collapse')
                      : l10n.t('common.showAll', {'count': sources.length}),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _queries(Object? raw, AppStrings l10n) {
    if (raw is List && raw.isNotEmpty) {
      return raw.take(6).map((q) => '«$q»').join(', ');
    }
    return l10n.t('chat.toolSearch');
  }

  String _host(String? url) {
    if (url == null || url.isEmpty) return '';
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    return uri.host.replaceFirst('www.', '');
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.title, this.subtitle, this.url});

  final String title;
  final String? subtitle;
  final String? url;

  @override
  Widget build(BuildContext context) {
    if (title.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return InkWell(
      onTap: url == null
          ? null
          : () async {
              final opened = await openSafeExternalLink(url!);
              if (!opened && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(context.l10n.t('common.linkUnavailable')),
                  ),
                );
              }
            },
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 5, 4, 5),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.5,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.open_in_new,
              size: 12,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
            ),
          ],
        ),
      ),
    );
  }
}
