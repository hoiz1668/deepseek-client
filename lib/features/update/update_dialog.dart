import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:open_filex/open_filex.dart';

import '../../app/theme.dart';
import '../../core/errors/friendly_error.dart';
import '../../core/network/safe_link_launcher.dart';
import '../../core/update/apk_verifier.dart';
import '../../core/update/update_service.dart';

Future<void> showUpdateDialog(
  BuildContext context, {
  required AppUpdate update,
  required UpdateService service,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => UpdateDialog(update: update, service: service),
  );
}

class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, required this.update, required this.service});

  final AppUpdate update;
  final UpdateService service;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _downloading = false;
  double _progress = 0;
  double _lastReportedProgress = -1;
  String? _error;

  Future<void> _install() async {
    setState(() {
      _downloading = true;
      _error = null;
      _progress = 0;
      _lastReportedProgress = 0;
    });

    try {
      final file = await widget.service.download(
        widget.update,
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

      if (!mounted) return;

      try {
        await ApkVerifier.verify(file.path);
      } catch (error) {
        try {
          await file.delete();
        } catch (_) {}
        if (!mounted) return;
        setState(() {
          _downloading = false;
          _error = friendlyError(
            error,
            fallback: 'Файл обновления не прошёл проверку. Скачайте его с GitHub Releases ещё раз.',
          );
        });
        return;
      }

      final result = await OpenFilex.open(
        file.path,
        type: 'application/vnd.android.package-archive',
      );
      if (!mounted) return;

      if (result.type != ResultType.done) {
        setState(() {
          _downloading = false;
          _error =
              'Не удалось открыть установщик. Разрешите установку из этого '
              'приложения и повторите.';
        });
        return;
      }
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = friendlyError(
          error,
          fallback:
              'Не удалось скачать обновление. Проверьте интернет и повторите.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final update = widget.update;
    final sizeMb = update.sizeBytes > 0
        ? '${(update.sizeBytes / 1024 / 1024).toStringAsFixed(1)} МБ'
        : null;

    return AlertDialog(
      title: Text('Обновление ${update.version}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (update.notes.isNotEmpty) ...[
              Text(
                'Что нового',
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
                      a: const TextStyle(
                        color: AppColors.accent,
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
                'Размер: $sizeMb',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.darkMuted,
                ),
              ),
            ],
            if (_downloading) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: _progress),
              const SizedBox(height: 8),
              Text(
                'Скачивание: ${(_progress * 100).round()}%',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: const Color(0xFFFF8A80),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _downloading ? null : () => Navigator.of(context).pop(),
          child: const Text('Позже'),
        ),
        FilledButton(
          onPressed: _downloading ? null : _install,
          child: const Text('Скачать и установить'),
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Установлена последняя версия')),
      );
    }
    return;
  }

  await showUpdateDialog(context, update: update, service: service);
}
