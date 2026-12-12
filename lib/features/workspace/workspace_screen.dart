import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_services.dart';
import '../../app/widgets/adaptive_layout.dart';
import '../../app/widgets/app_bottom_sheet.dart';
import '../../core/feedback/app_feedback.dart';
import '../../core/workspace/run_history.dart';
import '../../core/workspace/script_runner.dart';
import '../../core/workspace/workspace_service.dart';
import '../../l10n/app_strings.dart';

/// Локальная рабочая область Ownkey: файлы проекта и простой редактор.
class WorkspaceScreen extends ConsumerStatefulWidget {
  const WorkspaceScreen({super.key});

  @override
  ConsumerState<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends ConsumerState<WorkspaceScreen> {
  late final WorkspaceService _workspace;
  late Future<List<WorkspaceEntry>> _entries;

  @override
  void initState() {
    super.initState();
    _workspace = ref.read(appServicesProvider).workspace;
    _entries = _workspace.list();
  }

  void _reload() {
    setState(() => _entries = _workspace.list());
  }

  Future<void> _createFile() async {
    final l10n = context.l10n;
    final name = await _askName(
      title: l10n.t('workspace.newFile'),
      hint: l10n.t('workspace.nameHint'),
      initial: 'main.js',
    );
    if (name == null || !mounted) return;
    try {
      await _workspace.writeText(name, '');
      if (!mounted) return;
      _reload();
      await _openFile(name);
    } on WorkspaceException catch (error) {
      _showError(error.message);
    } catch (_) {
      _showError(l10n.t('workspace.operationFailed'));
    }
  }

  Future<void> _openFile(String path) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            WorkspaceEditorScreen(workspace: _workspace, path: path),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openConsole() => _showRunConsole(context);

  Future<void> _rename(WorkspaceEntry entry) async {
    final l10n = context.l10n;
    final name = await _askName(
      title: l10n.t('workspace.rename'),
      hint: l10n.t('workspace.nameHint'),
      initial: entry.path,
    );
    if (name == null || name == entry.path || !mounted) return;
    try {
      await _workspace.rename(entry.path, name);
      if (mounted) _reload();
    } on WorkspaceException catch (error) {
      _showError(error.message);
    } catch (_) {
      _showError(l10n.t('workspace.operationFailed'));
    }
  }

  Future<void> _delete(WorkspaceEntry entry) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.t('workspace.deleteTitle')),
        content: Text(l10n.t('workspace.deleteBody', {'name': entry.path})),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.t('common.cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.t('common.delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _workspace.delete(entry.path);
      if (mounted) {
        AppFeedback.medium();
        _reload();
      }
    } on WorkspaceException catch (error) {
      _showError(error.message);
    } catch (_) {
      _showError(l10n.t('workspace.operationFailed'));
    }
  }

  Future<String?> _askName({
    required String title,
    required String hint,
    String initial = '',
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (value) {
            if (value.trim().isNotEmpty) Navigator.pop(context, value.trim());
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.t('common.cancel')),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => FilledButton(
              onPressed: value.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, value.text.trim()),
              child: Text(context.l10n.t('common.save')),
            ),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('workspace.title')),
        actions: [
          IconButton(
            tooltip: l10n.t('workspace.console'),
            onPressed: _openConsole,
            icon: AnimatedBuilder(
              animation: RunHistory.instance,
              builder: (context, _) {
                final count = RunHistory.instance.records.length;
                return Badge(
                  isLabelVisible: count > 0,
                  label: Text('$count'),
                  child: const Icon(Icons.terminal),
                );
              },
            ),
          ),
          IconButton(
            tooltip: l10n.t('common.refresh'),
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createFile,
        icon: const Icon(Icons.note_add_outlined),
        label: Text(l10n.t('workspace.newFile')),
      ),
      body: SafeArea(
        child: ReadableWidth(
          maxWidth: 820,
          child: FutureBuilder<List<WorkspaceEntry>>(
            future: _entries,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              }
              if (snapshot.hasError) {
                return _WorkspaceMessage(
                  icon: Icons.error_outline,
                  title: l10n.t('workspace.loadFailed'),
                  action: TextButton(
                    onPressed: _reload,
                    child: Text(l10n.t('common.retry')),
                  ),
                );
              }
              final entries = snapshot.data ?? const <WorkspaceEntry>[];
              if (entries.isEmpty) {
                return _WorkspaceMessage(
                  icon: Icons.code_off,
                  title: l10n.t('workspace.empty'),
                  subtitle: l10n.t('workspace.emptyHint'),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                itemCount: entries.length + 1,
                separatorBuilder: (_, _) => const SizedBox(height: 2),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
                      child: Text(
                        l10n.t('workspace.localHint'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    );
                  }
                  final entry = entries[index - 1];
                  return _FileTile(
                    entry: entry,
                    onOpen: () => _openFile(entry.path),
                    onRename: () => _rename(entry),
                    onDelete: () => _delete(entry),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FileTile extends StatelessWidget {
  const _FileTile({
    required this.entry,
    required this.onOpen,
    required this.onRename,
    required this.onDelete,
  });

  final WorkspaceEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final extension = entry.path.contains('.')
        ? entry.path.split('.').last.toLowerCase()
        : '';
    final icon = switch (extension) {
      'md' => Icons.description_outlined,
      'json' || 'yaml' || 'yml' => Icons.data_object,
      'html' || 'css' => Icons.web_outlined,
      _ => Icons.code,
    };
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Icon(icon),
      title: Text(
        entry.path,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium,
      ),
      subtitle: Text(
        '${_formatSize(entry.size)} · ${_formatDate(entry.modifiedAt)}',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      onTap: onOpen,
      trailing: PopupMenuButton<String>(
        tooltip: l10n.t('chats.actions'),
        onSelected: (value) {
          if (value == 'rename') onRename();
          if (value == 'delete') onDelete();
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: 'rename',
            child: ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(l10n.t('workspace.rename')),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          PopupMenuItem(
            value: 'delete',
            child: ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(l10n.t('workspace.delete')),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
    );
  }

  static String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes Б';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} КБ';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} МБ';
  }

  static String _formatDate(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    final local = value.toLocal();
    return '${two(local.day)}.${two(local.month)}.${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}

class _WorkspaceMessage extends StatelessWidget {
  const _WorkspaceMessage({
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 12), action!],
          ],
        ),
      ),
    );
  }
}

/// Полноэкранный текстовый редактор файла рабочей области.
class WorkspaceEditorScreen extends StatefulWidget {
  const WorkspaceEditorScreen({
    super.key,
    required this.workspace,
    required this.path,
  });

  final WorkspaceService workspace;
  final String path;

  @override
  State<WorkspaceEditorScreen> createState() => _WorkspaceEditorScreenState();
}

class _WorkspaceEditorScreenState extends State<WorkspaceEditorScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  bool _running = false;

  bool get _canRun => ScriptLanguage.fromPath(widget.path) != null;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final text = await widget.workspace.readText(widget.path);
      if (!mounted) return;
      _controller.text = text;
      setState(() => _loading = false);
    } on WorkspaceException catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError(error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError(context.l10n.t('workspace.loadFailed'));
    }
  }

  void _onChanged() {
    final dirty = !_loading;
    if (dirty != _dirty) setState(() => _dirty = dirty);
  }

  Future<bool> _save() async {
    if (_saving) return false;
    setState(() => _saving = true);
    try {
      await widget.workspace.writeText(widget.path, _controller.text);
      if (!mounted) return false;
      setState(() {
        _saving = false;
        _dirty = false;
      });
      AppFeedback.success();
      return true;
    } on WorkspaceException catch (error) {
      if (mounted) setState(() => _saving = false);
      _showError(error.message);
    } catch (_) {
      if (mounted) setState(() => _saving = false);
      _showError(context.l10n.t('workspace.saveFailed'));
    }
    return false;
  }

  Future<void> _run() async {
    if (_running || _loading) return;
    if (_dirty) {
      final saved = await _save();
      if (!saved || !mounted) return;
    }
    final language = ScriptLanguage.fromPath(widget.path);
    if (language == null) {
      _showError(
        context.l10n.t('workspace.runUnsupported', {
          'extensions': ScriptRunnerRegistry.supportedExtensions,
        }),
      );
      return;
    }
    setState(() => _running = true);
    try {
      final root = await widget.workspace.root();
      final result = await ScriptRunnerRegistry.run(
        _controller.text,
        path: widget.path,
        workingDirectory: root.path,
        timeout: const Duration(seconds: 10),
      );
      RunHistory.instance.record(
        path: widget.path,
        source: RunSource.editor,
        language: language.label,
        ok: result.ok,
        timedOut: result.timedOut,
        duration: result.duration,
        logs: result.logs,
        error: result.error,
      );
      if (!mounted) return;
      setState(() => _running = false);
      await showAppBottomSheet<void>(
        context: context,
        builder: (context) => _RunOutputSheet(result: result),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _running = false);
      _showError(error.toString());
    }
  }

  Future<void> _close() async {
    if (_saving) return;
    if (_dirty) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.l10n.t('workspace.unsavedTitle')),
          content: Text(context.l10n.t('workspace.unsavedBody')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.l10n.t('common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.l10n.t('workspace.discard')),
            ),
          ],
        ),
      );
      if (leave != true || !mounted) return;
    }
    Navigator.of(context).pop();
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: l10n.t('common.close'),
            onPressed: _close,
            icon: const Icon(Icons.close),
          ),
          title: Text(
            widget.path,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              tooltip: l10n.t('workspace.console'),
              onPressed: () => _showRunConsole(context),
              icon: AnimatedBuilder(
                animation: RunHistory.instance,
                builder: (context, _) {
                  final count = RunHistory.instance.records.length;
                  return Badge(
                    isLabelVisible: count > 0,
                    label: Text('$count'),
                    child: const Icon(Icons.terminal),
                  );
                },
              ),
            ),
            if (_canRun)
              IconButton(
                tooltip: _running
                    ? l10n.t('workspace.running')
                    : l10n.t('workspace.run'),
                onPressed: _running || _loading ? null : _run,
                icon: _running
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow_rounded),
              ),
            if (_dirty)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Center(
                  child: Text(
                    l10n.t('workspace.unsaved'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            IconButton(
              tooltip: l10n.t('common.save'),
              onPressed: _saving || _loading ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
            ),
          ],
        ),
        body: SafeArea(
          child: ReadableWidth(
            maxWidth: 980,
            child: _loading
                ? const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    child: TextField(
                      controller: _controller,
                      focusNode: _focus,
                      expands: true,
                      maxLines: null,
                      minLines: null,
                      textAlignVertical: TextAlignVertical.top,
                      keyboardType: TextInputType.multiline,
                      autocorrect: false,
                      enableSuggestions: false,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFamily: 'monospace',
                        fontSize: 14,
                        height: 1.45,
                      ),
                      decoration: InputDecoration(
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.all(14),
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.deny(RegExp('\u0000')),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _RunOutputSheet extends StatelessWidget {
  const _RunOutputSheet({required this.result});

  final ScriptRunResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final logs = result.logs.isEmpty
        ? l10n.t('workspace.runNoOutput')
        : result.logs.join('\n');
    final error = result.error;
    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    result.ok
                        ? Icons.check_circle_outline
                        : Icons.error_outline,
                    size: 20,
                    color: result.ok
                        ? theme.colorScheme.primary
                        : theme.colorScheme.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${l10n.t('workspace.runResult')} · '
                      '${result.language.label}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    l10n.t('workspace.runDuration', {
                      'ms': result.duration.inMilliseconds,
                    }),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (error != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer.withValues(
                      alpha: 0.5,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    error,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      color: theme.colorScheme.onErrorContainer,
                      height: 1.4,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 320),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.4,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    logs,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      height: 1.4,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.t('common.close')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _showRunConsole(BuildContext context) async {
  await showAppBottomSheet<void>(
    context: context,
    builder: (_) => const _RunConsoleSheet(),
  );
}

String _formatRunTime(DateTime value) {
  String two(int number) => number.toString().padLeft(2, '0');
  final local = value.toLocal();
  return '${two(local.day)}.${two(local.month)} ${two(local.hour)}:'
      '${two(local.minute)}';
}

/// Панель истории запусков JavaScript: ручных и агентных.
class _RunConsoleSheet extends StatelessWidget {
  const _RunConsoleSheet();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: AnimatedBuilder(
            animation: RunHistory.instance,
            builder: (context, _) {
              final records = RunHistory.instance.records;
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.terminal, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.t('workspace.console'),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (records.isNotEmpty)
                          TextButton.icon(
                            onPressed: () {
                              RunHistory.instance.clear();
                              AppFeedback.selection();
                            },
                            icon: const Icon(Icons.delete_sweep_outlined),
                            label: Text(l10n.t('workspace.consoleClear')),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: records.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.terminal,
                                      size: 42,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      l10n.t('workspace.consoleEmpty'),
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      l10n.t('workspace.consoleEmptyHint'),
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                            height: 1.4,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView.separated(
                              itemCount: records.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) =>
                                  _RunRecordTile(record: records[index]),
                            ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _RunRecordTile extends StatelessWidget {
  const _RunRecordTile({required this.record});

  final RunRecord record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final status = record.timedOut
        ? l10n.t('workspace.consoleTimedOut')
        : record.ok
        ? l10n.t('workspace.consoleOk')
        : l10n.t('workspace.consoleFailed');
    final source = record.source == RunSource.agent
        ? l10n.t('workspace.consoleSourceAgent')
        : l10n.t('workspace.consoleSourceEditor');
    final color = record.ok
        ? theme.colorScheme.primary
        : theme.colorScheme.error;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(
        record.ok ? Icons.check_circle_outline : Icons.error_outline,
        color: color,
      ),
      title: Text(
        record.path,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
      ),
      subtitle: Text(
        '$status · $source · ${record.language} · '
        '${l10n.t('workspace.runDuration', {'ms': record.duration.inMilliseconds})}\n'
        '${_formatRunTime(record.at)} · '
        '${l10n.t('workspace.consoleLogs', {'count': record.logs.length})}',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.35,
        ),
      ),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right, size: 20),
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => _RunRecordDialog(record: record),
      ),
    );
  }
}

class _RunRecordDialog extends StatelessWidget {
  const _RunRecordDialog({required this.record});

  final RunRecord record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final status = record.timedOut
        ? l10n.t('workspace.consoleTimedOut')
        : record.ok
        ? l10n.t('workspace.consoleOk')
        : l10n.t('workspace.consoleFailed');
    final source = record.source == RunSource.agent
        ? l10n.t('workspace.consoleSourceAgent')
        : l10n.t('workspace.consoleSourceEditor');
    final logs = record.logs.isEmpty
        ? l10n.t('workspace.runNoOutput')
        : record.logs.join('\n');
    return AlertDialog(
      title: Text(
        record.path,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleMedium?.copyWith(fontFamily: 'monospace'),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '$status · $source · ${record.language} · '
                '${l10n.t('workspace.runDuration', {'ms': record.duration.inMilliseconds})} · '
                '${_formatRunTime(record.at)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: record.ok
                      ? theme.colorScheme.primary
                      : theme.colorScheme.error,
                ),
              ),
              if (record.error != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer.withValues(
                      alpha: 0.5,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    record.error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      color: theme.colorScheme.onErrorContainer,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.4,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SelectableText(
                  logs,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.t('common.close')),
        ),
      ],
    );
  }
}
