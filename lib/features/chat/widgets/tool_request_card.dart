import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/feedback/app_feedback.dart';
import '../../../core/models/models.dart';
import '../../../core/text/line_diff.dart';
import '../../../core/tools/client_tools.dart';
import '../../../core/workspace/workspace_service.dart';
import '../../../l10n/app_strings.dart';

/// Карточка запроса модели к клиентскому инструменту.
/// Показывает, что именно произойдёт, и требует подтверждения.
class ToolRequestCard extends StatelessWidget {
  const ToolRequestCard({
    super.key,
    required this.message,
    required this.onResolve,
    this.onShare,
    this.workspace,
    this.resolvingCallId,
    this.autonomousAgent = false,
    this.autonomousCodeRun = false,
    this.allowWorkspacePackages = false,
  });

  final ChatMessage message;
  final void Function(String text)? onShare;
  final WorkspaceService? workspace;
  final String? resolvingCallId;
  final bool autonomousAgent;
  final bool autonomousCodeRun;
  final bool allowWorkspacePackages;

  /// allow = true — разрешить, false — отклонить.
  final void Function(
    Map<String, dynamic> call,
    bool allow, {
    String? approvedContent,
  })
  onResolve;

  @override
  Widget build(BuildContext context) {
    final pending = message.pendingToolCalls;
    final call = pending.isNotEmpty ? pending.first : null;
    final callArgs = call == null
        ? const <String, dynamic>{}
        : _arguments(call);
    if (call != null && call['name'] == 'workspace_run' && workspace != null) {
      final path = callArgs['path'] as String? ?? '';
      return _ScriptRunGate(
        key: ValueKey('${call['id']}:$path'),
        workspace: workspace!,
        path: path,
        builder: (context, source, loaded) =>
            _buildCard(context, runSource: source, runSourceLoaded: loaded),
      );
    }
    return _buildCard(context);
  }

  Widget _buildCard(
    BuildContext context, {
    String? runSource,
    bool runSourceLoaded = true,
  }) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final pending = message.pendingToolCalls;
    final results = message.toolResults;
    if (pending.isEmpty && results.isEmpty) return const SizedBox.shrink();

