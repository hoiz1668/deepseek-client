import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/app_services.dart';
import '../../app/theme.dart';
import '../../core/api/api_exception.dart';
import '../../core/billing/billing.dart';
import '../../core/errors/friendly_error.dart';
import '../../core/feedback/app_feedback.dart';
import '../../core/legal/legal_links.dart';
import '../../core/network/safe_link_launcher.dart';
import '../../core/prompts/system_prompt.dart';
import '../../core/storage/attachment_file_cleaner.dart';
import '../../core/storage/settings_controller.dart';
import '../../core/text/plural.dart';
import '../update/update_dialog.dart';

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

  Future<void> _replaceKey() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Новый API-ключ'),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(hintText: 'sk-...'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || result.isEmpty || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      await _services.api.validateKey(result);
      await _services.keyStore.write(result);
      _services.hasKey.value = true;
      _services.apiStatus.updateApiKey(result);
      AppFeedback.success();
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      await _loadKey();
      messenger.showSnackBar(const SnackBar(content: Text('Ключ сохранён')));
    } catch (error) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            error is ApiException
                ? error.message
                : 'Не удалось проверить ключ. Проверьте интернет и повторите.',
          ),
        ),
      );
    }
  }

  Future<void> _deleteKey() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить ключ?'),
        content: const Text(
          'Без ключа приложение не сможет отправлять запросы. '
          'История чатов останется на устройстве.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB3261E),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить'),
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
    ).showSnackBar(const SnackBar(content: Text('Не удалось открыть ссылку')));
  }

  void _showLicenses() {
    final info = _packageInfo;
    showLicensePage(
      context: context,
      applicationName: 'DeepChat',
      applicationVersion: info == null
          ? null
          : '${info.version} (${info.buildNumber})',
      applicationLegalese:
          'GPL-3.0. Неофициальный клиент DeepSeek. Не связан с DeepSeek.',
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

  String _systemPromptPreview(SettingsController settings) {
    final prompt = settings.systemPrompt.trim();
    if (prompt.isEmpty) return 'Отключён — модель не получает инструкций';
    final compact = prompt.replaceAll(RegExp(r'\s+'), ' ');
    final suffix = settings.systemPromptIsDefault ? ' · по умолчанию' : '';
    if (compact.length <= 120) return '$compact$suffix';
    return '${compact.substring(0, 120)}…$suffix';
  }

  String _rateLine(SettingsController settings) {
    if (settings.currency == 'USD') return 'Курсы валют';
    final rate = rateFor(settings.currency, settings.rates);
    return '1 USD = ${formatNumber(rate, 2)} ${symbolFor(settings.currency)}';
  }

  String _ratesSubtitle(SettingsController settings) {
    final at = settings.ratesUpdatedAt;
    if (at == null) return 'Резервный курс, обновится при появлении сети';
    final diff = DateTime.now().difference(at);
    if (diff.inMinutes < 2) return 'Обновлено только что';
    if (diff.inHours < 1) return 'Обновлено ${diff.inMinutes} мин назад';
    if (diff.inDays < 1) return 'Обновлено ${diff.inHours} ч назад';
    return 'Обновлено ${diff.inDays} дн назад';
  }

  Future<void> _editSystemPrompt() async {
    final settings = _services.settings;
    final controller = TextEditingController(text: settings.systemPrompt);
    final messenger = ScaffoldMessenger.of(context);
    final result = await showDialog<String>(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);
        final height = (MediaQuery.sizeOf(context).height * 0.42)
            .clamp(180.0, 360.0)
            .toDouble();
        return AlertDialog(
          title: const Text('Системный промт'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Инструкция отправляется модели перед каждым запросом. '
                  'Плейсхолдер $kSystemPromptToolsPlaceholder заменится '
                  'списком включённых инструментов. Пустое поле отключает '
                  'системный промт.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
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
                    decoration: const InputDecoration(
                      alignLabelWithHint: true,
                      hintText: 'Ты — DeepChat…',
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, kDefaultSystemPrompt),
              child: const Text('Исходный'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Сохранить'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (result == null || !mounted) return;
    await settings.setSystemPrompt(result.trim());
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          result.trim().isEmpty
              ? 'Системный промт отключён'
              : 'Системный промт сохранён',
        ),
      ),
    );
  }

  Future<void> _resetSystemPrompt() async {
    final settings = _services.settings;
    await settings.resetSystemPrompt();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Системный промт восстановлен')),
    );
  }

  Future<void> _refreshRates() async {
    final ok = await _services.settings.refreshRates();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? 'Курс обновлён' : 'Не удалось обновить курс'),
      ),
    );
  }

  Future<void> _exportAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Экспортировать все чаты?'),
        content: const Text(
          'В JSON-файле будет вся переписка и метаданные вложений. '
          'Файл не шифруется приложением — храните его безопасно '
          'и не публикуйте.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Экспортировать'),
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
          subject: 'DeepChat — экспорт чатов',
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyError(
              error,
              fallback: 'Не удалось экспортировать чаты. Попробуйте ещё раз.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _importDeepSeekZip(File file) async {
    final state = ValueNotifier<_ImportProgress>(
      const _ImportProgress(label: 'Читаю архив…'),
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
        label: 'Импорт завершён',
        progress: last.total == 0 ? null : 1,
        done: last.done,
        total: last.total,
      );
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
      final chats = pluralRu(result.conversations, 'чат', 'чата', 'чатов');
      final messages = pluralRu(
        result.messages,
        'сообщение',
        'сообщения',
        'сообщений',
      );
      final photos = pluralRu(result.images, 'фото', 'фото', 'фото');
      final skippedText = result.skipped == 0
          ? ''
          : ' Пропущено: ${result.skipped}.';
      final text = result.conversations == 0
          ? 'Новых чатов нет: возможно, они уже импортированы.$skippedText'
          : 'Импортировано: ${result.conversations} $chats, '
                '${result.messages} $messages, ${result.images} $photos.$skippedText';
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
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json', 'zip'],
      );
      if (files.isEmpty) return;
      final path = files.first.path;
      if (path == null) return;
      if (!mounted) return;

      final isZip = path.toLowerCase().endsWith('.zip');
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            isZip ? 'Импортировать архив DeepSeek?' : 'Импортировать чаты?',
          ),
          content: Text(
            isZip
                ? 'Из архива добавятся чаты, ветки и фотографии. '
                      'Текущие чаты не изменятся; совпадающие чаты будут '
                      'пропущены. Импортируйте только свой архив.'
                : 'Чаты из файла добавятся к текущим. Существующие чаты '
                      'не перезаписываются; совпадающие будут пропущены.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Импортировать'),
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

      final count = await _services.exporter.importAll(file);
      _services.historyRevision.value++;
      if (!mounted) return;
      final countText = count == 0
          ? 'Новых чатов нет: возможно, они уже есть в истории.'
          : 'Импортировано $count ${pluralRu(count, 'чат', 'чата', 'чатов')}.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(countText)));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyError(
              error,
              fallback: 'Не удалось импортировать. Проверьте, что это экспорт DeepChat или DeepSeek.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _deleteAllChats() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить все чаты?'),
        content: const Text(
          'Все чаты и вложения приложения будут удалены безвозвратно. '
          'Ключ и настройки останутся. Файлы, сохранённые в '
          '«Загрузки/DeepChat», нужно удалить отдельно.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB3261E),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить всё'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final attachmentPaths = await _services.repository.allAttachmentPaths();
    await _services.repository.deleteAllConversations();
    await AttachmentFileCleaner.deletePaths(attachmentPaths);
    _services.historyRevision.value++;
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final settings = _services.settings;
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            const _SectionTitle('API-ключ'),
            _Card(
              child: Column(
                children: [
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.key_outlined),
                    title: Text(
                      _loadingKey ? 'Загрузка…' : _maskedKey ?? 'Ключ не задан',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 14,
                      ),
                    ),
                    subtitle: const Text(
                      'Хранится на устройстве, передаётся только в DeepSeek',
                    ),
                  ),
                  Row(
                    children: [
                      TextButton(
                        onPressed: _replaceKey,
                        child: const Text('Заменить ключ'),
                      ),
                      TextButton(
                        onPressed: _maskedKey == null ? null : _deleteKey,
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFFFF8A80),
                        ),
                        child: const Text('Удалить'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const _SectionTitle('Модель, размышления и инструменты'),
            _Card(
              child: Column(
                children: [
                  _ModelTile(
                    title: 'DeepSeek V4.1 Flash',
                    subtitle: 'Быстрая, поддерживает фото и файлы',
                    selected: settings.model == 'deepseek-flash',
                    onTap: () => settings.setModel('deepseek-flash'),
                  ),
                  _ModelTile(
                    title: 'DeepSeek V4 Pro',
                    subtitle: 'Сильнее в сложных задачах, без фото',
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
                    title: const Text('DeepThink по умолчанию'),
                    subtitle: const Text(
                      'Модель сначала размышляет, потом отвечает',
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    value: settings.tools,
                    onChanged: (value) {
                      AppFeedback.selection();
                      settings.setTools(value);
                    },
                    title: const Text('Инструменты'),
                    subtitle: const Text(
                      'Время, калькулятор и файлы. Каждый вызов требует '
                      'подтверждения; при веб-поиске инструменты недоступны',
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Глубина размышлений',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<String>(
                            showSelectedIcon: false,
                            style: const ButtonStyle(
                              visualDensity: VisualDensity.compact,
                            ),
                            segments: const [
                              ButtonSegment(
                                value: 'low',
                                label: Text('Низкая'),
                              ),
                              ButtonSegment(
                                value: 'high',
                                label: Text('Высокая'),
                              ),
                              ButtonSegment(
                                value: 'max',
                                label: Text('Максимальная'),
                              ),
                            ],
                            selected: {settings.effort},
                            onSelectionChanged: (values) {
                              AppFeedback.selection();
                              settings.setEffort(values.first);
                            },
                          ),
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
                          'Лимит ответа',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<int>(
                            showSelectedIcon: false,
                            style: const ButtonStyle(
                              visualDensity: VisualDensity.compact,
                            ),
                            segments: const [
                              ButtonSegment(value: 8192, label: Text('8K')),
                              ButtonSegment(value: 32768, label: Text('32K')),
                              ButtonSegment(value: 131072, label: Text('128K')),
                            ],
                            selected: {settings.maxTokens},
                            onSelectionChanged: (values) {
                              AppFeedback.selection();
                              settings.setMaxTokens(values.first);
                            },
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Больше токенов — длиннее ответ и выше стоимость.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppColors.darkMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const _SectionTitle('Системный промт'),
            _Card(
              child: Column(
                children: [
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.terminal, size: 20),
                    title: const Text('Инструкция для модели'),
                    subtitle: Text(
                      _systemPromptPreview(settings),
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
                    child: Row(
                      children: [
                        TextButton(
                          onPressed: () {
                            AppFeedback.selection();
                            _editSystemPrompt();
                          },
                          child: const Text('Изменить'),
                        ),
                        TextButton(
                          onPressed: settings.systemPromptIsDefault
                              ? null
                              : () {
                                  AppFeedback.selection();
                                  _resetSystemPrompt();
                                },
                          child: const Text('Вернуть исходный'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const _SectionTitle('Оформление'),
            _Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    padding: WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 6),
                    ),
                  ),
                  segments: const [
                    ButtonSegment(value: 'system', label: Text('Система')),
                    ButtonSegment(value: 'light', label: Text('Светлая')),
                    ButtonSegment(value: 'dark', label: Text('Тёмная')),
                    ButtonSegment(value: 'oled', label: Text('OLED')),
                  ],
                  selected: {_themeValue(settings)},
                  onSelectionChanged: (values) {
                    AppFeedback.selection();
                    _setTheme(settings, values.first);
                  },
                ),
              ),
            ),
            const SizedBox(height: 20),
            const _SectionTitle('Тактильная отдача и звук'),
            _Card(
              child: Column(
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
                    title: const Text('Тактильная отдача'),
                    subtitle: const Text(
                      'Лёгкие импульсы при отправке, переключениях и ошибках',
                    ),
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
                    title: const Text('Звуки интерфейса'),
                    subtitle: const Text(
                      'Тихие системные щелчки, как в iOS. Ничего лишнего',
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const _SectionTitle('Валюта и курс'),
            _Card(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'RUB', label: Text('₽')),
                        ButtonSegment(value: 'USD', label: Text('\$')),
                        ButtonSegment(value: 'CNY', label: Text('¥')),
                        ButtonSegment(value: 'EUR', label: Text('€')),
                      ],
                      selected: {settings.currency},
                      onSelectionChanged: (values) {
                        AppFeedback.selection();
                        settings.setCurrency(values.first);
                      },
                    ),
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.currency_exchange, size: 20),
                    title: Text(_rateLine(settings)),
                    subtitle: Text(
                      settings.ratesSource == null
                          ? _ratesSubtitle(settings)
                          : '${_ratesSubtitle(settings)}\n'
                                'Источник: ${settings.ratesSource}',
                    ),
                    isThreeLine: settings.ratesSource != null,
                    trailing: IconButton(
                      icon: const Icon(Icons.refresh, size: 18),
                      tooltip: 'Обновить курс',
                      onPressed: _refreshRates,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const _SectionTitle('О приложении'),
            _Card(
              child: Column(
                children: [
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.info_outline),
                    title: const Text('DeepChat — неофициальный клиент'),
                    subtitle: Text(
                      _packageInfo == null
                          ? 'Загрузка версии…'
                          : 'Версия ${_packageInfo!.version} (${_packageInfo!.buildNumber})\n'
                                'Не связан с DeepSeek и не поддерживается компанией DeepSeek.',
                    ),
                    isThreeLine: true,
                  ),
                  const ListTile(
                    dense: true,
                    leading: Icon(Icons.auto_awesome_outlined),
                    title: Text('Ответы генерирует ИИ'),
                    subtitle: Text(
                      'Они могут быть неточными. Проверяйте важную информацию.',
                    ),
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.privacy_tip_outlined),
                    title: const Text('Политика конфиденциальности'),
                    subtitle: const Text(
                      'Что хранится на устройстве и что передаётся в DeepSeek',
                    ),
                    trailing: const Icon(Icons.open_in_new, size: 16),
                    onTap: () => _openLink(privacyPolicyUrl),
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.description_outlined),
                    title: const Text('Условия использования'),
                    subtitle: const Text(
                      'Правила использования приложения и API DeepSeek',
                    ),
                    trailing: const Icon(Icons.open_in_new, size: 16),
                    onTap: () => _openLink(termsUrl),
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.code),
                    title: const Text('Исходный код'),
                    subtitle: const Text('GitHub · GPL-3.0'),
                    trailing: const Icon(Icons.open_in_new, size: 16),
                    onTap: () => _openLink(repositoryUrl),
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.bug_report_outlined),
                    title: const Text('Сообщить о проблеме'),
                    subtitle: const Text('GitHub Issues'),
                    trailing: const Icon(Icons.open_in_new, size: 16),
                    onTap: () => _openLink(issuesUrl),
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.gavel),
                    title: const Text('Лицензия GPL-3.0'),
                    subtitle: const Text('Полный текст лицензии'),
                    trailing: const Icon(Icons.open_in_new, size: 16),
                    onTap: () => _openLink(licenseUrl),
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: const Text('Лицензии компонентов'),
                    subtitle: const Text('Сторонние open-source библиотеки'),
                    trailing: const Icon(Icons.chevron_right, size: 20),
                    onTap: _showLicenses,
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.system_update_alt),
                    title: const Text('Проверить обновления'),
                    subtitle: Text(
                      _checkingUpdate
                          ? 'Проверяю обновления…'
                          : 'Обновления скачиваются с GitHub',
                    ),
                    trailing: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder: (child, animation) =>
                          RotationTransition(
                            turns: animation,
                            child: FadeTransition(
                              opacity: animation,
                              child: child,
                            ),
                          ),
                      child: _checkingUpdate
                          ? const SizedBox(
                              key: ValueKey('checking'),
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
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
            const _SectionTitle('Данные'),
            _Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.ios_share_outlined),
                    title: const Text('Экспорт всех чатов'),
                    subtitle: const Text('JSON-файл со всей перепиской'),
                    trailing: const Icon(Icons.chevron_right, size: 20),
                    onTap: _exportAll,
                  ),
                  ListTile(
                    leading: const Icon(Icons.file_download_outlined),
                    title: const Text('Импорт чатов'),
                    subtitle: const Text(
                      'JSON DeepChat или ZIP из DeepSeek (до 1 ГБ)',
                    ),
                    trailing: const Icon(Icons.chevron_right, size: 20),
                    onTap: _importChats,
                  ),
                  ListTile(
                    leading: const Icon(Icons.delete_sweep_outlined),
                    title: const Text('Удалить все чаты'),
                    subtitle: const Text(
                      'Переписка хранится только на устройстве',
                    ),
                    trailing: const Icon(Icons.chevron_right, size: 20),
                    onTap: _deleteAllChats,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Center(
              child: Text(
                'DeepChat · GPL-3.0 · открытый исходный код\n'
                'Неофициальный клиент DeepSeek · запросы идут напрямую в api.deepseek.com',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.darkMuted, height: 1.6),
              ),
            ),
          ],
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
        color: selected ? AppColors.accent : AppColors.darkMuted,
      ),
      onTap: () {
        AppFeedback.selection();
        onTap();
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        text.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: AppColors.darkMuted,
          letterSpacing: 1.1,
          fontWeight: FontWeight.w600,
        ),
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
    // Фиксированная ширина: иначе AlertDialog подстраивается под длину
    // названия чата, и окно «прыгает» во время импорта.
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
                'Импорт чатов',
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
                      ? 'Обработано ${value.done} из ${value.total}'
                      : value.label;
                  final current = value.total > 0 ? value.label : '';

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        // Счётчик не должен менять высоту окна.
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
                          color: AppColors.accent,
                          backgroundColor: theme.colorScheme.onSurface
                              .withValues(alpha: 0.09),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        // Фиксированная высота под две строки: смена
                        // названия чата не меняет размер окна. Без
                        // AnimatedSwitcher, иначе на быстрых чатах текст
                        // не успевает прочитаться и «плывёт».
                        height: 34,
                        child: Text(
                          current,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.72,
                            ),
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
