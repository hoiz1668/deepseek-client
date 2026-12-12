import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/app_services.dart';
import '../../app/widgets/adaptive_layout.dart';
import '../../core/api/api_exception.dart';
import '../../core/billing/billing.dart';
import '../../core/errors/friendly_error.dart';
import '../../core/export/encrypted_export.dart';
import '../../core/feedback/app_feedback.dart';
import '../../core/legal/legal_links.dart';
import '../../core/network/safe_link_launcher.dart';
import '../../core/prompts/system_prompt.dart';
import '../../core/storage/attachment_file_cleaner.dart';
import '../../core/storage/settings_controller.dart';
import '../../core/text/input_text.dart';
import '../../l10n/app_strings.dart';
import '../update/update_dialog.dart';
import '../sync/lan_sync_screen.dart';
import 'encrypted_password_dialog.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final AppServices _services;
  String? _maskedKey;
  bool _loadingKey = true;
  bool _checkingUpdate = false;
  PackageInfo? _packageInfo;

  @override
  void initState() {
    super.initState();
    _services = ref.read(appServicesProvider);
    _loadKey();
    _loadPackageInfo();
  }

  Future<void> _loadKey() async {
    final key = await _services.keyStore.read();
    if (!mounted) return;
    setState(() {
      _maskedKey = key == null ? null : _mask(key);
      _loadingKey = false;
    });
  }

  String _mask(String key) {
    if (key.length <= 12) return '••••••••';
    return '${key.substring(0, 7)}••••••${key.substring(key.length - 4)}';
  }

  bool _isNetworkError(Object error) =>
      error is SocketException ||
      error is TimeoutException ||
      error is HandshakeException ||
      error is TlsException ||
      error is HttpException;

  Future<bool> _confirmSaveUnverified(String message) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.t('onboarding.saveKeyTitle')),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.t('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.t('common.saveAnyway')),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _saveKey(String key) async {
    await _services.keyStore.write(key);
    _services.hasKey.value = true;
    _services.apiStatus.updateApiKey(key);
  }

  Future<void> _replaceKey() async {
    final l10n = context.l10n;
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.t('settings.newKeyTitle')),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(hintText: l10n.t('onboarding.keyHint')),
          onSubmitted: (value) {
            if (!isBlankText(value)) Navigator.pop(context, value.trim());
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.t('common.cancel')),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              return FilledButton(
                // Пустой ключ нельзя «сохранить»: раньше диалог молча
                // закрывался без объяснения.
                onPressed: isBlankText(value.text)
                    ? null
                    : () => Navigator.pop(context, value.text.trim()),
                child: Text(l10n.t('settings.saveKeyAction')),
              );
            },
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || isBlankText(result) || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      await _services.api.validateKey(result);
      await _saveKey(result);
      AppFeedback.success();
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      await _loadKey();
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.t('settings.keySaved'))),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      final status = error.statusCode;
      if (status == 402 || status == 429) {
        final warning = status == 402
            ? l10n.t('onboarding.balanceWarning')
            : l10n.t('onboarding.rateLimitWarning');
        final save = await _confirmSaveUnverified(warning);
        if (save) {
          await _saveKey(result);
          await _loadKey();
          messenger.showSnackBar(
            SnackBar(content: Text(l10n.t('settings.keySaved'))),
          );
          return;
        }
      }
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      if (_isNetworkError(error)) {
        final save = await _confirmSaveUnverified(
          l10n.t('onboarding.networkWarning'),
        );
        if (save) {
          await _saveKey(result);
          await _loadKey();
          messenger.showSnackBar(
            SnackBar(content: Text(l10n.t('settings.keySaved'))),
          );
          return;
        }
      }
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.t('onboarding.checkFailed'))),
      );
    }
  }

  Future<void> _deleteKey() async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.t('settings.deleteKeyTitle')),
        content: Text(l10n.t('settings.deleteKeyBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.t('common.cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.t('common.delete')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _services.keyStore.delete();
    _services.apiStatus.updateApiKey(null);
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    _services.hasKey.value = false;
  }

  Future<void> _loadPackageInfo() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() => _packageInfo = info);
    } catch (_) {
      // версия недоступна — не критично
    }
  }

  Future<void> _checkUpdates() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      await checkUpdatesAndPrompt(
        context,
        _services.updates,
        force: true,
        silent: false,
      );
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _openLink(String url) async {
    final opened = await openSafeExternalLink(url);
    if (!mounted || opened) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.l10n.t('common.linkError'))));
  }

  void _showLicenses() {
    final l10n = context.l10n;
    final info = _packageInfo;
    showLicensePage(
      context: context,
      applicationName: l10n.t('app.title'),
      applicationVersion: info == null
          ? null
          : '${info.version} (${info.buildNumber})',
      applicationLegalese: l10n.t('settings.legalese'),
    );
  }

  String _themeValue(SettingsController settings) {
    if (settings.oled) return 'oled';
    return switch (settings.themeMode) {
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
      ThemeMode.dark => 'dark',
    };
  }

  Future<void> _setSecretMode(bool value) async {
    final l10n = context.l10n;
    if (value) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.t('settings.secretModeWarningTitle')),
          content: Text(l10n.t('settings.secretModeWarningBody')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.t('common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.t('settings.secretModeEnable')),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    AppFeedback.selection();
    await _services.settings.setSecretMode(value);
  }

  Future<void> _setTheme(SettingsController settings, String value) async {
    switch (value) {
      case 'light':
        await settings.update(
          settings.settings.copyWith(themeMode: ThemeMode.light, oled: false),
        );
      case 'system':
        await settings.update(
          settings.settings.copyWith(themeMode: ThemeMode.system, oled: false),
        );
      case 'oled':
        await settings.update(
          settings.settings.copyWith(themeMode: ThemeMode.dark, oled: true),
        );
      default:
        await settings.update(
          settings.settings.copyWith(themeMode: ThemeMode.dark, oled: false),
        );
    }
  }

  String _systemPromptPreview(SettingsController settings, AppStrings l10n) {
    final prompt = effectiveSystemPrompt(
      settings.systemPrompt,
      l10n.locale.languageCode,
    ).trim();
    if (prompt.isEmpty) return l10n.t('settings.promptOff');
    final compact = prompt.replaceAll(RegExp(r'\s+'), ' ');
    final suffix = isDefaultSystemPrompt(settings.systemPrompt)
        ? l10n.t('settings.promptDefaultSuffix')
        : '';
    if (compact.length <= 120) return '$compact$suffix';
    return '${compact.substring(0, 120)}…$suffix';
  }

  String _rateLine(SettingsController settings, AppStrings l10n) {
    if (settings.currency == 'USD') return l10n.t('settings.currencyRates');
    final rate = rateFor(settings.currency, settings.rates);
    return '1 USD = ${formatNumber(rate, 2)} ${symbolFor(settings.currency)}';
  }

  String _ratesSubtitle(SettingsController settings, AppStrings l10n) {
    final at = settings.ratesUpdatedAt;
    if (at == null) return l10n.t('settings.rateFallback');
    final diff = DateTime.now().difference(at);
    if (diff.inMinutes < 2) return l10n.t('settings.rateUpdatedNow');
    if (diff.inHours < 1) {
      return l10n.t('settings.rateUpdatedMinutes', {'n': diff.inMinutes});
    }
    if (diff.inDays < 1) {
      return l10n.t('settings.rateUpdatedHours', {'n': diff.inHours});
    }
    final days = l10n.plural('settings.day', diff.inDays);
    return l10n.t('settings.rateUpdatedDaysCount', {
      'count': diff.inDays,
      'days': days,
    });
  }

  Future<void> _editSystemPrompt() async {
    final l10n = context.l10n;
    final settings = _services.settings;
    final controller = TextEditingController(
      text: effectiveSystemPrompt(
        settings.systemPrompt,
        l10n.locale.languageCode,
      ),
    );
    final messenger = ScaffoldMessenger.of(context);
    final result = await showDialog<String>(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);
        final screenHeight = MediaQuery.sizeOf(context).height;
        // В ландшафте с клавиатурой диалог должен ужиматься, а не
        // рисовать кнопки поверх поля ввода.
        final height = (screenHeight * (screenHeight < 600 ? 0.28 : 0.42))
            .clamp(120.0, 360.0)
            .toDouble();
        // Диалог не должен требовать больше ширины, чем есть на телефоне
        // с крупным системным шрифтом.
        final width = (MediaQuery.sizeOf(context).width - 72)
            .clamp(240.0, 420.0)
            .toDouble();
        return AlertDialog(
          // Контент прокручивается, а ряд действий остаётся закреплённым
          // над клавиатурой.
          scrollable: true,
          title: Text(l10n.t('settings.sectionPrompt')),
          content: SizedBox(
            width: width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.t('settings.promptHelp', {
                    'placeholder': kSystemPromptToolsPlaceholder,
                  }),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: height,
                  child: TextField(
                    controller: controller,
                    expands: true,
                    maxLines: null,
                    minLines: null,
                    textAlignVertical: TextAlignVertical.top,
                    keyboardType: TextInputType.multiline,
                    style: const TextStyle(fontSize: 13, height: 1.4),
                    decoration: InputDecoration(
                      alignLabelWithHint: true,
                      hintText: l10n.t('settings.promptHint'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l10n.t('common.cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(
                context,
                defaultSystemPromptFor(l10n.locale.languageCode),
              ),
              child: Text(l10n.t('settings.resetPrompt')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: Text(l10n.t('common.save')),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (result == null || !mounted) return;
    await settings.setSystemPrompt(result.trim());
    final message = result.trim().isEmpty
        ? l10n.t('settings.promptDisabled')
        : isDefaultSystemPrompt(result)
        ? l10n.t('settings.promptRestored')
        : l10n.t('settings.promptSaved');
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _resetSystemPrompt() async {
    final l10n = context.l10n;
    final settings = _services.settings;
    await settings.setSystemPrompt(
      defaultSystemPromptFor(l10n.locale.languageCode),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.t('settings.promptRestored'))));
  }

  Future<void> _refreshRates() async {
    final l10n = context.l10n;
    final ok = await _services.settings.refreshRates();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? l10n.t('settings.rateUpdated')
              : l10n.t('settings.rateUpdateFailed'),
        ),
      ),
    );
  }

  Future<void> _exportAll() async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.t('settings.exportTitle')),
        content: Text(l10n.t('settings.exportBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.t('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.t('settings.export')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final file = await _services.exporter.exportAll();
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          subject: l10n.t('settings.exportSubject'),
        ),
      );
      unawaited(
        Future<void>.delayed(
          const Duration(seconds: 30),
          () => _services.exporter.cleanupExports(),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyError(error, fallback: l10n.t('settings.exportFailed')),
          ),
        ),
      );
    }
  }

  Future<void> _exportEncrypted() async {
    final l10n = context.l10n;
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const EncryptedPasswordDialog(),
    );
    if (password == null || !mounted) return;

    try {
      final json = await _services.exporter.exportAll();
      final outputPath = json.path.replaceFirst(RegExp(r'\.json$'), '.ownkey');
      final file = await EncryptedExport().encryptFile(
        json,
        password,
        outputPath: outputPath,
      );
      try {
        await json.delete();
      } catch (_) {
        // Временный JSON не критичен: его удалит cleanupExports.
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          subject: l10n.t('lan.exportSubject'),
        ),
      );
      unawaited(
        Future<void>.delayed(
          const Duration(seconds: 30),
          () => _services.exporter.cleanupExports(),
        ),
      );
    } on EncryptedExportException catch (error) {
      _showEncryptedError(error);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyError(error, fallback: l10n.t('settings.exportFailed')),
          ),
        ),
      );
    }
  }

  Future<int?> _importEncrypted(File file) async {
    final l10n = context.l10n;
    final password = await showDialog<String>(
      context: context,
      builder: (_) => EncryptedPasswordDialog(
        confirm: false,
        title: l10n.t('lan.importPasswordTitle'),
        body: l10n.t('lan.importPasswordBody'),
      ),
    );
    if (password == null || !mounted) return null;
    final bytes = await EncryptedExport().decryptFile(file, password);
    final temp = File(
      '${Directory.systemTemp.path}/ownkey-import-'
      '${DateTime.now().millisecondsSinceEpoch}.json',
    );
    await temp.writeAsBytes(bytes, flush: true);
    try {
      return await _services.exporter.importAll(temp);
    } finally {
      try {
        await temp.delete();
      } catch (_) {}
    }
  }

  void _showEncryptedError(EncryptedExportException error) {
    if (!mounted) return;
    final l10n = context.l10n;
    final message = switch (error.error) {
      EncryptedExportError.passwordTooShort => l10n.t('lan.passwordShort', {
        'count': EncryptedExport.minPasswordLength,
      }),
      EncryptedExportError.badPassword => l10n.t('lan.wrongPassword'),
      _ => l10n.t('lan.fileCorrupted'),
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _importDeepSeekZip(File file) async {
    final l10n = context.l10n;
    final state = ValueNotifier<_ImportProgress>(
      _ImportProgress(label: l10n.t('import.reading')),
    );
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ImportProgressDialog(state: state),
    );

    try {
      final result = await _services.deepSeekImporter.importZip(
        file,
        onProgress: (done, total, label) {
          state.value = _ImportProgress(
            label: label,
            progress: total <= 0 ? null : done / total,
            done: done,
            total: total,
          );
        },
      );
      if (!mounted) return;
      // Даём последнему «N из N» и 100% хотя бы один кадр, иначе на быстром
      // импорте пользователь видит только мелькнувшее окно.
      final last = state.value;
      state.value = _ImportProgress(
        label: l10n.t('settings.importDone'),
        progress: last.total == 0 ? null : 1,
        done: last.done,
        total: last.total,
      );
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
      final chats = l10n.formatCount('settings.chat', result.conversations);
      final messages = l10n.formatCount('settings.message', result.messages);
      final photos = l10n.formatCount('settings.photo', result.images);
      final skippedText = result.skipped == 0
          ? ''
          : ' ${l10n.t('settings.importSkipped', {'count': result.skipped})}';
      final text = result.conversations == 0
          ? '${l10n.t('settings.importResultEmpty')}$skippedText'
          : '${l10n.t('settings.importResult', {'chats': chats, 'messages': messages, 'photos': photos})}$skippedText';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    } catch (error) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      rethrow;
    } finally {
      state.dispose();
    }
  }

  Future<void> _importChats() async {
    final l10n = context.l10n;
    try {
      // Не фильтруем по MIME: Android не знает тип `.ownkey` и прячет такие
      // файлы в системном выборе. Расширение проверяем после выбора.
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final path = files.first.path;
      if (path == null) return;
      if (!mounted) return;

      final lower = path.toLowerCase();
      final isZip = lower.endsWith('.zip');
      final isOwnkey = lower.endsWith('.ownkey');
      final isJson = lower.endsWith('.json');
      if (!isZip && !isOwnkey && !isJson) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.t('settings.importUnsupported'))),
        );
        return;
      }
      final titleKey = isZip
          ? 'settings.importTitleZip'
          : isOwnkey
          ? 'lan.importTitle'
          : 'settings.importTitleJson';
      final bodyKey = isZip
          ? 'settings.importBodyZip'
          : isOwnkey
          ? 'lan.importBody'
          : 'settings.importBodyJson';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.t(titleKey)),
          content: Text(l10n.t(bodyKey)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.t('common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.t('settings.importAction')),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;

      final file = File(path);
      if (isZip) {
        await _importDeepSeekZip(file);
        _services.historyRevision.value++;
        return;
      }

      final int count;
      if (isOwnkey) {
        final imported = await _importEncrypted(file);
        if (imported == null) return;
        count = imported;
      } else {
        count = await _services.exporter.importAll(file);
      }
      _services.historyRevision.value++;
      if (!mounted) return;
      final countText = count == 0
          ? l10n.t('settings.importJsonCountZero')
          : l10n.t('settings.importJsonCount', {
              'count': count,
              'chats': l10n.plural('settings.chat', count),
            });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(countText)));
    } on EncryptedExportException catch (error) {
      _showEncryptedError(error);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyError(error, fallback: l10n.t('settings.importFailed')),
          ),
        ),
      );
    }
  }

  Future<void> _deleteAllChats() async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.t('settings.deleteAllTitle')),
        content: Text(l10n.t('settings.deleteAllBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.t('common.cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.t('settings.deleteAllConfirm')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    // Файлы удаляем страницами, чтобы не парсить attachments_json всех
    // сообщений одновременно.
    var afterRowid = 0;
    while (true) {
      final page = await _services.repository.attachmentPathsPage(afterRowid);
      if (page.paths.isNotEmpty) {
        await AttachmentFileCleaner.deletePaths(page.paths);
      }
      if (page.afterRowid <= afterRowid) break;
      afterRowid = page.afterRowid;
    }
    await _services.repository.deleteAllConversations();
    await _services.exporter.cleanupExports();
    _services.historyRevision.value++;
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final settings = _services.settings;
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.t('settings.title'))),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ReadableWidth(
          // Настройки — форма, а не лента: держим одну читаемую колонку,
          // но центрируем её и не растягиваем карточки на весь планшет.
          maxWidth: AppBreakpoints.formMaxWidth,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              AppBreakpoints.isExpanded(MediaQuery.sizeOf(context)) ? 24 : 16,
              8,
              AppBreakpoints.isExpanded(MediaQuery.sizeOf(context)) ? 24 : 16,
              32,
            ),
            children: [
              _SectionTitle(l10n.t('settings.sectionApiKey')),
              _Card(
                child: Column(
                  // Карточка всегда на всю ширину колонки: иначе при
                  // крупном шрифте короткие группы (например, «Глубина
                  // размышлений») визуально «прилипают» к центру.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.key_outlined),
                      title: Text(
                        _loadingKey
                            ? l10n.t('common.loading')
                            : _maskedKey ?? l10n.t('settings.keyNotSet'),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 14,
                        ),
                      ),
                      subtitle: Text(l10n.t('settings.keySubtitle')),
                    ),
                    Row(
                      children: [
                        TextButton(
                          onPressed: _replaceKey,
                          child: Text(l10n.t('settings.replaceKey')),
                        ),
                        TextButton(
                          onPressed: _maskedKey == null ? null : _deleteKey,
                          style: TextButton.styleFrom(
                            foregroundColor: Theme.of(context)
                                .colorScheme
                                .error,
                          ),
                          child: Text(l10n.t('common.delete')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _SectionTitle(
                l10n.t('settings.sectionModel'),
                subtitle: l10n.t('settings.modelDefaults'),
              ),
              _Card(
                child: Column(
                  // Карточка всегда на всю ширину колонки: иначе при
                  // крупном шрифте короткие группы (например, «Глубина
                  // размышлений») визуально «прилипают» к центру.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ModelTile(
                      title: l10n.t('settings.modelFlash'),
                      subtitle: l10n.t('settings.modelFlashSubtitle'),
                      selected: settings.model == 'deepseek-flash',
                      onTap: () => settings.setModel('deepseek-flash'),
                    ),
                    _ModelTile(
                      title: l10n.t('settings.modelPro'),
                      subtitle: l10n.t('settings.modelProSubtitle'),
                      selected: settings.model == 'deepseek-v4-pro',
                      onTap: () => settings.setModel('deepseek-v4-pro'),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      value: settings.thinking,
                      onChanged: (value) {
                        AppFeedback.selection();
                        settings.setThinking(value);
                      },
                      title: Text(l10n.t('settings.thinkingDefault')),
                      subtitle: Text(l10n.t('settings.thinkingSubtitle')),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      value: settings.tools,
                      onChanged: (value) {
                        AppFeedback.selection();
                        settings.setTools(value);
                      },
                      title: Text(l10n.t('settings.tools')),
                      subtitle: Text(l10n.t('settings.toolsSubtitle')),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.t('settings.effort'),
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 8),
                          _AdaptiveChoiceGroup<String>(
                            options: [
                              _AdaptiveChoice(
                                'low',
                                l10n.t('settings.effortLow'),
                              ),
                              _AdaptiveChoice(
                                'high',
                                l10n.t('settings.effortHigh'),
                              ),
                              _AdaptiveChoice(
                                'max',
                                l10n.t('settings.effortMax'),
                              ),
                            ],
                            selected: settings.effort,
                            onSelected: settings.setEffort,
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.t('settings.maxTokens'),
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 8),
                          _AdaptiveChoiceGroup<int>(
                            options: const [
                              _AdaptiveChoice(8192, '8K'),
                              _AdaptiveChoice(32768, '32K'),
                              _AdaptiveChoice(131072, '128K'),
                            ],
                            selected: settings.maxTokens,
                            onSelected: settings.setMaxTokens,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            l10n.t('settings.maxTokensHint'),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _SectionTitle(l10n.t('settings.sectionAgent')),
              _Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.t('settings.agentSteps'),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                      _AdaptiveChoiceGroup<int>(
                        options: [
                          for (final step in AppSettings.agentMaxStepsOptions)
                            _AdaptiveChoice(step, '$step'),
                        ],
                        selected: settings.agentMaxSteps,
                        onSelected: (value) {
                          AppFeedback.selection();
                          settings.setAgentMaxSteps(value);
                        },
                      ),
                      const SizedBox(height: 14),
                      Text(
                        l10n.t('settings.agentTokens'),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                      _AdaptiveChoiceGroup<int>(
                        options: [
                          for (final tokens
                              in AppSettings.agentMaxTokensOptions)
                            _AdaptiveChoice(
                              tokens,
                              tokens >= 1000000
                                  ? '${tokens ~/ 1000000}M'
                                  : '${tokens ~/ 1000}K',
                            ),
                        ],
                        selected: settings.agentMaxTokens,
                        onSelected: (value) {
                          AppFeedback.selection();
                          settings.setAgentMaxTokens(value);
                        },
                      ),
                      const SizedBox(height: 14),
                      Text(
                        l10n.t('settings.agentCost'),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                      _AdaptiveChoiceGroup<double>(
                        options: [
                          for (final cost in AppSettings.agentMaxCostOptions)
                            _AdaptiveChoice(
                              cost,
                              '\$${cost.toStringAsFixed(2)}',
                            ),
                        ],
                        selected: settings.agentMaxCostUsd,
                        onSelected: (value) {
                          AppFeedback.selection();
                          settings.setAgentMaxCostUsd(value);
                        },
                      ),
                      const SizedBox(height: 10),
                      Text(
                        l10n.t('settings.agentLimitsHint'),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Divider(height: 1),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: const Icon(Icons.visibility_off_outlined),
                        title: Text(l10n.t('settings.secretMode')),
                        subtitle: Text(l10n.t('settings.secretModeSubtitle')),
                        value: settings.secretMode,
                        onChanged: _setSecretMode,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _SectionTitle(l10n.t('settings.sectionPrompt')),
              _Card(
                child: Column(
                  // Карточка всегда на всю ширину колонки: иначе при
                  // крупном шрифте короткие группы (например, «Глубина
                  // размышлений») визуально «прилипают» к центру.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.terminal, size: 20),
                      title: Text(l10n.t('settings.prompt')),
                      subtitle: Text(
                        _systemPromptPreview(settings, l10n),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right, size: 20),
                      onTap: () {
                        AppFeedback.selection();
                        _editSystemPrompt();
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      // Wrap, а не Row: при системном шрифте 200% кнопка
                      // «Вернуть по умолчанию» раньше обрезалась справа.
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          TextButton(
                            onPressed: () {
                              AppFeedback.selection();
                              _editSystemPrompt();
                            },
                            child: Text(l10n.t('common.edit')),
                          ),
                          TextButton(
                            onPressed:
                                isDefaultSystemPrompt(settings.systemPrompt)
                                ? null
                                : () {
                                    AppFeedback.selection();
                                    _resetSystemPrompt();
                                  },
                            child: Text(l10n.t('settings.resetPrompt')),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _SectionTitle(l10n.t('settings.sectionAppearance')),
              _Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: _AdaptiveChoiceGroup<String>(
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      padding: WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 6),
                      ),
                    ),
                    options: [
                      _AdaptiveChoice('system', l10n.t('settings.themeSystem')),
                      _AdaptiveChoice('light', l10n.t('settings.themeLight')),
                      _AdaptiveChoice('dark', l10n.t('settings.themeDark')),
                      _AdaptiveChoice('oled', l10n.t('settings.themeOled')),
                    ],
                    selected: _themeValue(settings),
                    onSelected: (value) => _setTheme(settings, value),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _SectionTitle(l10n.t('settings.sectionHaptics')),
              _Card(
                child: Column(
                  // Карточка всегда на всю ширину колонки: иначе при
                  // крупном шрифте короткие группы (например, «Глубина
                  // размышлений») визуально «прилипают» к центру.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchListTile(
                      value: settings.haptics,
                      onChanged: (value) {
                        settings.setHaptics(value);
                        AppFeedback.configure(
                          haptics: value,
                          sounds: settings.sounds,
                        );
                        if (value) AppFeedback.medium();
                      },
                      title: Text(l10n.t('settings.haptics')),
                      subtitle: Text(l10n.t('settings.hapticsSubtitle')),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      value: settings.sounds,
                      onChanged: (value) {
                        settings.setSounds(value);
                        AppFeedback.configure(
                          haptics: settings.haptics,
                          sounds: value,
                        );
                        if (value) AppFeedback.success();
                      },
                      title: Text(l10n.t('settings.sounds')),
                      subtitle: Text(l10n.t('settings.soundsSubtitle')),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _SectionTitle(l10n.t('settings.sectionCurrency')),
              _Card(
                child: Column(
                  // Карточка всегда на всю ширину колонки: иначе при
                  // крупном шрифте короткие группы (например, «Глубина
                  // размышлений») визуально «прилипают» к центру.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: _AdaptiveChoiceGroup<String>(
                        options: const [
                          _AdaptiveChoice('RUB', '₽'),
                          _AdaptiveChoice('USD', '\$'),
                          _AdaptiveChoice('CNY', '¥'),
                          _AdaptiveChoice('EUR', '€'),
                        ],
                        selected: settings.currency,
                        onSelected: settings.setCurrency,
                      ),
                    ),
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.currency_exchange, size: 20),
                      title: Text(_rateLine(settings, l10n)),
                      subtitle: Text(
                        settings.ratesSource == null
                            ? _ratesSubtitle(settings, l10n)
                            : '${_ratesSubtitle(settings, l10n)}\n'
                                  '${l10n.t('settings.rateSource', {'source': settings.ratesSource})}',
                      ),
                      isThreeLine: settings.ratesSource != null,
                      trailing: IconButton(
                        icon: const Icon(Icons.refresh, size: 18),
                        tooltip: l10n.t('settings.refreshRate'),
                        onPressed: _refreshRates,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _SectionTitle(l10n.t('settings.sectionAbout')),
              _Card(
                child: Column(
                  // Карточка всегда на всю ширину колонки: иначе при
                  // крупном шрифте короткие группы (например, «Глубина
                  // размышлений») визуально «прилипают» к центру.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.info_outline),
                      title: Text(l10n.t('settings.appTitle')),
                      subtitle: Text(
                        _packageInfo == null
                            ? l10n.t('common.loading')
                            : '${l10n.t('settings.version', {'version': _packageInfo!.version, 'build': _packageInfo!.buildNumber})}\n'
                                  '${l10n.t('settings.notAffiliated')}',
                      ),
                      isThreeLine: true,
                    ),
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.auto_awesome_outlined),
                      title: Text(l10n.t('settings.aiTitle')),
                      subtitle: Text(l10n.t('settings.aiSubtitle')),
                    ),
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.privacy_tip_outlined),
                      title: Text(l10n.t('settings.privacy')),
                      subtitle: Text(l10n.t('settings.privacySubtitle')),
                      trailing: const Icon(Icons.open_in_new, size: 16),
                      onTap: () => _openLink(
                        privacyPolicyUrlFor(l10n.locale.languageCode),
                      ),
                    ),
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.description_outlined),
                      title: Text(l10n.t('settings.terms')),
                      subtitle: Text(l10n.t('settings.termsSubtitle')),
                      trailing: const Icon(Icons.open_in_new, size: 16),
                      onTap: () =>
                          _openLink(termsUrlFor(l10n.locale.languageCode)),
                    ),
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.code),
                      title: Text(l10n.t('settings.source')),
                      subtitle: Text(l10n.t('settings.sourceSubtitle')),
                      trailing: const Icon(Icons.open_in_new, size: 16),
                      onTap: () => _openLink(repositoryUrl),
                    ),
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.bug_report_outlined),
                      title: Text(l10n.t('settings.report')),
                      subtitle: Text(l10n.t('settings.reportSubtitle')),
                      trailing: const Icon(Icons.open_in_new, size: 16),
                      onTap: () => _openLink(issuesUrl),
                    ),
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.gavel),
                      title: Text(l10n.t('settings.license')),
                      subtitle: Text(l10n.t('settings.licenseSubtitle')),
                      trailing: const Icon(Icons.open_in_new, size: 16),
                      onTap: () => _openLink(licenseUrl),
                    ),
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.inventory_2_outlined),
                      title: Text(l10n.t('settings.licenses')),
                      subtitle: Text(l10n.t('settings.licensesSubtitle')),
                      trailing: const Icon(Icons.chevron_right, size: 20),
                      onTap: _showLicenses,
                    ),
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.system_update_alt),
                      title: Text(l10n.t('settings.checkUpdates')),
                      subtitle: Text(
                        _checkingUpdate
                            ? l10n.t('settings.checkingUpdates')
                            : l10n.t('settings.updatesFromGitHub'),
                      ),
                      trailing: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: _checkingUpdate
                            ? const SizedBox(
                                key: ValueKey('checking'),
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.chevron_right,
                                key: ValueKey('idle'),
                                size: 20,
                              ),
                      ),
                      onTap: _checkUpdates,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _SectionTitle(l10n.t('settings.sectionData')),
              _Card(
                child: Column(
                  // Карточка всегда на всю ширину колонки: иначе при
                  // крупном шрифте короткие группы (например, «Глубина
                  // размышлений») визуально «прилипают» к центру.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      leading: const Icon(Icons.ios_share_outlined),
                      title: Text(l10n.t('settings.exportAll')),
                      subtitle: Text(l10n.t('settings.exportAllSubtitle')),
                      trailing: const Icon(Icons.chevron_right, size: 20),
                      onTap: _exportAll,
                    ),
                    ListTile(
                      leading: const Icon(Icons.lock_outline),
                      title: Text(l10n.t('settings.exportEncrypted')),
                      subtitle: Text(
                        l10n.t('settings.exportEncryptedSubtitle'),
                      ),
                      trailing: const Icon(Icons.chevron_right, size: 20),
                      onTap: _exportEncrypted,
                    ),
                    ListTile(
                      leading: const Icon(Icons.file_download_outlined),
                      title: Text(l10n.t('settings.import')),
                      subtitle: Text(l10n.t('settings.importSubtitle')),
                      trailing: const Icon(Icons.chevron_right, size: 20),
                      onTap: _importChats,
                    ),
                    ListTile(
                      leading: const Icon(Icons.wifi_tethering),
                      title: Text(l10n.t('settings.lanSync')),
                      subtitle: Text(l10n.t('settings.lanSyncSubtitle')),
                      trailing: const Icon(Icons.chevron_right, size: 20),
                      onTap: () {
                        AppFeedback.selection();
                        Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => const LanSyncScreen(),
                          ),
                        );
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.delete_sweep_outlined),
                      title: Text(l10n.t('settings.deleteAll')),
                      subtitle: Text(l10n.t('settings.deleteAllSubtitle')),
                      trailing: const Icon(Icons.chevron_right, size: 20),
                      onTap: _deleteAllChats,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Center(
                child: Text(
                  l10n.t('settings.footer'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.6,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelTile extends StatelessWidget {
  const _ModelTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
        size: 20,
        color: selected
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      onTap: () {
        AppFeedback.selection();
        onTap();
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.subtitle});

  final String text;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest
            .withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: child,
    );
  }
}