    final call = pending.isNotEmpty ? pending.first : null;
    final resolving = call != null && resolvingCallId == call['id'];
    final callArgs = call == null
        ? const <String, dynamic>{}
        : _arguments(call);
    final autoApproved =
        call != null &&
        autonomousToolAllowed(
          call['name'] as String? ?? '',
          autonomousAgent: autonomousAgent,
          allowCodeRun: autonomousCodeRun,
          allowWorkspacePackages: allowWorkspacePackages,
          packageName: callArgs['name'] as String?,
          packageVersion: callArgs['version'] as String?,
        );
    final isRun = call?['name'] == 'workspace_run';
    final canApprove = !isRun || (runSourceLoaded && runSource != null);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.build_circle_outlined,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                call != null ? l10n.t('chat.toolRequest') : l10n.t('chat.tool'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (autoApproved) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer.withValues(
                      alpha: 0.5,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    l10n.t('chat.toolAutoApproved'),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (call != null) ...[
            const SizedBox(height: 8),
            Text(
              _title(call, l10n),
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14),
            ),
            if (_subtitle(call, l10n) != null) ...[
              const SizedBox(height: 4),
              Text(
                _subtitle(call, l10n)!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                  height: 1.4,
                ),
              ),
            ],
            if (call['name'] == 'workspace_write' && workspace != null) ...[
              const SizedBox(height: 8),
              _WorkspaceWritePreview(
                workspace: workspace!,
                path: _arguments(call)['path'] as String? ?? '',
                content: _arguments(call)['content'] as String? ?? '',
              ),
            ],
            if (call['name'] == 'workspace_run' && workspace != null) ...[
              const SizedBox(height: 8),
              _ScriptRunPreview(source: runSource, loaded: runSourceLoaded),
            ],
            if (call['name'] == 'save_file') ...[
              const SizedBox(height: 8),
              _SaveFilePreview(content: callArgs['content'] as String? ?? ''),
            ],
            const SizedBox(height: 6),
            if (resolving)
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    l10n.t('chat.toolRunning'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () {
                      AppFeedback.selection();
                      onResolve(call, false);
                    },
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: Text(l10n.t('common.decline')),
                  ),
                  const SizedBox(width: 4),
                  FilledButton(
                    onPressed: canApprove
                        ? () {
                            AppFeedback.medium();
                            onResolve(
                              call,
                              true,
                              approvedContent: isRun ? runSource : null,
                            );
                          }
                        : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      backgroundColor: theme.colorScheme.primary,
                    ),
                    child: Text(l10n.t('common.allow')),
                  ),
                ],
              ),
          ],
          if (_savedText(results) != null && onShare != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => onShare!(_savedText(results)!),
                icon: const Icon(Icons.ios_share, size: 15),
                label: Text(l10n.t('common.share')),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          for (final result in results)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    result['ok'] == true
                        ? Icons.check_circle_outline
                        : Icons.cancel_outlined,
                    size: 14,
                    color: result['ok'] == true
                        ? (theme.brightness == Brightness.dark
                              ? AppColors.success
                              : AppColors.successLight)
                        : theme.colorScheme.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _preview(result['content'] as String? ?? ''),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Текст сохранённого файла, если среди результатов есть save_file.
  String? _savedText(List<Map<String, dynamic>> results) {
    for (final result in results) {
      if (result['ok'] != true) continue;
      final call = message.functionCalls.firstWhere(
        (c) => c['id'] == result['id'],
        orElse: () => const {},
      );
      if (call['name'] == 'save_file') {
        final content = _arguments(call)['content'];
        if (content is String && content.isNotEmpty) return content;
      }
    }
    return null;
  }

  Map<String, dynamic> _arguments(Map<String, dynamic> call) {
    try {
      final decoded = jsonDecode(call['arguments'] as String? ?? '{}');
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {}
    return const {};
  }

  String _title(Map<String, dynamic> call, AppStrings l10n) {
    final name = call['name'] as String? ?? '';
    final args = _arguments(call);
    switch (name) {
      case 'get_current_time':
        return l10n.t('chat.toolTime');
      case 'calculate':
        return l10n.t('chat.toolCalculate', {
          'expression': args['expression'] ?? '',
        });
      case 'read_local_file':
        return l10n.t('chat.toolReadFile');
      case 'save_file':
        final content = (args['content'] as String? ?? '');
        final suffix = l10n.plural('chat.chars', content.length);
        return l10n.t('chat.toolSaveFile', {
          'name': args['filename'] ?? 'file.txt',
          'count': content.length,
          'chars': suffix,
        });
      case 'workspace_list':
        return l10n.t('chat.toolWorkspaceList');
      case 'workspace_read':
        return l10n.t('chat.toolWorkspaceRead', {'path': args['path'] ?? ''});
      case 'workspace_search':
        return l10n.t('chat.toolWorkspaceSearch', {
          'query': args['query'] ?? '',
        });
      case 'workspace_write':
        final content = args['content'] as String? ?? '';
        final suffix = l10n.plural('chat.chars', content.length);
        return l10n.t('chat.toolWorkspaceWrite', {
          'path': args['path'] ?? '',
          'count': content.length,
          'chars': suffix,
        });
      case 'workspace_run':
        return l10n.t('chat.toolWorkspaceRun', {'path': args['path'] ?? ''});
      case 'workspace_packages':
        return l10n.t('chat.toolWorkspacePackages');
      case 'workspace_install_package':
        return l10n.t('chat.toolWorkspaceInstallPackage', {
          'name': args['name'] ?? '',
        });
      case 'web_search':
        return l10n.t('chat.toolWebSearch', {'query': args['query'] ?? ''});
      case 'read_url':
        return l10n.t('chat.toolReadUrl', {'url': args['url'] ?? ''});
      default:
        return l10n.t('chat.toolUnknown');
    }
  }

  String? _subtitle(Map<String, dynamic> call, AppStrings l10n) {
    final name = call['name'] as String? ?? '';
    final args = _arguments(call);
    if (name == 'read_local_file') {
      final reason = (args['reason'] as String? ?? '').trim();
      final warning = l10n.t('chat.toolReadWarning');
      if (reason.isEmpty) {
        return l10n.t('chat.toolReasonEmpty', {'warning': warning});
      }
      // reason контролируется моделью и может содержать социальную
      // инженерию. Показываем его как цитату, а не как инструкцию.
      final shown = reason.length > 300
          ? '${reason.substring(0, 300)}…'
          : reason;
      return l10n.t('chat.toolReason', {'reason': shown, 'warning': warning});
    }
    if (name == 'save_file') {
      final content = args['content'] as String? ?? '';
      final preview = content.length > 240
          ? '${content.substring(0, 240)}…'
          : content;
      final suffix = l10n.plural('chat.chars', content.length);
      return l10n.t('chat.toolSaveBody', {
        'count': content.length,
        'chars': suffix,
        'preview': preview,
      });
    }
    if (name == 'workspace_write') {
      final content = args['content'] as String? ?? '';
      final preview = content.length > 240
          ? '${content.substring(0, 240)}…'
          : content;
      return l10n.t('chat.workspaceWriteBody', {'preview': preview});
    }
    if (name == 'workspace_install_package') {
      final packageName = (args['name'] as String? ?? '').trim();
      final version = (args['version'] as String? ?? '').trim();
      final label = version.isEmpty ? packageName : '$packageName==$version';
      return l10n.t('chat.workspaceInstallBody', {'package': label});
    }
    return null;
  }

  String _preview(String content) {
    final single = content.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (single.length <= 160) return single;
    return '${single.substring(0, 160)}…';
  }
}

/// Загружает исходник один раз для карточки подтверждения и передаёт тот же
/// снимок в выполнение (защита от подмены файла между preview и Allow).
class _ScriptRunGate extends StatefulWidget {
  const _ScriptRunGate({
    super.key,
    required this.workspace,
    required this.path,
    required this.builder,
  });

  final WorkspaceService workspace;
  final String path;
  final Widget Function(BuildContext context, String? source, bool loaded)
  builder;

  @override
  State<_ScriptRunGate> createState() => _ScriptRunGateState();
}

class _ScriptRunGateState extends State<_ScriptRunGate> {
  String? _source;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String? value;
    try {
      value = await widget.workspace.readText(widget.path);
    } catch (_) {
      value = null;
    }
    if (!mounted) return;
    setState(() {
      _source = value;
      _loaded = true;
    });
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _source, _loaded);
}

