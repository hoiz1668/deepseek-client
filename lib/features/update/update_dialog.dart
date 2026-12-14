import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:open_filex/open_filex.dart';

import '../../core/errors/friendly_error.dart';
import '../../core/network/safe_link_launcher.dart';
import '../../core/update/apk_verifier.dart';
import '../../core/update/update_service.dart';
import '../../l10n/app_strings.dart';

Future<void> showUpdateDialog(
  BuildContext context, {
  required AppUpdate update,
  required UpdateService service,
  VoidCallback? onLater,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        UpdateDialog(update: update, service: service, onLater: onLater),
  );
}

class UpdateDialog extends StatefulWidget {
  const UpdateDialog({
    super.key,
    required this.update,
    required this.service,
    this.onLater,
  });

  final AppUpdate update;
  final UpdateService service;
  final VoidCallback? onLater;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _downloading = false;
  bool _cancelled = false;
  double _progress = 0;
  double _lastReportedProgress = -1;
  String? _error;

  @override
  void dispose() {
    _cancelled = true;
    super.dispose();
  }

  Future<void> _install() async {
    setState(() {
      _downloading = true;
      _cancelled = false;
      _error = null;
      _progress = 0;
      _lastReportedProgress = 0;
    });

    try {
      final file = await widget.service.download(
        widget.update,
        isCancelled: () => _cancelled,
        onProgress: (value) {
          if (!mounted) return;
          final next = value.clamp(0.0, 1.0).toDouble();
          // Не перестраиваем диалог на каждый сетевой чанк.
          if (next < 1 && (next - _lastReportedProgress).abs() < 0.01) {
            return;
          }
          _lastReportedProgress = next;
          setState(() => _progress = next);
        },
      );

      if (!mounted || _cancelled) return;

      try {
        final verified = await ApkVerifier.verify(file.path);
        final digestMatches = await UpdateService.fileMatchesDigest(
          file,
          widget.update.digest,
        );
        if (!digestMatches ||
            verified.versionName.trim() != widget.update.version.trim()) {
          throw const FormatException('APK не соответствует релизу');
        }
      } catch (error) {
        try {
          await file.delete();
        } catch (_) {}
        if (!mounted) return;
        setState(() {
          _downloading = false;
          _error = friendlyError(
            error,
            fallback: context.l10n.t('update.verificationFailed'),
          );
        });
        return;
      }

      final result = await OpenFilex.open(
        file.path,
        type: 'application/vnd.android.package-archive',
      );
      if (!mounted || _cancelled) return;

      if (result.type != ResultType.done) {
        setState(() {
          _downloading = false;
          _error = context.l10n.t('update.installerFailed');
        });
        return;
      }
      Navigator.of(context).pop();
    } on UpdateCancelled {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _progress = 0;
      });
    } catch (error) {
      if (!mounted || _cancelled) return;
      setState(() {
        _downloading = false;
        _error = friendlyError(
          error,
          fallback: context.l10n.t('update.downloadFailed'),
        );
      });
    }
  }

  void _cancel() {
    setState(() {
      _cancelled = true;
      _downloading = false;
      _progress = 0;
    });
  }

  String _formatSize(int bytes) {
    final mb = bytes / 1024 / 1024;
    var text = mb.toStringAsFixed(1);
    if (text.endsWith('.0')) text = text.substring(0, text.length - 2);
    if (AppStrings.current.locale.languageCode != 'en') {
      text = text.replaceAll('.', ',');
    }
    return '$text ${AppStrings.current.t('update.mb')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final update = widget.update;
    final sizeMb = update.sizeBytes > 0 ? _formatSize(update.sizeBytes) : null;
    // На узком телефоне 420 px могли превысить доступную ширину диалога.
    final width = (MediaQuery.sizeOf(context).width - 72)
        .clamp(240.0, 420.0)
        .toDouble();

    return AlertDialog(
      title: Text(l10n.t('update.title', {'version': update.version})),
      content: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (update.notes.isNotEmpty) ...[
              Text(
                l10n.t('update.whatsNew'),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: SingleChildScrollView(
                  child: MarkdownBody(
                    data: update.notes,
                    selectable: true,
                    onTapLink: (text, href, title) {
                      if (href != null) openSafeExternalLink(href);
                    },
                    imageBuilder: (uri, title, alt) => const SizedBox.shrink(),
                    styleSheet: MarkdownStyleSheet(
                      p: theme.textTheme.bodySmall?.copyWith(height: 1.45),
                      h1: theme.textTheme.titleSmall,
                      h2: theme.textTheme.titleSmall,
                      h3: theme.textTheme.bodyMedium,
                      listBullet: theme.textTheme.bodySmall,
                      a: TextStyle(
                        color: theme.colorScheme.primary,
                        decoration: TextDecoration.none,
                      ),
                      codeblockDecoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (sizeMb != null) ...[
              const SizedBox(height: 12),
              Text(
                l10n.t('update.size', {'size': sizeMb}),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              l10n.t('update.sourceNote'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
            if (_downloading) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: _progress),
              const SizedBox(height: 8),
              Text(
                l10n.t('update.downloading', {
                  'percent': (_progress * 100).round(),
                }),
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _downloading
              ? _cancel
              : () {
                  widget.onLater?.call();
                  Navigator.of(context).pop();
                },
          child: Text(l10n.t(_downloading ? 'update.cancel' : 'update.later')),
        ),
        FilledButton(
          onPressed: _downloading ? null : _install,
          child: Text(l10n.t('update.downloadInstall')),
        ),
      ],
    );
  }
}

/// Проверяет обновления; при наличии показывает диалог.
Future<void> checkUpdatesAndPrompt(
  BuildContext context,
  UpdateService service, {
  bool force = false,
  bool silent = true,
}) async {
  final result = await service.checkForUpdate(force: force);
  if (!context.mounted) return;

  if (result.failed) {
    if (!silent) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result.error!)));
    }
    return;
  }

  final update = result.update;
  if (update == null) {
    if (!silent) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.t('update.latest'))));
    }
    return;
  }

  await showUpdateDialog(context, update: update, service: service);
}