/// SegmentedButton не умеет переносить сегменты на новую строку. При
/// крупном системном шрифте или очень узком экране он неизбежно
/// переполняется, поэтому переключаемся на Wrap из ChoiceChip.
class _AdaptiveChoiceGroup<T> extends StatelessWidget {
  const _AdaptiveChoiceGroup({
    required this.options,
    required this.selected,
    required this.onSelected,
    this.style,
  });

  final List<_AdaptiveChoice<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
        if (largeText || constraints.maxWidth < 340) {
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in options)
                ChoiceChip(
                  label: Text(option.label),
                  selected: option.value == selected,
                  onSelected: (_) {
                    AppFeedback.selection();
                    onSelected(option.value);
                  },
                ),
            ],
          );
        }
        return SizedBox(
          width: double.infinity,
          child: SegmentedButton<T>(
            showSelectedIcon: false,
            style:
                style ??
                const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              for (final option in options)
                ButtonSegment(value: option.value, label: Text(option.label)),
            ],
            selected: {selected},
            onSelectionChanged: (values) {
              AppFeedback.selection();
              onSelected(values.first);
            },
          ),
        );
      },
    );
  }
}

class _AdaptiveChoice<T> {
  const _AdaptiveChoice(this.value, this.label);

  final T value;
  final String label;
}