/// Показывает полный исходник файла (с прокруткой) перед разрешением
/// `workspace_run`: модель может предложить запуск, но пользователь должен
/// увидеть весь код, который выполнится.
class _ScriptRunPreview extends StatelessWidget {
  const _ScriptRunPreview({required this.source, required this.loaded});

  final String? source;
  final bool loaded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 260),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: !loaded
          ? const Padding(
              padding: EdgeInsets.all(10),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : _buildBody(theme, l10n),
    );
  }

  Widget _buildBody(ThemeData theme, AppStrings l10n) {
    final value = source;
    if (value == null) {
      return Padding(
        padding: const EdgeInsets.all(10),
        child: Text(
          l10n.t('chat.workspaceRunPreviewMissing'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      );
    }
    if (value.trim().isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(10),
        child: Text(
          l10n.t('chat.workspaceRunPreviewEmpty'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    final lines = value.split('\n');
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < lines.length; index++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              child: Text(
                '${(index + 1).toString().padLeft(3)} ${lines[index]}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  height: 1.3,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SaveFilePreview extends StatelessWidget {
  const _SaveFilePreview({required this.content});

  final String content;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 220),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: SingleChildScrollView(
        child: SelectableText(
          content,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFamily: 'monospace',
            fontSize: 12,
            height: 1.3,
          ),
        ),
      ),
    );
  }
}

class _WorkspaceWritePreview extends StatefulWidget {
  const _WorkspaceWritePreview({
    required this.workspace,
    required this.path,
    required this.content,
  });

  final WorkspaceService workspace;
  final String path;
  final String content;

  @override
  State<_WorkspaceWritePreview> createState() => _WorkspaceWritePreviewState();
}

class _WorkspaceWritePreviewState extends State<_WorkspaceWritePreview> {
  late final Future<String?> _existing = _readExisting();

  Future<String?> _readExisting() async {
    try {
      return await widget.workspace.readText(widget.path);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 240),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: FutureBuilder<String?>(
        future: _existing,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.all(10),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          final existing = snapshot.data;
          if (existing == null) {
            return _buildLines(theme, [
              DiffLine(DiffKind.added, l10n.t('chat.workspaceDiffNew')),
              for (final line in widget.content.split('\n'))
                DiffLine(DiffKind.added, line),
            ]);
          }
          if (existing == widget.content) {
            return Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                l10n.t('chat.workspaceDiffUnchanged'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            );
          }
          return _buildLines(theme, lineDiff(existing, widget.content));
        },
      ),
    );
  }

  Widget _buildLines(ThemeData theme, List<DiffLine> lines) {
    final added = theme.colorScheme.primary.withValues(alpha: 0.12);
    final removed = theme.colorScheme.error.withValues(alpha: 0.12);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final line in lines)
            Container(
              color: switch (line.kind) {
                DiffKind.added => added,
                DiffKind.removed => removed,
                DiffKind.context => null,
              },
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              child: Text(
                '${switch (line.kind) {
                  DiffKind.added => '+',
                  DiffKind.removed => '−',
                  DiffKind.context => ' ',
                }} ${line.text}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  height: 1.3,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
