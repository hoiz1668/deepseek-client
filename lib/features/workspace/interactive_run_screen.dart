import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/workspace/interactive_run.dart';
import '../../core/workspace/script_runner.dart';
import '../../l10n/app_strings.dart';

/// Полноэкранная консоль интерактивного запуска.
///
/// Сверху поток вывода, снизу поле ввода: всё, что пользователь отправляет,
/// попадает в стандартный ввод работающей программы.
class InteractiveRunScreen extends StatefulWidget {
  const InteractiveRunScreen({super.key, required this.session});

  final InteractiveRun session;

  @override
  State<InteractiveRunScreen> createState() => _InteractiveRunScreenState();
}

class _InteractiveRunScreenState extends State<InteractiveRunScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  String _buffer = '';
  static const int _maxBufferChars = 2 * 1024 * 1024;
  StreamSubscription<String>? _subscription;
  ScriptRunResult? _result;
  bool _finished = false;
  bool _stopping = false;
  bool _autoScroll = true;

  InteractiveRun get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _append(_session.currentText);
    _scroll.addListener(_onScroll);
    _subscription = _session.output.listen(_onOutput);
    unawaited(_session.done.then(_onDone));
  }

  void _append(String chunk) {
    if (chunk.isEmpty) return;
    _buffer += chunk;
    if (_buffer.length > _maxBufferChars) {
      _buffer = _buffer.substring(_buffer.length - _maxBufferChars);
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    _autoScroll =
        _scroll.position.pixels >= _scroll.position.maxScrollExtent - 48;
  }

  void _onOutput(String chunk) {
    if (!mounted) return;
    setState(() => _append(chunk));
    _scrollToBottom();
  }

  void _onDone(ScriptRunResult result) {
    if (!mounted) return;
    setState(() {
      _finished = true;
      _stopping = false;
      _result = result;
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    if (!_autoScroll) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _send() {
    if (_finished) return;
    final text = _input.text;
    _input.clear();
    // Программа не эхо-выводит ввод при перенаправленном stdin,
    // поэтому показываем введённую строку в консоли сами.
    setState(() => _append('> $text\n'));
    _session.sendLine(text);
    _scrollToBottom();
    _focus.requestFocus();
  }

  Future<void> _stop() async {
    if (_finished || _stopping) return;
    setState(() => _stopping = true);
    await _session.stop();
  }

  @override
  void dispose() {
    if (!_finished) {
      unawaited(_session.stop());
    }
    _subscription?.cancel();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final text = _buffer;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.t('workspace.interactiveTitle'),
              style: theme.textTheme.titleMedium,
            ),
            Text(
              _session.path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
        actions: [
          if (!_finished)
            IconButton(
              tooltip: l10n.t('workspace.interactiveStop'),
              onPressed: _stopping ? null : _stop,
              icon: _stopping
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.stop_circle_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _StatusBar(
              language: _session.language.label,
              finished: _finished,
              stopping: _stopping,
              result: _result,
            ),
            Expanded(
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.45,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SingleChildScrollView(
                  controller: _scroll,
                  child: text.isEmpty
                      ? Text(
                          l10n.t('workspace.interactiveEmpty'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontFamily: 'monospace',
                            height: 1.45,
                          ),
                        )
                      : SelectableText(
                          text,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      focusNode: _focus,
                      enabled: !_finished,
                      minLines: 1,
                      maxLines: 1,
                      textInputAction: TextInputAction.send,
                      textCapitalization: TextCapitalization.none,
                      onSubmitted: (_) => _send(),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFamily: 'monospace',
                      ),
                      decoration: InputDecoration(
                        hintText: l10n.t('workspace.interactiveInputHint'),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: l10n.t('workspace.interactiveSend'),
                    onPressed: _finished ? null : _send,
                    icon: const Icon(Icons.arrow_upward_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.language,
    required this.finished,
    required this.stopping,
    required this.result,
  });

  final String language;
  final bool finished;
  final bool stopping;
  final ScriptRunResult? result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final IconData icon;
    final Color color;
    final String label;
    if (!finished) {
      icon = Icons.terminal;
      color = theme.colorScheme.primary;
      label = stopping
          ? l10n.t('workspace.interactiveStopping')
          : l10n.t('workspace.interactiveRunning');
    } else if (result?.stopped == true) {
      icon = Icons.stop_circle_outlined;
      color = theme.colorScheme.onSurfaceVariant;
      label = l10n.t('workspace.interactiveStopped');
    } else if (result?.timedOut == true) {
      icon = Icons.timer_off_outlined;
      color = theme.colorScheme.error;
      label = l10n.t('workspace.interactiveTimedOut');
    } else if (result?.ok == true) {
      icon = Icons.check_circle_outline;
      color = theme.colorScheme.primary;
      label = l10n.t('workspace.interactiveFinished');
    } else {
      icon = Icons.error_outline;
      color = theme.colorScheme.error;
      label = l10n.t('workspace.interactiveFailed');
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Row(
        children: [
          if (!finished)
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
          if (finished && result != null)
            Text(
              l10n.t('workspace.runDuration', {
                'ms': result!.duration.inMilliseconds,
              }),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(width: 8),
          Text(
            language,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