class _ImportProgress {
  const _ImportProgress({
    required this.label,
    this.progress,
    this.done = 0,
    this.total = 0,
  });

  final String label;
  final double? progress;
  final int done;
  final int total;
}

class _ImportProgressDialog extends StatelessWidget {
  const _ImportProgressDialog({required this.state});

  final ValueNotifier<_ImportProgress> state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final width = (MediaQuery.sizeOf(context).width * 0.84)
        .clamp(0.0, 380.0)
        .toDouble();

    return Dialog(
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: theme.dividerColor),
      ),
      child: SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.t('settings.importProgressTitle'),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              ValueListenableBuilder<_ImportProgress>(
                valueListenable: state,
                builder: (context, value, _) {
                  final progress = value.progress;
                  final percent = progress == null
                      ? ''
                      : '${(progress * 100).round()}%';
                  final counter = value.total > 0
                      ? l10n.t('settings.importProcessed', {
                          'done': value.done,
                          'total': value.total,
                        })
                      : value.label;
                  final current = value.total > 0 ? value.label : '';

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 24,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                counter,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            SizedBox(
                              width: 42,
                              child: Text(
                                percent,
                                textAlign: TextAlign.right,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 6,
                          color: theme.colorScheme.primary,
                          backgroundColor: theme.colorScheme.onSurface
                              .withValues(alpha: 0.09),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 34,
                        child: Text(
                          current,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
