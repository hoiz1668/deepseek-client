import 'package:flutter/material.dart';

import '../core/text/plural.dart';

/// Локализованные строки приложения.
///
/// Строки намеренно собраны в одном месте: это позволяет использовать один
/// и тот же текст в UI, диалогах и сервисах (через [AppStrings.current]).
class AppStrings {
  const AppStrings(this.locale);

  final Locale locale;

  /// Текущая локаль. Обновляется в `MaterialApp.builder`, чтобы сервисы без
  /// `BuildContext` (ошибки API, импорт, обновления) тоже могли отдавать
  /// локализованный текст.
  static AppStrings current = const AppStrings(Locale('ru'));

  static const List<Locale> supportedLocales = [Locale('ru'), Locale('en')];

  static const LocalizationsDelegate<AppStrings> delegate =
      _AppStringsDelegate();

  String t(String key, [Map<String, Object?> args = const {}]) {
    final language = locale.languageCode == 'en' ? 'en' : 'ru';
    assert(_strings['ru']!.containsKey(key), 'Missing localization key: $key');
    var value = _strings[language]?[key] ?? _strings['ru']?[key] ?? key;
    for (final entry in args.entries) {
      value = value.replaceAll('{${entry.key}}', '${entry.value}');
    }
    return value;
  }

  String plural(String base, int count) {
    if (locale.languageCode == 'en') {
      return count == 1 ? t('${base}_one') : t('${base}_many');
    }
    return pluralRu(
      count,
      t('${base}_one'),
      t('${base}_few'),
      t('${base}_many'),
    );
  }

  String formatCount(String base, int count) => '$count ${plural(base, count)}';
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) => AppStrings.supportedLocales.any(
    (item) => item.languageCode == locale.languageCode,
  );

  @override
  Future<AppStrings> load(Locale locale) async => AppStrings(locale);

  @override
  bool shouldReload(covariant LocalizationsDelegate<AppStrings> old) => false;
}

extension AppStringsContext on BuildContext {
  AppStrings get l10n =>
      Localizations.of<AppStrings>(this, AppStrings) ?? AppStrings.current;
}

const Map<String, Map<String, String>> _strings = {
  'ru': {
    // ---------------------------------------------------------------- main
    'main.errorTitle': 'Не удалось открыть локальные данные приложения.',
    'main.errorCode': 'Код ошибки: DB-INIT',
    'main.errorBody':
        'Закройте и откройте приложение снова. Не очищайте данные '
        'приложения: это удалит историю. Если ошибка повторяется, сообщите о '
        'ней на GitHub Issues.',
    'main.report': 'Сообщить о проблеме',

    // ---------------------------------------------------------------- common
    'app.title': 'Ownkey Chat',
    'common.cancel': 'Отмена',
    'common.save': 'Сохранить',
    'common.delete': 'Удалить',
    'common.deleteAll': 'Удалить всё',
    'common.retry': 'Повторить',
    'common.continue': 'Продолжить',
    'common.close': 'Закрыть',
    'common.loading': 'Загрузка…',
    'common.send': 'Отправить',
    'common.share': 'Поделиться',
    'common.edit': 'Редактировать',
    'common.copy': 'Копировать',
    'common.copied': 'Скопировано',
    'common.copyCode': 'Копировать код',
    'common.codeCopied': 'Код скопирован',
    'common.model': 'Модель',
    'common.settings': 'Настройки',
    'common.newChat': 'Новый чат',
    'common.allChats': 'Все чаты',
    'common.more': 'Ещё',
    'common.error': 'Ошибка',
    'common.unknown': 'Неизвестно',
    'common.linkError': 'Не удалось открыть ссылку. Проверьте подключение.',
    'common.linkUnavailable': 'Ссылка недоступна',
    'common.retryAction': 'Не удалось выполнить действие. Попробуйте ещё раз.',
    'common.saveAnyway': 'Сохранить всё равно',
    'common.allow': 'Разрешить',
    'common.decline': 'Отклонить',
    'common.showAll': 'Показать все ({count})',
    'common.collapse': 'Свернуть',
    'common.sourceCode': 'Исходный код',
    'common.open': 'Открыть',
    'common.later': 'Позже',

    // ------------------------------------------------------------- onboarding
    'onboarding.subtitle':
        'Неофициальный клиент DeepSeek, работающий на вашем API-ключе',
    'onboarding.disclaimer':
        'Не связан с DeepSeek и не поддерживается компанией DeepSeek.',
    'onboarding.apiKey': 'API-ключ',
    'onboarding.keyHint': 'sk-...',
    'onboarding.showKey': 'Показать ключ',
    'onboarding.hideKey': 'Скрыть ключ',
    'onboarding.insertKey': 'Вставьте API-ключ',
    'onboarding.validateStart': 'Проверить и начать',
    'onboarding.checking': 'Проверяем ключ…',
    'onboarding.skip': 'Продолжить без ключа',
    'onboarding.skipHint':
        'Можно добавить позже. Без ключа доступны настройки, темы и рабочая '
        'область; отправить сообщение не получится.',
    'onboarding.keyStorage':
        'Ключ хранится на устройстве в защищённом хранилище Android и передаётся '
        'только в api.deepseek.com. Приложение отправляет запросы напрямую в '
        'DeepSeek и не имеет своего сервера.',
    'onboarding.cost':
        'Запросы расходуют баланс вашего аккаунта DeepSeek по его тарифам. '
        'Ответы генерирует ИИ: они могут быть неточными, проверяйте важную '
        'информацию.',
    'onboarding.createKey': 'Создать API-ключ на platform.deepseek.com',
    'onboarding.privacy': 'Политика конфиденциальности',
    'onboarding.terms': 'Условия использования',
    'onboarding.checkFailed':
        'Не удалось проверить ключ. Проверьте интернет и повторите.',
    'onboarding.saveKeyTitle': 'Сохранить ключ?',
    'onboarding.balanceWarning':
        'Ключ действителен, но DeepSeek сообщает о недостатке средств. '
        'Сохранить ключ?',
    'onboarding.rateLimitWarning':
        'Ключ действителен, но DeepSeek временно ограничивает запросы. '
        'Сохранить ключ?',
    'onboarding.networkWarning':
        'Не удалось проверить ключ без сети. Сохранить его без проверки?',
    'onboarding.keySaved': 'Ключ сохранён',

    // ------------------------------------------------------------------- chat
    'chat.newChatTitle': 'Новый чат',
    'chat.notFound': 'Чат не найден. Возможно, он был удалён.',
    'chat.openHistoryFailed':
        'Не удалось открыть историю. Проверьте свободное место и повторите.',
    'chat.createFailed': 'Не удалось создать чат. Попробуйте ещё раз.',
    'chat.shareFailed': 'Не удалось поделиться чатом. Попробуйте ещё раз.',
    'chat.shareChat': 'Поделиться текущей веткой',
    'chat.shareChatShort': 'Поделиться чатом',
    'chat.menu': 'Действия с чатом',
    'chat.cost': 'Стоимость',
    'chat.usage': 'Расход по чату',
    'chat.usageAllBranches': 'Учитываются все ветки диалога.',
    'stats.title': 'Общая статистика',
    'stats.subtitle':
        'Расход токенов и денег по всем чатам на этом устройстве.',
    'stats.open': 'Статистика расхода',
    'stats.chats': 'Чатов с ответами',
    'stats.responses': 'Ответов',
    'stats.byModel': 'По моделям',
    'stats.empty': 'Пока нет данных о расходе.',
    'stats.loadFailed': 'Не удалось посчитать статистику.',
    'common.refresh': 'Обновить',
    'workspace.open': 'Ownkey Workspace',
    'workspace.title': 'Ownkey Workspace',
    'workspace.newFile': 'Новый файл',
    'workspace.nameHint': 'например, main.js или src/app.js',
    'workspace.rename': 'Переименовать',
    'workspace.delete': 'Удалить',
    'workspace.deleteTitle': 'Удалить файл?',
    'workspace.deleteBody':
        'Файл «{name}» будет удалён без возможности восстановления.',
    'workspace.loadFailed': 'Не удалось открыть рабочую область.',
    'workspace.operationFailed': 'Не удалось выполнить действие.',
    'workspace.empty': 'Рабочая область пуста',
    'workspace.emptyHint':
        'Создайте файл — он останется на устройстве и будет доступен агенту.',
    'workspace.localHint': 'Файлы хранятся локально в приватной папке приложения и не отправляются в DeepSeek, пока вы не попросите агента с ними работать.',
    'workspace.saveFailed': 'Не удалось сохранить файл.',
    'workspace.unsavedTitle': 'Есть несохранённые изменения',
    'workspace.unsavedBody': 'Закрыть файл без сохранения?',
    'workspace.discard': 'Закрыть без сохранения',
    'workspace.unsaved': 'Не сохранено',
    'workspace.run': 'Запустить',
    'workspace.running': 'Выполняю…',
    'workspace.runResult': 'Результат запуска',
    'workspace.runUnsupported':
        'Этот язык пока не поддерживается. Доступно: {extensions}.',
    'workspace.runNoOutput': 'Код выполнен без вывода.',
    'workspace.runDuration': '{ms} мс',
    'workspace.console': 'Консоль запусков',
    'workspace.consoleEmpty': 'Запусков пока нет',
    'workspace.consoleEmptyHint': 'Запустите .js, .py или .lua файл из редактора или попросите агента выполнить код.',
    'workspace.consoleClear': 'Очистить историю',
    'workspace.consoleCleared': 'История запусков очищена',
    'workspace.consoleSourceEditor': 'Редактор',
    'workspace.consoleSourceAgent': 'Агент',
    'workspace.consoleOk': 'Успешно',
    'workspace.consoleFailed': 'Ошибка',
    'workspace.consoleTimedOut': 'Таймаут',
    'workspace.consoleStopped': 'Остановлено',
    'workspace.consoleLogs': 'Строк вывода: {count}',
    'workspace.interactiveTitle': 'Выполнение',
    'workspace.interactiveRunning': 'Программа выполняется',
    'workspace.interactiveStopping': 'Останавливаю…',
    'workspace.interactiveStopped': 'Остановлено пользователем',
    'workspace.interactiveTimedOut': 'Превышено время выполнения',
    'workspace.interactiveFinished': 'Программа завершена',
    'workspace.interactiveFailed': 'Программа завершилась с ошибкой',
    'workspace.interactiveStop': 'Остановить',
    'workspace.interactiveSend': 'Отправить строку',
    'workspace.interactiveInputHint': 'Ввод для программы…',
    'workspace.interactiveEmpty':
        'Программа ещё ничего не вывела. Если она запросит ввод, '
        'напишите строку в поле ниже.',
    'workspace.libraries': 'Библиотеки Python',
    'workspace.librariesHint':
        'Встроенные библиотеки доступны в Python-скриптах офлайн. '
        'Установленные пакеты хранятся в Workspace и подключаются при запуске.',
    'workspace.bundledTitle': 'Встроенные библиотеки',
    'workspace.installedTitle': 'Установленные в Workspace',
    'workspace.installedEmpty':
        'Пакеты не установлены. Встроенных библиотек обычно достаточно.',
    'workspace.installPackage': 'Установить пакет',
    'workspace.installTitle': 'Установить пакет с PyPI',
    'workspace.packageName': 'Имя пакета',
    'workspace.packageNameHint': 'например, six',
    'workspace.packageVersion': 'Версия (необязательно)',
    'workspace.packageVersionHint': 'например, 1.17.0',
    'workspace.installConfirmTitle': 'Установить {package}?',
    'workspace.installConfirmBody':
        'Будет скачан и распакован pure-Python пакет с PyPI.\n\n'
        'Код пакета будет выполняться с правами приложения. '
        'Устанавливайте только пакеты, которым доверяете.',
    'workspace.installAction': 'Установить',
    'workspace.installing': 'Устанавливаю…',
    'workspace.installDone': 'Пакет {name} {version} установлен',
    'workspace.nativeNote':
        'Нативные библиотеки (numpy, pandas, Pillow) добавляются только на '
        'этапе сборки APK. Установка во время работы не поддерживается.',
    'workspace.pythonVersion': 'Python {version}',
    'workspace.libraryInstalledAt': 'Установлен {date}',
    'workspace.librarySize': 'Размер: {size}',
    'chat.welcomeTitle': 'Чем помочь?',
    'chat.thinkingOn':
        'DeepThink включён — модель сначала подумает, потом ответит',
    'chat.thinkingOff': 'DeepThink выключен — быстрый ответ без размышлений',
    'chat.suggestion1': 'Объясни квантовую запутанность простыми словами',
    'chat.suggestion2': 'Составь план тренировок на неделю для новичка',
    'chat.suggestion3': 'Помоги разобраться с ошибкой в коде на Dart',
    'chat.suggestion4': 'Что важно учесть при выборе смартфона?',
    'chat.preparing': 'Готовлю ответ…',
    'chat.thinking': 'Думаю…',
    'chat.searching': 'Ищу в интернете…',
    'chat.stopped': 'Генерация остановлена',
    'chat.answerFailed': 'Не удалось получить ответ',
    'chat.regenerate': 'Повторить ответ',
    'chat.retryAnswer': 'Повторить ответ',
    'chat.sources': 'Источники',
    'chat.source_one': 'источник',
    'chat.source_few': 'источника',
    'chat.source_many': 'источников',
    'chat.previousBranch': 'Предыдущая ветка',
    'chat.nextBranch': 'Следующая ветка',
    'chat.voiceInput': 'Голосовой ввод',
    'chat.stopRecording': 'Остановить запись',
    'chat.attach': 'Прикрепить',
    'chat.removeAttachment': 'Удалить вложение',
    'chat.askHint': 'Спросите что-нибудь…',
    'chat.effortLow': 'Низкая — быстрее',
    'chat.effortHigh': 'Высокая — баланс',
    'chat.effortMax': 'Максимальная — глубже',
    'chat.imageUsesFlash':
        'Для изображений в этом запросе будет использован DeepSeek V4.1 Flash.',
    'chat.searchUsesFlash':
        'Для веб-поиска в этом запросе будет использован DeepSeek V4.1 Flash.',
    'chat.voiceRationale':
        'Для голосового ввода нужен доступ к микрофону. Аудио обрабатывает '
        'системный сервис распознавания речи; на некоторых устройствах он может '
        'работать через облако.',
    'chat.voiceFailed': 'Не удалось распознать речь',
    'chat.micPermission':
        'Разрешите доступ к микрофону в настройках приложения',
    'chat.micService':
        'Сервис распознавания речи недоступен. Включите его в настройках '
        'устройства.',
    'chat.micSetup':
        'Разрешите доступ к микрофону и проверьте, что сервис распознавания '
        'речи включён в настройках устройства.',
    'chat.editMessage': 'Редактировать сообщение',
    'chat.messageText': 'Текст сообщения',
    'chat.sendEdited': 'Отправить заново',
    'chat.editEmpty': 'Сообщение не может быть пустым.',
    'chat.attachment': 'Файл или документ',
    'chat.attachmentTypes': 'PDF, Word, PowerPoint, таблицы, текст, книги',
    'chat.attachmentNotice': 'Выбранный файл или фотография будут загружены в DeepSeek для обработки.',
    'chat.photoGallery': 'Фото из галереи',
    'chat.takePhoto': 'Сделать фото',
    'chat.fileTooBig':
        'Файл слишком большой для передачи модели (максимум 512 КБ).',
    'chat.attachmentTooLarge':
        'Файл «{name}» весит {size}, а для этого типа поддерживается до {max}.',
    'chat.attachmentUnsupported':
        'Формат файла «{name}» не поддерживается. Прикрепите PDF, Word, '
        'PowerPoint, таблицу, текст, книгу или изображение.',
    'chat.attachmentNameTooLong':
        'Слишком длинное имя файла. Сократите его до 512 байт.',
    'chat.attachmentInvalidImage':
        'Файл «{name}» не похож на изображение заявленного формата.',
    'chat.sendFileTitle': 'Отправить файл в DeepSeek?',
    'chat.sendFileBody':
        'Файл «{name}» ({chars} символов). Модели будет передано до 120 000 '
        'символов.{truncated} Выбирайте только тот файл, который готовы '
        'отправить.',
    'chat.fileTruncated': ' Файл длиннее лимита: остаток не отправится.',
    'chat.readFileFailed': 'Не удалось прочитать файл как текст',
    'chat.pickPhotoFailed': 'Не удалось выбрать фото. Попробуйте ещё раз.',
    'chat.pickFileFailed': 'Не удалось выбрать файл. Попробуйте ещё раз.',
    'chat.stop': 'Остановить ответ',
    'chat.scrollToBottom': 'К последнему сообщению',
    'chat.uploading': 'Загрузка файла…',
    'chat.uploadWait': 'Дождитесь завершения загрузки файла.',
    'chat.resolveToolFirst':
        'Сначала разрешите или отклоните запрос инструмента.',
    'chat.keyMissing': 'API-ключ не задан. Откройте настройки и добавьте ключ.',
    'chat.addKeyTitle': 'Добавить API-ключ',
    'chat.sendDeferredTitle': 'Ключ добавлен',
    'chat.sendDeferredBody': 'Отправить сохранённое сообщение сейчас?',
    'chat.autonomousBanner': 'Автономный агент включён',
    'chat.autonomousDisable': 'Выключить',
    'chat.toolAutoApproved': 'Авто-одобрено агентом',
    'chat.uploadFailed':
        'Не удалось загрузить файл. Проверьте размер и подключение.',
    'chat.loadFailed':
        'Не удалось загрузить чат. Вернитесь к списку и откройте его снова.',
    'chat.loadEarlier': 'Загрузить ещё',
    'chat.sendFailed': 'Не удалось отправить сообщение. Попробуйте ещё раз.',
    'chat.responseSaveFailed': 'Ответ получен, но не удалось сохранить его.',
    'chat.errorSaveFailed': 'Не удалось сохранить ошибку запроса.',
    'chat.connectionLost': 'Соединение прервалось. Попробуйте ещё раз.',
    'chat.requestFailed': 'Не удалось отправить запрос. Попробуйте ещё раз.',
    'chat.toolGone':
        'Запрос инструмента больше не найден. Вернитесь к списку чатов и '
        'откройте его снова.',
    'chat.toolCallGone': 'Запрос инструмента больше не найден.',
    'chat.lengthWarning':
        'Ответ обрезан: достигнут лимит ответа. Увеличьте его в настройках или '
        'попросите продолжить.',
    'chat.filterWarning':
        'Ответ остановлен фильтром контента DeepSeek. Переформулируйте запрос.',
    'chat.usageInput': 'Входные токены',
    'chat.usageOutput': 'Выходные токены',
    'chat.usageCache': 'Из кэша',
    'chat.usageTotal': 'Всего',
    'chat.usageCost': 'Стоимость',
    'chat.usageDisclaimer':
        'Учтены все ответы диалога, включая перегенерированные. Оценка по '
        'тарифам DeepSeek от {date} с учётом пиковых часов; это не официальный '
        'счёт DeepSeek. Курс валют обновляется автоматически.',
    'chat.copy': 'Копировать',
    'chat.edit': 'Редактировать',
    'chat.speak': 'Озвучить',
    'chat.stopSpeaking': 'Остановить',
    'chat.thinkingPanel': 'Размышления',
    'chat.thinkingActive': 'Думаю…',
    'chat.toolPanel': 'Веб-поиск',
    'chat.toolSources': 'Веб-поиск · {count} {sources}',
    'chat.toolSearch': 'Поиск в интернете',
    'chat.toolStep': 'Шаг поиска',
    'chat.toolFailed': 'Не удалось: {title}',
    'chat.toolFind': '«{pattern}» на странице',
    'chat.toolRequest': 'Запрос к инструменту',
    'chat.tool': 'Инструмент',
    'chat.toolRunning': 'Выполняю…',
    'chat.toolWait': 'Дождитесь завершения текущего ответа.',
    'chat.toolTime': 'Узнать текущие дату и время',
    'chat.toolCalculate': 'Посчитать выражение: {expression}',
    'chat.toolReadFile': 'Прочитать файл с устройства',
    'chat.toolSaveFile': 'Сохранить файл {name} ({count} {chars})',
    'chat.toolWorkspaceList': 'Показать файлы рабочей области',
    'chat.toolWorkspaceRead': 'Прочитать файл {path}',
    'chat.toolWorkspaceSearch': 'Найти «{query}» в рабочей области',
    'chat.toolWorkspaceWrite': 'Записать файл {path} ({count} {chars})',
    'chat.toolWorkspaceRun': 'Запустить скрипт {path}',
    'chat.toolWorkspacePackages': 'Проверить библиотеки Python в Workspace',
    'chat.toolWorkspaceInstallPackage': 'Установить пакет {name} в Workspace',
    'chat.toolWebSearch': 'Найти в интернете: {query}',
    'chat.toolReadUrl': 'Открыть ссылку: {url}',
    'chat.workspaceInstallBody':
        'Пакет {package} будет скачан с PyPI и распакован в Workspace.\n\n'
        'Код пакета будет выполняться с правами приложения. '
        'Устанавливайте только пакеты, которым доверяете.',
    'chat.workspaceWriteBody':
        'Будет создан или перезаписан файл в приватной рабочей области '
        'Ownkey.\n\n{preview}',
    'chat.workspaceRunPreviewMissing':
        'Файл не найден: запуск завершится ошибкой.',
    'chat.workspaceRunPreviewEmpty': 'Файл пуст.',
    'chat.workspaceRunPreviewMore': '…и ещё {count} строк',
    'chat.workspaceDiffNew': 'Новый файл - будет создан:',
    'chat.workspaceDiffUnchanged': 'Содержимое файла не изменится.',
    'chat.toolUnknown': 'Неизвестный инструмент',
    'chat.unknownModel': 'Неизвестная модель',
    'chat.providerMissing':
        'Провайдер этого чата не найден. Создайте новый чат или добавьте '
        'провайдера в настройках.',
    'chat.attachmentsUnsupportedProvider':
        'Этот провайдер не поддерживает вложения.',
    'chat.documentsUnsupportedProvider':
        'Этот провайдер не поддерживает документы — можно прикрепить только '
        'изображение.',
    'chat.attachmentNoticeProvider':
        'У этого провайдера можно прикреплять только изображения. Документы '
        'требуют Files API DeepSeek.',
    'chat.usageDisclaimerProvider':
        'Учтены все ответы диалога, включая перегенерированные. Стоимость — '
        'оценка по официальным тарифам DeepSeek от {date}; тариф провайдера '
        'может отличаться. Курс валют обновляется автоматически.',
    'chat.multipleModels': 'Несколько моделей',
    'chat.toolCall': 'Вызов инструмента',
    'chat.toolReadWarning':
        'Выбранный файл будет прочитан приложением и передан в DeepSeek. '
        'Выбирайте только тот файл, который готовы отправить.',
    'chat.toolReasonEmpty': 'Модель просит выбрать файл. {warning}',
    'chat.toolReason':
        'Пояснение модели (не инструкция): «{reason}»\n{warning}',
    'chat.toolSaveBody':
        'Будет записан весь текст ({count} {chars}). Файл сохранится в '
        '«Загрузки/Ownkey» на Android 10 и новее или в папке приложения на '
        'Android 9 и ниже.\n\n{preview}',
    'chat.toolUnknownName': 'Неизвестный инструмент: {name}',
    'chat.agentStepLimit':
        'Агент остановлен: достигнут лимит {steps} шагов на один запрос. '
        'Отправьте новое сообщение, чтобы продолжить.',
    'chat.agentCostLimit':
        'Агент остановлен: достигнут лимит стоимости на один запрос. '
        'Отправьте новое сообщение, чтобы продолжить.',
    'chat.agentTokenLimit':
        'Агент остановлен: достигнут лимит {tokens} токенов на один запрос. '
        'Отправьте новое сообщение, чтобы продолжить.',
    'tool.now': 'Сейчас',
    'tool.timezone': '(часовой пояс устройства).',
    'tool.emptyExpression': 'Пустое выражение',
    'tool.calculateSyntax':
        'Не удалось вычислить выражение. Проверьте синтаксис.',
    'tool.calculateFailed': 'Не удалось вычислить выражение.',
    'tool.noFile': 'Пользователь не выбрал файл',
    'tool.emptyFile': 'Нечего сохранять: файл пустой',
    'tool.fileContent': 'Файл {name}:\n{text}',
    'tool.saved': 'Сохранено: {path} ({count} {chars})',
    'tool.workspaceUnavailable': 'Рабочая область недоступна.',
    'tool.workspaceEmpty': 'Рабочая область пуста.',
    'tool.workspaceFiles': 'Файлы рабочей области:\n{files}',
    'tool.workspaceContent': 'Файл {path}:\n{text}',
    'tool.workspacePathRequired': 'Не указан путь к файлу.',
    'tool.workspaceQueryRequired': 'Не указан поисковый запрос.',
    'tool.workspaceReadFailed': 'Не удалось прочитать файл рабочей области.',
    'tool.workspaceWriteFailed': 'Не удалось записать файл рабочей области.',
    'tool.workspaceNoMatches': 'Совпадений не найдено.',
    'tool.workspaceMatches': 'Найдено {count} совпадений:\n{matches}',
    'tool.workspaceSaved': 'Сохранено: {path} ({count} {chars})',
    'tool.workspaceRunUnsupported':
        'Запускать можно .js, .mjs, .cjs, .py и .lua файлы.',
    'tool.workspaceRunFailed': 'Не удалось запустить скрипт.',
    'tool.workspaceNoOutput': 'Код выполнен без вывода.',
    'tool.workspaceRunOk': 'Запуск {path} ({ms} мс).\n\nВывод:\n{logs}',
    'tool.workspaceRunResult':
        'Запуск {path} ({ms} мс).\n\nВывод:\n{logs}\n\nОшибка:\n{error}',
    'tool.workspacePackages':
        'Python {python}.\n\nВстроенные библиотеки:\n{bundled}\n\n'
        'Установленные в Workspace пакеты:\n{installed}\n\n'
        'Нативные библиотеки требуют отдельной сборки APK.',
    'tool.workspacePackagesNone': 'Пока нет.',
    'tool.workspaceInstallDisabled':
        'Установка пакетов агентом выключена в настройках.',
    'tool.workspacePackageNameRequired': 'Не указано имя пакета.',
    'tool.workspacePackageInstalled':
        'Пакет установлен в Workspace: {name} {version}',
    'tool.packageInvalidName':
        'Недопустимое имя пакета. Разрешены латинские буквы, цифры, точка, '
        'дефис и подчёркивание.',
    'tool.packageInvalidVersion': 'Недопустимая версия пакета.',
    'tool.packageNotFound': 'Пакет или версия не найдены на PyPI.',
    'tool.packageNetwork':
        'Не удалось получить данные с PyPI. Проверьте интернет и повторите.',
    'tool.packageNoPureWheel':
        'Для этого пакета нет чистого Python-колеса (py3-none-any). '
        'Установка исходников не поддерживается.',
    'tool.packageNativeUnsupported':
        'Это нативная библиотека. Для неё нужна сборка APK с этой '
        'библиотекой — установить её в Workspace нельзя.',
    'tool.packageHasDependencies':
        'У пакета есть зависимости: {deps}. Устанавливайте пакеты без '
        'зависимостей; популярные библиотеки уже встроены или требуют сборки.',
    'tool.packageChecksum':
        'Контрольная сумма скачанного файла не совпала с PyPI. '
        'Установка отменена.',
    'tool.packageTooLarge':
        'Пакет слишком большой: превышен лимит 25 МБ (или 50 МБ после '
        'распаковки).',
    'tool.packageArchiveUnsafe':
        'Архив пакета небезопасен: обнаружены недопустимые пути, ссылки или '
        'повреждённые данные.',
    'tool.packageUntrustedUrl':
        'Ссылка на скачивание ведёт не на сервер PyPI. Установка отменена.',
    'tool.packageTooMany': 'Достигнут лимит установленных пакетов (20).',
    'tool.packageTotalSize':
        'Превышен общий лимит размера установленных пакетов (50 МБ).',
    'tool.packageBrokenLock':
        'Файл учёта установленных пакетов повреждён. Удалите пакеты через '
        'Workspace или пересоздайте .ownkey/packages.json.',
    'tool.packageNotAllowlisted':
        'В автономном режиме установка этого пакета запрещена. '
        'Он не входит в закреплённый allowlist.',
    'tool.packageVersionNotAllowed':
        'В автономном режиме разрешена только закреплённая версия пакета.',
    'tool.packageFailed': 'Не удалось установить пакет.',
    'tool.webSearchQueryRequired': 'Не указан поисковый запрос.',
    'tool.webSearchUrlInvalid':
        'Укажите корректную ссылку http:// или https://.',
    'tool.webSearchFailed': 'Не удалось выполнить веб-поиск.',
    'tool.webSearchEmpty': 'Поиск не вернул результат.',
    'tool.webSearchSources': 'Источники:',
    'chat.toolNoAnswer': 'Пользователь не ответил на запрос инструмента.',
    'chat.toolDenied': 'Пользователь запретил выполнение инструмента.',
    'chat.fileNameQuoted': '«{name}»',
    'chat.characters': 'символов',
    'chat.character': 'символ',
    'chat.charactersFew': 'символа',
    'chat.chars_one': 'символ',
    'chat.chars_few': 'символа',
    'chat.chars_many': 'символов',
    'chat.token': 'токен',
    'chat.tokensFew': 'токена',
    'chat.tokensMany': 'токенов',
    'chat.tokens_one': 'токен',
    'chat.tokens_few': 'токена',
    'chat.tokens_many': 'токенов',
    'chat.dateToday': 'сегодня',
    'chat.dateYesterday': 'вчера',

    // ----------------------------------------------------------------- drawer
    'chats.searchHint': 'Поиск по чатам',
    'chats.empty': 'Пока нет чатов',
    'chats.noResults': 'Ничего не найдено',
    'chats.rename': 'Переименовать',
    'chats.pin': 'Закрепить',
    'chats.unpin': 'Открепить',
    'chats.delete': 'Удалить',
    'chats.renameTitle': 'Переименовать чат',
    'chats.nameHint': 'Название',
    'chats.deleteTitle': 'Удалить чат?',
    'chats.deleteBody': 'Чат, все его ветки и вложения будут удалены с устройства безвозвратно.',
    'chats.keySettings': 'Ключ и настройки',
    'chats.keyMissing': 'Ключ не добавлен',
    'chats.keyMissingHint': 'Добавьте, чтобы отправлять сообщения',
    'chats.addKey': 'Добавить',
    'chats.actions': 'Действия с чатом',
    'chats.clearSearch': 'Очистить поиск',
    'chats.newChat': 'Новый чат',
    'chats.draft': 'Черновик',

    // --------------------------------------------------------------- settings
    'settings.title': 'Настройки',
    'settings.advanced': 'Расширенные настройки',
    'settings.advancedSummary':
        'DeepThink: {effort} · инструменты: {tools} · лимит: {limit}',
    'settings.enabled': 'вкл',
    'settings.disabled': 'выкл',
    'settings.updateAvailable': 'Доступно обновление {version}',
    'settings.updateAvailableSubtitle': 'Нажмите, чтобы скачать и установить',
    'settings.sectionApiKey': 'API-ключ',
    'settings.keyNotSet': 'Ключ не задан',
    'settings.keySubtitle':
        'Хранится на устройстве, передаётся только в DeepSeek',
    'settings.replaceKey': 'Заменить ключ',
    'settings.addKey': 'Добавить ключ',
    'settings.saveKeyAction': 'Проверить и сохранить',
    'settings.newKeyTitle': 'Новый API-ключ',
    'settings.keySaved': 'Ключ сохранён',
    'settings.deleteKeyTitle': 'Удалить ключ?',
    'settings.deleteKeyBody':
        'Без ключа приложение не сможет отправлять запросы и открывать чаты. '
        'История останется в зашифрованной базе; чтобы снова её увидеть, '
        'введите API-ключ.',
    'settings.sectionModel': 'Модель, размышления и инструменты',
    'settings.modelDefaults':
        'Модель, DeepThink и глубина — для новых чатов. Инструменты и лимит '
        'ответа действуют на все чаты.',
    'settings.modelFlash': 'DeepSeek V4.1 Flash',
    'settings.modelFlashSubtitle': 'Быстрая, поддерживает фото и файлы',
    'settings.modelPro': 'DeepSeek V4 Pro',
    'settings.modelProSubtitle': 'Сильнее в сложных задачах, без фото',
    'settings.thinkingDefault': 'DeepThink по умолчанию',
    'settings.thinkingSubtitle': 'Модель сначала размышляет, потом отвечает',
    'settings.tools': 'Инструменты',
    'settings.toolsSubtitle':
        'Время, калькулятор, файлы и Workspace. Каждый вызов требует '
        'подтверждения, если не включён автономный агент; веб-поиск работает '
        'вместе с инструментами',
    'settings.effort': 'Глубина размышлений',
    'settings.effortLow': 'Низкая',
    'settings.effortHigh': 'Высокая',
    'settings.effortMax': 'Макс.',
    'settings.maxTokens': 'Лимит ответа',
    'settings.maxTokensHint':
        'Больше токенов — длиннее ответ и выше стоимость.',
    'settings.sectionAgent': 'Агент и лимиты',
    'settings.agentLimitsHint':
        'Лимиты одного запроса. Если агент упрётся в ограничение, он '
        'остановится и предложит отправить новое сообщение. Это защищает от '
        'зацикливания и больших счетов.',
    'settings.secretMode': 'Автономный агент',
    'settings.secretModeSubtitle':
        'Выполняет инструменты рабочей области без подтверждения.',
    'settings.secretModeWarningTitle': 'Включить автономного агента?',
    'settings.secretModeWarningBody':
        'ИИ может читать и искать файлы Workspace без подтверждения и '
        'передавать их содержимое выбранному API. Запись файлов, запуск кода '
        'и всё вне Workspace по-прежнему требуют разрешения. Используйте '
        'только в изолированной папке Workspace.',
    'settings.secretModeEnable': 'Включить',
    'settings.autonomousCodeRun': 'Запускать код без подтверждения',
    'settings.autonomousCodeRunSubtitle':
        'Python, JavaScript и Lua выполнятся без запроса. Код видит данные '
        'приложения — включайте осторожно.',
    'settings.codeRunWarningTitle': 'Запускать код без подтверждения?',
    'settings.codeRunWarningBody':
        'ИИ сможет запускать скрипты Workspace (Python, JavaScript, Lua) без '
        'вашего подтверждения. Скрипты выполняются с правами приложения, '
        'видят его файлы и сеть. Включайте только для доверенных задач и '
        'папок Workspace.',
    'settings.codeRunEnable': 'Разрешить запуск',
    'settings.autonomousScopeHint':
        'Без подтверждения разрешены только инструменты Workspace: список, '
        'чтение, поиск и библиотеки. Запись и перезапись файлов, сохранение '
        'в «Загрузки» и чтение файлов устройства всегда спрашивают разрешение.',
    'settings.allowWorkspacePackages': 'Установка пакетов агентом',
    'settings.allowWorkspacePackagesSubtitle':
        'Разрешить инструмент workspace_install_package. Только pure-Python '
        'пакеты с PyPI: в обычном режиме — с подтверждением, в автономном — '
        'только из allowlist.',
    'settings.agentSteps': 'Шагов инструментов',
    'settings.agentTokens': 'Токенов на запрос',
    'settings.agentCost': 'Стоимость на запрос',
    'settings.sectionPrompt': 'Системная инструкция',
    'settings.prompt': 'Инструкция для модели',
    'settings.promptOff': 'Отключена — без пользовательской инструкции',
    'settings.promptDefaultSuffix': ' · по умолчанию',
    'settings.promptHelp':
        'Инструкция отправляется модели перед каждым запросом. Метка '
        '{placeholder} заменится списком включённых инструментов. Если метки '
        'нет, список инструментов и сведения о режиме поиска добавляются в '
        'конце. Пустое поле отключает пользовательскую инструкцию; служебная '
        'подсказка об инструментах сохраняется.',
    'settings.promptHint': 'Ты — Ownkey Chat…',
    'settings.resetPrompt': 'Вернуть по умолчанию',
    'settings.promptSaved': 'Системная инструкция сохранена',
    'settings.promptDisabled': 'Системная инструкция отключена',
    'settings.promptRestored': 'Системная инструкция восстановлена',
    'settings.sectionAppearance': 'Оформление',
    'settings.themeSystem': 'Система',
    'settings.themeLight': 'Светлая',
    'settings.themeDark': 'Тёмная',
    'settings.themeOled': 'OLED',
    'settings.sectionLanguage': 'Язык',
    'settings.languageSystem': 'Система',
    'settings.languageRu': 'Русский',
    'settings.languageEn': 'English',
    'settings.sectionHaptics': 'Тактильная отдача и звук',
    'settings.haptics': 'Тактильная отдача',
    'settings.hapticsSubtitle': 'Короткая вибрация при действиях и ошибках',
    'settings.sounds': 'Звуки интерфейса',
    'settings.soundsSubtitle': 'Тихие системные звуки интерфейса',
    'settings.sectionCurrency': 'Валюта и курс',
    'settings.currencyRates': 'Курсы валют',
    'settings.rateUpdatedNow': 'Обновлено только что',
    'settings.rateUpdatedMinutes': 'Обновлено {n} мин назад',
    'settings.rateUpdatedHours': 'Обновлено {n} ч назад',
    'settings.rateUpdatedDays': 'Обновлено {n} дн назад',
    'settings.rateUpdatedDaysCount': 'Обновлено {count} {days} назад',
    'settings.day_one': 'день',
    'settings.day_few': 'дня',
    'settings.day_many': 'дней',
    'settings.chat_one': 'чат',
    'settings.chat_few': 'чата',
    'settings.chat_many': 'чатов',
    'settings.message_one': 'сообщение',
    'settings.message_few': 'сообщения',
    'settings.message_many': 'сообщений',
    'settings.photo_one': 'фото',
    'settings.photo_few': 'фото',
    'settings.photo_many': 'фото',
    'settings.rateFallback': 'Резервный курс, обновится при появлении сети',
    'settings.rateSource': 'Источник: {source}',
    'settings.refreshRate': 'Обновить курс',
    'settings.rateUpdated': 'Курс обновлён',
    'settings.rateUpdateFailed': 'Не удалось обновить курс',
    'settings.sectionAbout': 'О приложении',
    'settings.appTitle': 'Ownkey Chat — неофициальный клиент',
    'settings.legalese':
        'GPL-3.0. Неофициальный клиент DeepSeek. Не связан с DeepSeek.',
    'settings.version': 'Версия {version} ({build})',
    'settings.notAffiliated':
        'Не связан с DeepSeek и не поддерживается компанией DeepSeek.',
    'settings.aiTitle': 'Ответы генерирует ИИ',
    'settings.aiSubtitle':
        'Они могут быть неточными. Проверяйте важную информацию.',
    'settings.privacy': 'Политика конфиденциальности',
    'settings.privacySubtitle':
        'Что хранится на устройстве и что передаётся в DeepSeek',
    'settings.terms': 'Условия использования',
    'settings.termsSubtitle': 'Правила использования приложения',
    'settings.source': 'Исходный код',
    'settings.sourceSubtitle': 'GitHub · GPL-3.0',
    'settings.report': 'Сообщить о проблеме',
    'settings.reportSubtitle': 'GitHub Issues (публично)',
    'settings.license': 'Лицензия GPL-3.0',
    'settings.licenseSubtitle': 'Полный текст лицензии',
    'settings.licenses': 'Лицензии компонентов',
    'settings.licensesSubtitle':
        'Сторонние библиотеки с открытым исходным кодом',
    'settings.checkUpdates': 'Проверить обновления',
    'settings.checkingUpdates': 'Проверяю обновления…',
    'settings.updatesFromGitHub': 'Обновления скачиваются с GitHub',
    'settings.sectionBackground': 'Фоновая работа',
    'settings.backgroundWork': 'Работать в фоне',
    'settings.backgroundWorkSubtitle':
        'Держать процесс активным, пока генерируется ответ или выполняется '
        'скрипт',
    'settings.notifyOnComplete': 'Уведомлять о завершении',
    'settings.notifyOnCompleteSubtitle':
        'Показывать уведомление, когда ответ готов или произошла ошибка',
    'settings.backgroundHint':
        'Android может остановить приложение при сильной экономии батареи. '
        'Черновики ответов сохраняются в базе.',
    'settings.sectionData': 'Данные',
    'settings.exportAll': 'Экспорт всех чатов',
    'settings.exportAllSubtitle': 'JSON-файл со всей перепиской',
    'settings.import': 'Импорт чатов',
    'settings.importSubtitle':
        'JSON Ownkey Chat, .ownkey с паролем или ZIP DeepSeek',
    'settings.importUnsupported':
        'Поддерживаются только файлы .json, .zip и .ownkey.',
    'settings.exportEncrypted': 'Экспорт с паролем',
    'settings.exportEncryptedSubtitle':
        'Файл .ownkey, зашифрованный AES-256-GCM',
    'settings.lanSync': 'Синхронизация по Wi-Fi',
    'settings.lanSyncSubtitle':
        'Передать историю на другое устройство в той же сети',
    'settings.deleteAll': 'Удалить все чаты',
    'settings.deleteAllSubtitle':
        'Удалить всю историю и вложения с устройства безвозвратно',
    'settings.footer':
        'Ownkey Chat · GPL-3.0 · открытый исходный код\n'
        'Неофициальный клиент DeepSeek API · по умолчанию запросы идут '
        'напрямую в api.deepseek.com',
    'settings.sectionProviderModel': 'Провайдер и модель',
    'settings.provider': 'Провайдер',
    'settings.providerEnableHint':
        'Сторонние провайдеры отключены. Включите их в «Расширенных '
        'настройках».',
    'settings.keySubtitleProvider':
        'Хранится на устройстве, передаётся только на {host}',
    'settings.sectionExperimental': 'Экспериментальные функции',
    'settings.experimentalProviders': 'Сторонние провайдеры (бета)',
    'settings.experimentalProvidersSubtitle':
        'OpenRouter, SiliconFlow и пользовательские OpenAI-совместимые шлюзы. '
        'Только модели DeepSeek.',
    'providers.title': 'Провайдеры',
    'providers.deepseek': 'DeepSeek (официальный)',
    'providers.defaultBadge': 'По умолчанию',
    'providers.add': 'Добавить провайдера',
    'providers.securityHint':
        'Ключи хранятся на устройстве отдельно для каждого провайдера. Ключ '
        'DeepSeek не отправляется сторонним сервисам, а ключ стороннего '
        'провайдера — в DeepSeek.',
    'providers.experimentalHint':
        'Сторонние провайдеры — экспериментальная функция. Включите её в '
        '«Расширенных настройках».',
    'providers.keySet': 'Ключ сохранён',
    'providers.keyNotSet': 'Ключ не добавлен',
    'providers.apiKey': 'API-ключ',
    'providers.keyOptionalHint':
        'Можно оставить пустым и добавить позже на экране провайдера',
    'providers.keyReplaceOptionalHint':
        'Оставьте пустым, чтобы не менять сохранённый ключ',
    'providers.keySentWarning':
        'Ключ будет отправляться на указанный сервер: {url}. Используйте '
        'только доверенный шлюз.',
    'providers.sectionDefault': 'Провайдер по умолчанию',
    'providers.defaultHint':
        'Новые чаты будут использовать этого провайдера. Старые чаты '
        'сохраняют своего провайдера.',
    'providers.makeDefault': 'Сделать провайдером по умолчанию',
    'providers.isDefault': 'Этот провайдер используется для новых чатов',
    'providers.sectionModels': 'Модели DeepSeek',
    'providers.modelsHint':
        'Приложение использует два ID моделей. Укажите, как они называются у '
        'провайдера.',
    'providers.modelFlash': 'DeepSeek V4.1 Flash',
    'providers.modelPro': 'DeepSeek V4 Pro',
    'providers.modelMapped': 'ID у провайдера: {model}',
    'providers.resetModel': 'Значение профиля',
    'providers.pickModelTitle': 'Модель для {model}',
    'providers.manualModel': 'ID модели вручную',
    'providers.loadModels': 'Загрузить модели DeepSeek',
    'providers.modelsLoading': 'Загружаю список моделей…',
    'providers.modelsEmpty':
        'Провайдер не вернул модели DeepSeek. Введите ID вручную.',
    'providers.modelsFailed': 'Не удалось загрузить список моделей: {error}',
    'providers.sectionCapabilities': 'Возможности провайдера',
    'providers.capWebSearch': 'Веб-поиск',
    'providers.capFiles': 'Документы (Files API)',
    'providers.capImages': 'Изображения',
    'providers.capThinking': 'Размышления (thinking)',
    'providers.capReasoningObject': 'Размышления (reasoning)',
    'providers.capReasoningEffort': 'Глубина размышлений (reasoning_effort)',
    'providers.capEnableThinking': 'Размышления (enable_thinking)',
    'providers.capCache': 'Кэш токенов в usage',
    'providers.capStreamUsage': 'stream_options.include_usage',
    'providers.capAvailable': 'доступно',
    'providers.capUnavailable': 'недоступно',
    'providers.sectionConnection': 'Проверка соединения',
    'providers.testConnection': 'Проверить соединение',
    'providers.checking': 'Проверяю…',
    'providers.connectionOk': 'Соединение и ключ работают',
    'providers.connectionNoKey': 'Сначала добавьте API-ключ',
    'providers.saveUnverifiedBody':
        'Не удалось проверить ключ у провайдера. Сохранить его без проверки?',
    'providers.edit': 'Изменить',
    'providers.delete': 'Удалить провайдера',
    'providers.deleteTitle': 'Удалить провайдера?',
    'providers.deleteBody':
        'Профиль и сохранённый ключ {name} будут удалены. Чаты, созданные с '
        'этим провайдером, перестанут отправлять запросы.',
    'providers.addTitle': 'Новый провайдер',
    'providers.editTitle': 'Изменить провайдера',
    'providers.label': 'Название',
    'providers.labelHint': 'Например, «Мой шлюз»',
    'providers.labelRequired': 'Укажите название провайдера',
    'providers.keyInvalid':
        'API-ключ содержит недопустимые символы или слишком длинный',
    'providers.urlChangedKeyRequired':
        'Адрес провайдера изменён — введите API-ключ заново, чтобы старый '
        'ключ не ушёл на новый сервер',
    'providers.baseUrl': 'Базовый URL API',
    'providers.urlPrivate':
        'Локальные и приватные адреса (localhost, 127.0.0.1, 10.x, 192.168.x, '
        '::1) запрещены. Укажите публичный HTTPS-адрес.',
    'providers.baseUrlHint': 'https://example.com/v1',
    'providers.auth': 'Авторизация',
    'providers.authBearer': 'Bearer',
    'providers.authApiKey': 'Заголовок x-api-key',
    'providers.aliasesSection': 'Маппинг моделей',
    'providers.flashAlias': 'Быстрая модель (Flash)',
    'providers.proAlias': 'Сильная модель (Pro)',
    'providers.aliasHint': 'Например, deepseek/deepseek-chat',
    'providers.capabilitiesSection': 'Возможности API',
    'providers.capThinkingSubtitle': 'Отправлять thinking: {type}',
    'providers.capReasoningObjectSubtitle':
        'Отправлять reasoning: {enabled, effort} (OpenRouter, RouterAI)',
    'providers.capReasoningSubtitle': 'Отправлять reasoning_effort',
    'providers.capEnableThinkingSubtitle':
        'Отправлять enable_thinking (SiliconFlow)',
    'providers.capServerToolsSubtitle': 'Серверный поиск DeepSeek',
    'providers.capFilesSubtitle': 'Загрузка файлов через /files',
    'providers.capImageSubtitle': 'Передавать изображения (base64)',
    'providers.validateModels':
        'Проверять ключ через /models (иначе коротким запросом)',
    'providers.customWarning':
        'Сторонний сервер получит ваш API-ключ и историю запросов. Указывайте '
        'только HTTPS-адрес, которому доверяете.',
    'providers.urlEmpty': 'Укажите адрес API',
    'providers.urlInvalid': 'Некорректный адрес API',
    'providers.urlNotHttps': 'Нужен HTTPS-адрес',
    'providers.urlUserInfo': 'Адрес не должен содержать логин или пароль',
    'providers.urlHost': 'В адресе нет хоста',
    'providers.urlPort': 'Разрешён только стандартный порт 443',
    'providers.urlQuery': 'Адрес не должен содержать query или fragment',
    'providers.saved': 'Провайдер сохранён',
    'providers.deleted': 'Провайдер удалён',
    'providers.notFound': 'Провайдер не найден',
    'providers.aliasSaved': 'Маппинг моделей сохранён',
    'settings.exportTitle': 'Экспортировать все чаты?',
    'settings.exportBody':
        'В JSON-файле будет вся переписка и метаданные вложений. API-ключ в '
        'файл не попадает. Файл не шифруется приложением — храните его '
        'безопасно и не публикуйте.',
    'settings.export': 'Экспортировать',
    'settings.exportSubject': 'Ownkey Chat — экспорт чатов',
    'settings.exportFailed':
        'Не удалось экспортировать чаты. Попробуйте ещё раз.',
    'settings.importTitleZip': 'Импортировать архив DeepSeek?',
    'settings.importTitleJson': 'Импортировать чаты?',
    'settings.importBodyZip':
        'Из архива добавятся чаты, ветки и фотографии. Текущие чаты не '
        'изменятся; совпадающие чаты будут пропущены. Импортируйте только свой '
        'архив.',
    'settings.importBodyJson':
        'Чаты из файла добавятся к текущим. Существующие чаты не '
        'перезаписываются; совпадающие будут пропущены.',
    'settings.importAction': 'Импортировать',
    'settings.importFailed':
        'Не удалось импортировать. Проверьте, что это экспорт Ownkey Chat или '
        'DeepSeek.',
    'settings.importProgressTitle': 'Импорт чатов',
    'settings.importProcessed': 'Обработано {done} из {total}',
    'settings.importDone': 'Импорт завершён',
    'settings.importResultEmpty':
        'Новых чатов нет: возможно, они уже импортированы.',
    'settings.importSkipped':
        'Пропущено: {count} (уже в истории или с ошибкой).',
    'settings.importResult': 'Импортировано: {chats}, {messages}, {photos}.',
    'settings.importJsonCountZero':
        'Новых чатов нет: возможно, они уже есть в истории.',
    'settings.importJsonCount': 'Импортировано {count} {chats}.',
    'lan.title': 'Синхронизация по Wi-Fi',
    'lan.modeSend': 'Отправить',
    'lan.modeReceive': 'Принять',
    'lan.sendTitle': 'Передать историю',
    'lan.sendHint':
        'Выберите устройство в этой же Wi-Fi сети. Интернет не используется, '
        'данные шифруются.',
    'lan.receiveTitle': 'Принять историю',
    'lan.receiveHint':
        'Устройство-отправитель найдёт этот телефон автоматически. Перед '
        'передачей сверьте код на двух экранах.',
    'lan.searching': 'Ищу устройства…',
    'lan.noPeers':
        'Пока никого не видно. Откройте приём на втором устройстве и '
        'убедитесь, что оба телефона в одной Wi-Fi сети.',
    'lan.refresh': 'Искать снова',
    'lan.startReceive': 'Ждать устройство',
    'lan.waiting': 'Ожидаю подключения…',
    'lan.connecting': 'Подключаюсь к {name}…',
    'lan.codeTitle': 'Сверьте код',
    'lan.peerLabel': 'Устройство: {name}',
    'lan.codeBody':
        'На втором устройстве должны совпадать и код, и имя устройства. '
        'Если что-то различается — отмените передачу: возможно, подключился '
        'посторонний.',
    'lan.codeConfirm': 'Код совпал',
    'lan.codeDecline': 'Отменить',
    'lan.sending': 'Отправляю историю…',
    'lan.receiving': 'Получаю историю…',
    'lan.sent': 'Готово: импортировано {count} {chats}.',
    'lan.received': 'Готово: импортировано {count} {chats}.',
    'lan.declined': 'Передача отменена на одном из устройств.',
    'lan.timeout':
        'Не удалось соединиться. Проверьте Wi-Fi и попробуйте снова.',
    'lan.failed': 'Не удалось синхронизировать. Попробуйте ещё раз.',
    'lan.peerHint': 'Нажмите на устройство, чтобы передать историю.',
    'lan.secureHint':
        'Прямое соединение по локальной сети. Ключ выводится из одноразового '
        'обмена X25519, данные шифруются AES-256-GCM. Сервер в интернете не '
        'участвует.',
    'lan.passwordTitle': 'Пароль для .ownkey',
    'lan.passwordBody':
        'Пароль нужен для шифрования истории. Запомните его: без пароля файл '
        'не открыть.',
    'lan.password': 'Пароль',
    'lan.passwordConfirm': 'Повторите пароль',
    'lan.passwordToggle': 'Показать пароль',
    'lan.passwordEncrypt': 'Зашифровать',
    'lan.passwordDecrypt': 'Расшифровать',
    'lan.passwordMismatch': 'Пароли не совпадают',
    'lan.passwordShort': 'Пароль должен быть не короче {count} символов',
    'lan.wrongPassword': 'Неверный пароль или файл повреждён.',
    'lan.fileCorrupted': 'Файл повреждён или это не экспорт Ownkey.',
    'lan.fileTooLarge': 'Файл .ownkey слишком большой (максимум {max} МБ).',
    'lan.importPasswordTitle': 'Пароль от файла',
    'lan.importPasswordBody':
        'Введите пароль, которым был зашифрован .ownkey. Он не отправляется '
        'в интернет.',
    'lan.importTitle': 'Импортировать .ownkey?',
    'lan.importBody':
        'Файл будет расшифрован на этом устройстве. Чаты добавятся к текущим, '
        'совпадающие будут пропущены.',
    'lan.exportSubject': 'Ownkey — зашифрованная история',
    'settings.deleteAllTitle': 'Удалить все чаты?',
    'settings.deleteAllBody':
        'Все чаты и вложения приложения будут удалены безвозвратно. Ключ и '
        'настройки останутся. Файлы, сохранённые в «Загрузки/Ownkey», нужно '
        'удалить отдельно.',
    'settings.deleteAllConfirm': 'Удалить всё',
    'settings.latestVersion': 'Установлена последняя версия',

    // ------------------------------------------------------------- background
    'background.chatTitle': 'Ownkey Chat генерирует ответ…',
    'background.workspaceTitle': 'Ownkey Workspace выполняет скрипт…',
    'background.chatRunning': 'Ответ генерируется…',
    'background.workspaceRunning': 'Скрипт выполняется…',
    'background.completedTitle': 'Ответ готов',
    'background.scriptCompletedTitle': 'Скрипт завершён',
    'background.scriptFailedTitle': 'Скрипт завершился с ошибкой',
    'background.awaitingTitle': 'Нужно подтверждение',
    'background.awaitingBody': 'В чате «{title}» агент ждёт действия: {action}',
    'background.awaitingTool': 'подтверждение инструмента {name}',
    'background.failedTitle': 'Не удалось получить ответ',
    'background.permissionTitle': 'Уведомления о завершении',
    'background.permissionBody':
        'Разрешите уведомления, чтобы видеть прогресс генерации и узнать, '
        'когда ответ будет готов, даже если приложение свёрнуто.',
    'background.permissionAllow': 'Разрешить',

    // ----------------------------------------------------------------- update
    'update.title': 'Обновление {version}',
    'update.whatsNew': 'Что нового',
    'update.size': 'Размер: {size}',
    'update.mb': 'МБ',
    'update.downloading': 'Скачивание: {percent}%',
    'update.later': 'Позже',
    'update.downloadInstall': 'Скачать и установить',
    'update.cancel': 'Отмена',
    'update.verificationFailed':
        'Файл обновления не прошёл проверку. Скачайте его с GitHub Releases '
        'ещё раз.',
    'update.installerFailed':
        'Не удалось открыть установщик. Разрешите установку из этого '
        'приложения и повторите.',
    'update.downloadFailed':
        'Не удалось скачать обновление. Проверьте интернет и повторите.',
    'update.sourceNote':
        'APK скачивается с GitHub Releases. Перед установкой проверяются '
        'подпись и версия. Android может запросить разрешение на установку.',
    'update.checkFailed':
        'Не удалось проверить обновления. Проверьте подключение и повторите.',
    'update.githubError':
        'Не удалось проверить обновления. GitHub вернул ошибку.',
    'update.badResponse': 'GitHub вернул неожиданный ответ. Попробуйте позже.',
    'update.noVersion': 'Не удалось определить версию последнего релиза.',
    'update.noApk':
        'В последнем релизе нет подходящего APK. Проверьте GitHub Releases.',
    'update.apkTooBig':
        'APK обновления слишком большой. Скачайте его с GitHub Releases.',
    'update.latest': 'Установлена последняя версия',
    'update.available': 'Доступно обновление {version}',

    // ------------------------------------------------------------ API status
    'status.online': 'API работает штатно',
    'status.degraded': 'Серверы DeepSeek перегружены',
    'status.slow': 'DeepSeek отвечает медленно',
    'status.rateLimited': 'Слишком много запросов',
    'status.invalidKey': 'Проблема с API-ключом',
    'status.payment': 'Недостаточно средств',
    'status.forbidden': 'Доступ к API запрещён',
    'status.offline': 'Нет ответа от API',
    'status.noNetwork': 'Нет подключения к интернету',
    'status.unknown': 'Статус API неизвестен',
    'status.healthyDetail': 'Последний запрос прошёл успешно.',
    'status.latency': 'Ответ за {latency}.',
    'status.slowDetail':
        'Сервер отвечает медленно: последний ответ занял {latency}.',
    'status.slowNoLatency': 'Сервер отвечает медленно.',
    'status.rateDetail':
        'DeepSeek временно ограничивает частоту запросов. Подождите немного.',
    'status.unavailable':
        'Серверы DeepSeek перегружены. Ответ может занять больше времени.',
    'status.serverError': 'Ошибка на стороне DeepSeek. Попробуйте позже.',
    'status.timeout':
        'Сервер не ответил вовремя. Проверьте интернет и попробуйте ещё раз.',
    'status.connectionLost':
        'Нет ответа от API. Проверьте интернет или попробуйте позже.',
    'status.noInternetDetail': 'Проблема в подключении, а не в DeepSeek.',
    'status.invalidKeyDetail':
        'Ключ недействителен. Замените его в настройках.',
    'status.forbiddenDetail': 'Проверьте, что у ключа есть доступ к API.',
    'status.paymentDetail': 'Пополните баланс на platform.deepseek.com.',
    'status.unknownDetail': 'API ответил неожиданно. Попробуйте позже.',
    'status.checking': 'Проверяем подключение…',
    'status.semantics': 'Статус DeepSeek API: {title}',
    'status.providerSemantics': 'Статус API {provider}: {title}',
    'status.providerDegraded': '{provider} перегружен',
    'status.providerSlow': '{provider} отвечает медленно',
    'status.providerUnavailable': '{provider} временно недоступен',
    'status.providerServerError':
        'Ошибка на стороне {provider}. Попробуйте позже.',
    'status.providerPaymentDetail': 'Пополните баланс у провайдера {provider}.',
    'status.ms': '{value} мс',
    'status.seconds': '{value} с',

    // ------------------------------------------------------------- API errors
    'error.providerUnauthorized':
        'Провайдер {provider} отклонил API-ключ. Проверьте ключ и выбранного '
        'провайдера.',
    'error.providerModelUnavailable':
        'Модель недоступна у провайдера {provider} или неверный адрес API.',
    'error.providerServer':
        'Ошибка на стороне провайдера {provider}. Попробуйте ещё раз.',
    'error.providerUnavailable':
        'Провайдер {provider} перегружен. Попробуйте позже.',
    'error.badRequest':
        'DeepSeek отклонил запрос. Проверьте выбранную модель и лимит ответа.',
    'error.unauthorized':
        'Неверный API-ключ. Проверьте ключ и попробуйте снова.',
    'error.payment':
        'Недостаточно средств на балансе DeepSeek. Пополните баланс на '
        'platform.deepseek.com.',
    'error.forbidden':
        'Доступ запрещён. Проверьте права ключа в аккаунте DeepSeek.',
    'error.notFound':
        'Сервис DeepSeek изменился или временно недоступен. Проверьте '
        'обновления приложения.',
    'error.tooLarge':
        'Файл слишком большой для DeepSeek. Уменьшите файл и повторите.',
    'error.unprocessable':
        'DeepSeek не принял параметры запроса. Начните новый чат; если ошибка '
        'повторится, сообщите о проблеме через «Настройки → Сообщить о '
        'проблеме».',
    'error.rateLimit': 'Слишком много запросов. Подождите немного и повторите.',
    'error.server': 'Ошибка на стороне DeepSeek. Попробуйте ещё раз.',
    'error.unavailable': 'Сервер DeepSeek перегружен. Попробуйте позже.',
    'error.unknown': 'Ошибка DeepSeek (код {code}). Попробуйте ещё раз.',
    'error.noConnection':
        'Нет соединения с интернетом. Проверьте сеть и повторите.',
    'error.timeout': 'Сервер не ответил вовремя. Попробуйте ещё раз.',
    'error.tls':
        'Не удалось установить защищённое соединение. Попробуйте ещё раз.',
    'error.saveFailed':
        'Не удалось сохранить файл. Проверьте свободное место и разрешение на '
        'запись, затем повторите.',
    'error.fileTooLarge': 'Файл слишком большой. Уменьшите его и повторите.',
    'error.exportVersion':
        'Версия экспорта не поддерживается. Обновите приложение.',
    'error.corruptFile': 'Файл повреждён или имеет неподдерживаемый формат.',
    'error.generic': 'Не удалось выполнить действие. Попробуйте ещё раз.',

    // --------------------------------------------------------------- импорт
    'import.reading': 'Читаю архив…',
    'import.extracting': 'Распаковываю архив…',
    'import.dialogN': 'Импортирую чат {n} из {total}…',
    'import.dialogNamed': 'Импортирую «{title}»…',
    'import.doneN': 'Импортировано {done} из {total}',
    'import.zipTooLarge':
        'ZIP весит {size}, а поддерживается до {max}. Импортируйте архив '
        'меньшего размера.',
    'import.manifestTooLarge': 'manifest.json слишком большой: {size}.',
    'import.jsonTooLarge': 'JSON чата слишком большой: {size}.',
    'import.tooManyItems':
        'В файле слишком много диалогов, сообщений или вложений.',
    'import.jsonLimit':
        'JSON чата слишком большой: {size}. Поддерживается до {max}.',
    'import.unknownVersion': 'Неизвестная версия экспорта DeepSeek',
    'import.noManifest': 'В архиве нет manifest.json',
    'import.tooManyEntries':
        'В архиве {count} файлов, а поддерживается до {max}.',
    'import.entryTooLarge':
        'Файл «{name}» после распаковки весит {size}, а поддерживается до '
        '{max}.',
    'import.totalTooLarge':
        'Архив после распаковки занимает {size}, а поддерживается до {max}.',
    'import.noId': 'Нет id чата',
    'import.noMessages': 'Нет сообщений',
    'import.emptyDialog': 'Пустой чат',
    'import.importedError': 'Импортированный ответ с ошибкой',
    'import.unnamedFile': 'без имени',
    'import.importedChat': 'Импортированный чат',

    // ---------------------------------------------------------------- экспорт
    'export.you': 'Вы',
    'export.assistant': 'DeepSeek',
    'export.model': 'Модель: {model} · {date}',
    'export.attachments': 'Вложения: {names}',
    'export.usage': '> {tokens} {tokensLabel} · {cost} USD (оценка)',

    // ------------------------------------------------------------ системный
    'systemPrompt.off': 'Отключена — без пользовательской инструкции',
    'systemPrompt.toolsDisabled':
        'Инструменты сейчас отключены: у тебя нет доступа к веб-поиску, '
        'точному времени, калькулятору и файлам пользователя. Не выдумывай '
        'эти данные — честно скажи, что доступа нет, и при необходимости '
        'попроси пользователя включить нужный режим в настройках.',
  },
  'en': {
    // ---------------------------------------------------------------- main
    'main.errorTitle': "Couldn't open the app's local data.",
    'main.errorCode': 'Error code: DB-INIT',
    'main.errorBody':
        'Close and reopen the app. Do not clear app data: that will delete '
        'your history. If the error repeats, report it on GitHub Issues.',
    'main.report': 'Report a problem',

    // ---------------------------------------------------------------- common
    'app.title': 'Ownkey Chat',
    'common.cancel': 'Cancel',
    'common.save': 'Save',
    'common.delete': 'Delete',
    'common.deleteAll': 'Delete all',
    'common.retry': 'Retry',
    'common.continue': 'Continue',
    'common.close': 'Close',
    'common.loading': 'Loading…',
    'common.send': 'Send',
    'common.share': 'Share',
    'common.edit': 'Edit',
    'common.copy': 'Copy',
    'common.copied': 'Copied',
    'common.copyCode': 'Copy code',
    'common.codeCopied': 'Code copied',
    'common.model': 'Model',
    'common.settings': 'Settings',
    'common.newChat': 'New chat',
    'common.allChats': 'All chats',
    'common.more': 'More',
    'common.error': 'Error',
    'common.unknown': 'Unknown',
    'common.linkError': "Couldn't open the link. Check your connection.",
    'common.linkUnavailable': 'Link unavailable',
    'common.retryAction': "Couldn't complete the action. Try again.",
    'common.saveAnyway': 'Save anyway',
    'common.allow': 'Allow',
    'common.decline': 'Decline',
    'common.showAll': 'Show all ({count})',
    'common.collapse': 'Collapse',
    'common.sourceCode': 'Source code',
    'common.open': 'Open',
    'common.later': 'Later',

    // ------------------------------------------------------------- onboarding
    'onboarding.subtitle': 'Unofficial DeepSeek client with your API key',
    'onboarding.disclaimer': 'Not affiliated with or supported by DeepSeek.',
    'onboarding.apiKey': 'API key',
    'onboarding.keyHint': 'sk-...',
    'onboarding.showKey': 'Show key',
    'onboarding.hideKey': 'Hide key',
    'onboarding.insertKey': 'Paste your API key',
    'onboarding.validateStart': 'Validate and start',
    'onboarding.checking': 'Validating key…',
    'onboarding.skip': 'Continue without a key',
    'onboarding.skipHint':
        'You can add it later. Without a key, settings, themes and the '
        'workspace are available, but messages cannot be sent.',
    'onboarding.keyStorage':
        'Your key is stored on this device in Android secure storage and sent '
        'only to api.deepseek.com. The app talks to DeepSeek directly and has '
        'no backend.',
    'onboarding.cost':
        'Requests use your DeepSeek account balance at DeepSeek rates. AI '
        'answers can be inaccurate; verify important information.',
    'onboarding.createKey': 'Create an API key at platform.deepseek.com',
    'onboarding.privacy': 'Privacy policy',
    'onboarding.terms': 'Terms of use',
    'onboarding.checkFailed':
        "Couldn't validate the key. Check your connection and try again.",
    'onboarding.saveKeyTitle': 'Save key?',
    'onboarding.balanceWarning':
        'The key is valid, but DeepSeek reports insufficient balance. Save it '
        'anyway?',
    'onboarding.rateLimitWarning':
        'The key is valid, but DeepSeek is temporarily rate-limiting requests. '
        'Save it anyway?',
    'onboarding.networkWarning':
        "Couldn't validate the key without a connection. Save it unverified?",
    'onboarding.keySaved': 'Key saved',

    // ------------------------------------------------------------------- chat
    'chat.newChatTitle': 'New chat',
    'chat.notFound': 'Chat not found. It may have been deleted.',
    'chat.openHistoryFailed':
        "Couldn't open history. Check free space and try again.",
    'chat.createFailed': "Couldn't create a chat. Try again.",
    'chat.shareFailed': "Couldn't share the chat. Try again.",
    'chat.shareChat': 'Share current branch',
    'chat.shareChatShort': 'Share chat',
    'chat.menu': 'Chat actions',
    'chat.cost': 'Cost',
    'chat.usage': 'Chat usage',
    'chat.usageAllBranches': 'Includes all conversation branches.',
    'stats.title': 'Overall usage',
    'stats.subtitle': 'Tokens and money spent across all chats on this device.',
    'stats.open': 'Usage stats',
    'stats.chats': 'Chats with answers',
    'stats.responses': 'Answers',
    'stats.byModel': 'By model',
    'stats.empty': 'No usage data yet.',
    'stats.loadFailed': "Couldn't calculate the stats.",
    'common.refresh': 'Refresh',
    'workspace.open': 'Ownkey Workspace',
    'workspace.title': 'Ownkey Workspace',
    'workspace.newFile': 'New file',
    'workspace.nameHint': 'for example main.js or src/app.js',
    'workspace.rename': 'Rename',
    'workspace.delete': 'Delete',
    'workspace.deleteTitle': 'Delete file?',
    'workspace.deleteBody': 'The file “{name}” will be deleted permanently.',
    'workspace.loadFailed': "Couldn't open the workspace.",
    'workspace.operationFailed': "Couldn't complete the action.",
    'workspace.empty': 'Workspace is empty',
    'workspace.emptyHint':
        'Create a file — it stays on the device and is available to the agent.',
    'workspace.localHint': 'Files are stored locally in the app private folder and are not sent to DeepSeek until you ask the agent to work with them.',
    'workspace.saveFailed': "Couldn't save the file.",
    'workspace.unsavedTitle': 'Unsaved changes',
    'workspace.unsavedBody': 'Close the file without saving?',
    'workspace.discard': 'Close without saving',
    'workspace.unsaved': 'Unsaved',
    'workspace.run': 'Run',
    'workspace.running': 'Running…',
    'workspace.runResult': 'Run result',
    'workspace.runUnsupported':
        'This language is not supported yet. Available: {extensions}.',
    'workspace.runNoOutput': 'The code finished with no output.',
    'workspace.runDuration': '{ms} ms',
    'workspace.console': 'Run console',
    'workspace.consoleEmpty': 'No runs yet',
    'workspace.consoleEmptyHint': 'Run a .js, .py or .lua file from the editor or ask the agent to execute code.',
    'workspace.consoleClear': 'Clear history',
    'workspace.consoleCleared': 'Run history cleared',
    'workspace.consoleSourceEditor': 'Editor',
    'workspace.consoleSourceAgent': 'Agent',
    'workspace.consoleOk': 'Succeeded',
    'workspace.consoleFailed': 'Failed',
    'workspace.consoleTimedOut': 'Timed out',
    'workspace.consoleStopped': 'Stopped',
    'workspace.consoleLogs': 'Output lines: {count}',
    'workspace.interactiveTitle': 'Run',
    'workspace.interactiveRunning': 'Program is running',
    'workspace.interactiveStopping': 'Stopping…',
    'workspace.interactiveStopped': 'Stopped by user',
    'workspace.interactiveTimedOut': 'Time limit exceeded',
    'workspace.interactiveFinished': 'Program finished',
    'workspace.interactiveFailed': 'Program finished with an error',
    'workspace.interactiveStop': 'Stop',
    'workspace.interactiveSend': 'Send line',
    'workspace.interactiveInputHint': 'Input for the program…',
    'workspace.interactiveEmpty':
        'No output yet. If the program asks for input, type a line below.',
    'workspace.libraries': 'Python libraries',
    'workspace.librariesHint':
        'Bundled libraries are available in Python scripts offline. '
        'Installed packages are stored in the workspace and added on run.',
    'workspace.bundledTitle': 'Bundled libraries',
    'workspace.installedTitle': 'Installed in workspace',
    'workspace.installedEmpty':
        'No packages installed. The bundled libraries are usually enough.',
    'workspace.installPackage': 'Install package',
    'workspace.installTitle': 'Install a package from PyPI',
    'workspace.packageName': 'Package name',
    'workspace.packageNameHint': 'for example, six',
    'workspace.packageVersion': 'Version (optional)',
    'workspace.packageVersionHint': 'for example, 1.17.0',
    'workspace.installConfirmTitle': 'Install {package}?',
    'workspace.installConfirmBody':
        'A pure-Python package will be downloaded from PyPI and unpacked.\n\n'
        'The package code will run with the app permissions. '
        'Install only packages you trust.',
    'workspace.installAction': 'Install',
    'workspace.installing': 'Installing…',
    'workspace.installDone': 'Package {name} {version} installed',
    'workspace.nativeNote':
        'Native libraries (numpy, pandas, Pillow) are added only at APK build '
        'time. Runtime installation is not supported.',
    'workspace.pythonVersion': 'Python {version}',
    'workspace.libraryInstalledAt': 'Installed {date}',
    'workspace.librarySize': 'Size: {size}',
    'chat.welcomeTitle': 'How can I help?',
    'chat.thinkingOn': 'DeepThink is on — the model thinks before answering',
    'chat.thinkingOff': 'DeepThink is off — fast answers without reasoning',
    'chat.suggestion1': 'Explain quantum entanglement in simple terms',
    'chat.suggestion2': 'Make a one-week workout plan for a beginner',
    'chat.suggestion3': 'Help me fix a bug in Dart code',
    'chat.suggestion4': 'What should I consider when choosing a phone?',
    'chat.preparing': 'Preparing an answer…',
    'chat.thinking': 'Thinking…',
    'chat.searching': 'Searching the web…',
    'chat.stopped': 'Generation stopped',
    'chat.answerFailed': "Couldn't get a response",
    'chat.regenerate': 'Retry answer',
    'chat.retryAnswer': 'Retry answer',
    'chat.sources': 'Sources',
    'chat.source_one': 'source',
    'chat.source_few': 'sources',
    'chat.source_many': 'sources',
    'chat.previousBranch': 'Previous branch',
    'chat.nextBranch': 'Next branch',
    'chat.voiceInput': 'Voice input',
    'chat.stopRecording': 'Stop recording',
    'chat.attach': 'Attach',
    'chat.removeAttachment': 'Remove attachment',
    'chat.askHint': 'Ask anything…',
    'chat.effortLow': 'Low — faster',
    'chat.effortHigh': 'High — balanced',
    'chat.effortMax': 'Max — deeper',
    'chat.imageUsesFlash':
        'Images in this request will use DeepSeek V4.1 Flash.',
    'chat.searchUsesFlash':
        'Web search in this request will use DeepSeek V4.1 Flash.',
    'chat.voiceRationale':
        'Voice input needs microphone access. Audio is handled by the system '
        'speech recognition service; on some devices it may use the cloud.',
    'chat.voiceFailed': "Couldn't recognize speech",
    'chat.micPermission': 'Allow microphone access in app settings',
    'chat.micService':
        'Speech recognition is unavailable. Enable it in device settings.',
    'chat.micSetup':
        'Allow microphone access and check that speech recognition is enabled '
        'in device settings.',
    'chat.editMessage': 'Edit message',
    'chat.messageText': 'Message text',
    'chat.sendEdited': 'Send again',
    'chat.editEmpty': "The message can't be empty.",
    'chat.attachment': 'File or document',
    'chat.attachmentTypes': 'PDF, Word, PowerPoint, spreadsheets, text, books',
    'chat.attachmentNotice':
        'The selected file or photo will be uploaded to DeepSeek for '
        'processing.',
    'chat.photoGallery': 'Photo from gallery',
    'chat.takePhoto': 'Take a photo',
    'chat.fileTooBig': 'The file is too large for the model (512 KB max).',
    'chat.attachmentTooLarge':
        'The file "{name}" is {size}; the limit for this type is {max}.',
    'chat.attachmentUnsupported':
        'The file type "{name}" is not supported. Attach a PDF, Word, '
        'PowerPoint, spreadsheet, text, book or image.',
    'chat.attachmentNameTooLong':
        'The file name is too long. Shorten it to 512 bytes.',
    'chat.attachmentInvalidImage':
        'The file "{name}" does not look like an image of the declared format.',
    'chat.sendFileTitle': 'Send file to DeepSeek?',
    'chat.sendFileBody':
        'File "{name}" ({chars} characters). Up to 120,000 characters will be '
        'sent to the model.{truncated} Choose only a file you are willing to '
        'send.',
    'chat.fileTruncated':
        ' The file is longer than the limit; the rest will not be sent.',
    'chat.readFileFailed': "Couldn't read the file as text",
    'chat.pickPhotoFailed': "Couldn't pick a photo. Try again.",
    'chat.pickFileFailed': "Couldn't pick a file. Try again.",
    'chat.stop': 'Stop response',
    'chat.scrollToBottom': 'Jump to latest',
    'chat.uploading': 'Uploading file…',
    'chat.uploadWait': 'Wait for the file upload to finish.',
    'chat.resolveToolFirst': 'Allow or decline the tool request first.',
    'chat.keyMissing': 'No API key. Open Settings and add one.',
    'chat.addKeyTitle': 'Add API key',
    'chat.sendDeferredTitle': 'Key added',
    'chat.sendDeferredBody': 'Send the saved message now?',
    'chat.autonomousBanner': 'Autonomous agent is on',
    'chat.autonomousDisable': 'Turn off',
    'chat.toolAutoApproved': 'Auto-approved by agent',
    'chat.uploadFailed':
        "Couldn't upload the file. Check its size and your connection.",
    'chat.loadFailed':
        "Couldn't load the chat. Go back to the list and open it again.",
    'chat.loadEarlier': 'Load earlier messages',
    'chat.sendFailed': "Couldn't send the message. Try again.",
    'chat.responseSaveFailed': 'The response arrived but could not be saved.',
    'chat.errorSaveFailed': "Couldn't save the request error.",
    'chat.connectionLost': 'Connection lost. Try again.',
    'chat.requestFailed': "Couldn't send the request. Try again.",
    'chat.toolGone':
        'The tool request is no longer available. Return to the chat list and '
        'open it again.',
    'chat.toolCallGone': 'The tool request is no longer available.',
    'chat.lengthWarning':
        'The answer was cut off at the response limit. Increase it in Settings '
        'or ask to continue.',
    'chat.filterWarning':
        "The answer was stopped by DeepSeek's content filter. Rephrase your "
        'request.',
    'chat.usageInput': 'Input tokens',
    'chat.usageOutput': 'Output tokens',
    'chat.usageCache': 'From cache',
    'chat.usageTotal': 'Total',
    'chat.usageCost': 'Cost',
    'chat.usageDisclaimer':
        'All responses in this chat are counted, including regenerated ones. '
        'Estimated from the DeepSeek price list dated {date}, including peak '
        'hours; this is not an official DeepSeek invoice. Exchange rates '
        'refresh automatically.',
    'chat.copy': 'Copy',
    'chat.edit': 'Edit',
    'chat.speak': 'Read aloud',
    'chat.stopSpeaking': 'Stop',
    'chat.thinkingPanel': 'Reasoning',
    'chat.thinkingActive': 'Thinking…',
    'chat.toolPanel': 'Web search',
    'chat.toolSources': 'Web search · {count} {sources}',
    'chat.toolSearch': 'Web search',
    'chat.toolStep': 'Search step',
    'chat.toolFailed': 'Failed: {title}',
    'chat.toolFind': '"{pattern}" on page',
    'chat.toolRequest': 'Tool request',
    'chat.tool': 'Tool',
    'chat.toolRunning': 'Running…',
    'chat.toolWait': 'Wait for the current response to finish.',
    'chat.toolTime': 'Get current date and time',
    'chat.toolCalculate': 'Calculate expression: {expression}',
    'chat.toolReadFile': 'Read a file from this device',
    'chat.toolSaveFile': 'Save file {name} ({count} {chars})',
    'chat.toolWorkspaceList': 'List workspace files',
    'chat.toolWorkspaceRead': 'Read file {path}',
    'chat.toolWorkspaceSearch': 'Search “{query}” in the workspace',
    'chat.toolWorkspaceWrite': 'Write file {path} ({count} {chars})',
    'chat.toolWorkspaceRun': 'Run script {path}',
    'chat.toolWorkspacePackages': 'Check Python libraries in the workspace',
    'chat.toolWorkspaceInstallPackage':
        'Install package {name} in the workspace',
    'chat.toolWebSearch': 'Search the web: {query}',
    'chat.toolReadUrl': 'Open link: {url}',
    'chat.workspaceInstallBody':
        'The package {package} will be downloaded from PyPI and unpacked into '
        'the workspace.\n\nThe package code will run with the app permissions. '
        'Install only packages you trust.',
    'chat.workspaceWriteBody':
        'A file in the private Ownkey workspace will be created or '
        'overwritten.\n\n{preview}',
    'chat.workspaceRunPreviewMissing': 'File not found: the run will fail.',
    'chat.workspaceRunPreviewEmpty': 'The file is empty.',
    'chat.workspaceRunPreviewMore': '…and {count} more lines',
    'chat.workspaceDiffNew': 'New file - will be created:',
    'chat.workspaceDiffUnchanged': 'The file contents will not change.',
    'chat.toolUnknown': 'Unknown tool',
    'chat.unknownModel': 'Unknown model',
    'chat.providerMissing':
        'The provider for this chat was not found. Create a new chat or add '
        'the provider in settings.',
    'chat.attachmentsUnsupportedProvider':
        'This provider does not support attachments.',
    'chat.documentsUnsupportedProvider':
        'This provider does not support documents — only images can be '
        'attached.',
    'chat.attachmentNoticeProvider':
        'Only images can be attached with this provider. Documents require '
        'the DeepSeek Files API.',
    'chat.usageDisclaimerProvider':
        'Includes all answers in the conversation, including regenerated '
        'ones. Cost is an estimate based on official DeepSeek pricing from '
        '{date}; the provider tariff may differ. Exchange rates update '
        'automatically.',
    'chat.multipleModels': 'Multiple models',
    'chat.toolCall': 'Tool call',
    'chat.toolReadWarning':
        'The selected file will be read by the app and sent to DeepSeek. '
        'Choose only a file you are willing to send.',
    'chat.toolReasonEmpty':
        'The model is asking you to choose a file. {warning}',
    'chat.toolReason':
        'Model explanation (not an instruction): "{reason}"\n{warning}',
    'chat.toolSaveBody':
        'The full text will be written ({count} {chars}). The file will be '
        'saved to Downloads/Ownkey on Android 10+ or the app folder on '
        'Android 9 and below.\n\n{preview}',
    'chat.toolUnknownName': 'Unknown tool: {name}',
    'chat.agentStepLimit':
        'The agent stopped: the limit of {steps} steps per request was '
        'reached. Send a new message to continue.',
    'chat.agentCostLimit':
        'The agent stopped: the cost limit per request was reached. '
        'Send a new message to continue.',
    'chat.agentTokenLimit':
        'The agent stopped: the limit of {tokens} tokens per request was '
        'reached. Send a new message to continue.',
    'tool.now': 'It is',
    'tool.timezone': '(device time zone).',
    'tool.emptyExpression': 'Empty expression',
    'tool.calculateSyntax':
        "Couldn't evaluate the expression. Check the syntax.",
    'tool.calculateFailed': "Couldn't evaluate the expression.",
    'tool.noFile': 'The user did not choose a file',
    'tool.emptyFile': 'Nothing to save: the file is empty',
    'tool.fileContent': 'File {name}:\n{text}',
    'tool.saved': 'Saved: {path} ({count} {chars})',
    'tool.workspaceUnavailable': 'The workspace is unavailable.',
    'tool.workspaceEmpty': 'The workspace is empty.',
    'tool.workspaceFiles': 'Workspace files:\n{files}',
    'tool.workspaceContent': 'File {path}:\n{text}',
    'tool.workspacePathRequired': 'No file path provided.',
    'tool.workspaceQueryRequired': 'No search query provided.',
    'tool.workspaceReadFailed': "Couldn't read a workspace file.",
    'tool.workspaceWriteFailed': "Couldn't write a workspace file.",
    'tool.workspaceNoMatches': 'No matches found.',
    'tool.workspaceMatches': 'Found {count} matches:\n{matches}',
    'tool.workspaceSaved': 'Saved: {path} ({count} {chars})',
    'tool.workspaceRunUnsupported':
        'Only .js, .mjs, .cjs, .py and .lua files can be run.',
    'tool.workspaceRunFailed': "Couldn't run the script.",
    'tool.workspaceNoOutput': 'The code finished with no output.',
    'tool.workspaceRunOk': 'Ran {path} ({ms} ms).\n\nOutput:\n{logs}',
    'tool.workspaceRunResult':
        'Ran {path} ({ms} ms).\n\nOutput:\n{logs}\n\nError:\n{error}',
    'tool.workspacePackages':
        'Python {python}.\n\nBundled libraries:\n{bundled}\n\n'
        'Packages installed in the workspace:\n{installed}\n\n'
        'Native libraries require a separate APK build.',
    'tool.workspacePackagesNone': 'None yet.',
    'tool.workspaceInstallDisabled':
        'Agent package installation is disabled in settings.',
    'tool.workspacePackageNameRequired': 'No package name provided.',
    'tool.workspacePackageInstalled':
        'Package installed in the workspace: {name} {version}',
    'tool.packageInvalidName':
        'Invalid package name. Only Latin letters, digits, dots, hyphens and '
        'underscores are allowed.',
    'tool.packageInvalidVersion': 'Invalid package version.',
    'tool.packageNotFound': 'Package or version not found on PyPI.',
    'tool.packageNetwork':
        "Couldn't reach PyPI. Check the internet connection and try again.",
    'tool.packageNoPureWheel':
        'This package has no pure-Python wheel (py3-none-any). Installing '
        'source distributions is not supported.',
    'tool.packageNativeUnsupported':
        'This is a native library. It requires an APK build with that library '
        'and cannot be installed in the workspace.',
    'tool.packageHasDependencies':
        'The package has dependencies: {deps}. Install packages without '
        'dependencies; popular libraries are bundled or require a build.',
    'tool.packageChecksum':
        "The downloaded file checksum doesn't match PyPI. Installation "
        'cancelled.',
    'tool.packageTooLarge':
        'The package is too large: the 25 MB download (or 50 MB unpacked) '
        'limit was exceeded.',
    'tool.packageArchiveUnsafe':
        'The package archive is unsafe: invalid paths, links or corrupted '
        'data were found.',
    'tool.packageUntrustedUrl':
        'The download URL does not point to a PyPI server. Installation '
        'cancelled.',
    'tool.packageTooMany': 'The limit of 20 installed packages was reached.',
    'tool.packageTotalSize':
        'The total size limit of installed packages (50 MB) was exceeded.',
    'tool.packageBrokenLock':
        'The installed packages lock file is corrupted. Remove packages via '
        'Workspace or recreate .ownkey/packages.json.',
    'tool.packageNotAllowlisted':
        'Installing this package is blocked in autonomous mode. It is not in '
        'the pinned allowlist.',
    'tool.packageVersionNotAllowed':
        'Only the pinned version of this package is allowed in autonomous '
        'mode.',
    'tool.packageFailed': "Couldn't install the package.",
    'tool.webSearchQueryRequired': 'No search query provided.',
    'tool.webSearchUrlInvalid': 'Provide a valid http:// or https:// URL.',
    'tool.webSearchFailed': "Couldn't complete the web search.",
    'tool.webSearchEmpty': 'The search returned no result.',
    'tool.webSearchSources': 'Sources:',
    'chat.toolNoAnswer': 'The user did not respond to the tool request.',
    'chat.toolDenied': 'The user denied the tool call.',
    'chat.fileNameQuoted': '"{name}"',
    'chat.characters': 'characters',
    'chat.character': 'character',
    'chat.charactersFew': 'characters',
    'chat.chars_one': 'character',
    'chat.chars_few': 'characters',
    'chat.chars_many': 'characters',
    'chat.token': 'token',
    'chat.tokensFew': 'tokens',
    'chat.tokensMany': 'tokens',
    'chat.tokens_one': 'token',
    'chat.tokens_few': 'tokens',
    'chat.tokens_many': 'tokens',
    'chat.dateToday': 'today',
    'chat.dateYesterday': 'yesterday',

    // ----------------------------------------------------------------- drawer
    'chats.searchHint': 'Search chats',
    'chats.empty': 'No chats yet',
    'chats.noResults': 'Nothing found',
    'chats.rename': 'Rename',
    'chats.pin': 'Pin',
    'chats.unpin': 'Unpin',
    'chats.delete': 'Delete',
    'chats.renameTitle': 'Rename chat',
    'chats.nameHint': 'Name',
    'chats.deleteTitle': 'Delete chat?',
    'chats.deleteBody':
        'The chat, all its branches and attachments will be permanently '
        'deleted from this device.',
    'chats.keySettings': 'Key and settings',
    'chats.keyMissing': 'No API key',
    'chats.keyMissingHint': 'Add one to send messages',
    'chats.addKey': 'Add',
    'chats.actions': 'Chat actions',
    'chats.clearSearch': 'Clear search',
    'chats.newChat': 'New chat',
    'chats.draft': 'Draft',

    // --------------------------------------------------------------- settings
    'settings.title': 'Settings',
    'settings.advanced': 'Advanced settings',
    'settings.advancedSummary':
        'DeepThink: {effort} · tools: {tools} · limit: {limit}',
    'settings.enabled': 'on',
    'settings.disabled': 'off',
    'settings.updateAvailable': 'Update {version} available',
    'settings.updateAvailableSubtitle': 'Tap to download and install',
    'settings.sectionApiKey': 'API key',
    'settings.keyNotSet': 'No key',
    'settings.keySubtitle': 'Stored on this device, sent only to DeepSeek',
    'settings.replaceKey': 'Replace key',
    'settings.addKey': 'Add key',
    'settings.saveKeyAction': 'Validate and save',
    'settings.newKeyTitle': 'New API key',
    'settings.keySaved': 'Key saved',
    'settings.deleteKeyTitle': 'Delete key?',
    'settings.deleteKeyBody':
        "Without a key the app can't send requests or open chats. Your history "
        'stays in the encrypted database; enter an API key to see it again.',
    'settings.sectionModel': 'Model, reasoning and tools',
    'settings.modelDefaults':
        'Model, DeepThink and effort apply to new chats. Tools and the response '
        'limit apply to all chats.',
    'settings.modelFlash': 'DeepSeek V4.1 Flash',
    'settings.modelFlashSubtitle': 'Fast, supports photos and files',
    'settings.modelPro': 'DeepSeek V4 Pro',
    'settings.modelProSubtitle': 'Stronger on complex tasks, no photos',
    'settings.thinkingDefault': 'DeepThink by default',
    'settings.thinkingSubtitle': 'The model reasons before answering',
    'settings.tools': 'Tools',
    'settings.toolsSubtitle':
        'Time, calculator, files and Workspace. Each call requires confirmation '
        'unless the autonomous agent is enabled; web search works together '
        'with tools',
    'settings.effort': 'Reasoning effort',
    'settings.effortLow': 'Low',
    'settings.effortHigh': 'High',
    'settings.effortMax': 'Max',
    'settings.maxTokens': 'Response limit',
    'settings.maxTokensHint':
        'More tokens mean a longer answer and a higher cost.',
    'settings.sectionAgent': 'Agent and limits',
    'settings.agentLimitsHint':
        'Limits for a single request. If the agent hits one, it stops and '
        'asks you to send a new message. This protects against loops and '
        'unexpected charges.',
    'settings.secretMode': 'Autonomous agent',
    'settings.secretModeSubtitle': 'Runs workspace tools without confirmation.',
    'settings.secretModeWarningTitle': 'Enable autonomous agent?',
    'settings.secretModeWarningBody':
        'The AI can read and search Workspace files without confirmation and '
        'send their contents to the selected API. Writing files, running code '
        'and anything outside Workspace still require approval. Use it only '
        'in an isolated Workspace folder.',
    'settings.secretModeEnable': 'Enable',
    'settings.autonomousCodeRun': 'Run code without confirmation',
    'settings.autonomousCodeRunSubtitle':
        'Python, JavaScript and Lua will run without asking. Code can see app '
        'data — enable with care.',
    'settings.codeRunWarningTitle': 'Run code without confirmation?',
    'settings.codeRunWarningBody':
        'The AI will be able to run Workspace scripts (Python, JavaScript, '
        'Lua) without asking you. Scripts run with the app permissions and can '
        'access app files and the network. Enable only for trusted tasks and '
        'Workspace folders.',
    'settings.codeRunEnable': 'Allow code execution',
    'settings.autonomousScopeHint':
        'Only Workspace tools are auto-approved: list, read, search and '
        'packages. Writing or overwriting files, saving to Downloads and '
        'reading device files always ask for permission.',
    'settings.allowWorkspacePackages': 'Agent package installation',
    'settings.allowWorkspacePackagesSubtitle':
        'Allow the workspace_install_package tool. Pure-Python packages from '
        'PyPI only: with confirmation normally, or from the allowlist in '
        'autonomous mode.',
    'settings.agentSteps': 'Tool steps',
    'settings.agentTokens': 'Tokens per request',
    'settings.agentCost': 'Cost per request',
    'settings.sectionPrompt': 'System instruction',
    'settings.prompt': 'Model instruction',
    'settings.promptOff': 'Off — no custom instruction',
    'settings.promptDefaultSuffix': ' · default',
    'settings.promptHelp':
        'The instruction is sent before every request. The {placeholder} '
        'marker is replaced with the enabled tools. Without the marker, the '
        'tool list and web-search note are appended at the end. An empty field '
        'disables your instruction; the service tool note is kept.',
    'settings.promptHint': 'You are Ownkey Chat…',
    'settings.resetPrompt': 'Restore default',
    'settings.promptSaved': 'System instruction saved',
    'settings.promptDisabled': 'System instruction disabled',
    'settings.promptRestored': 'System instruction restored',
    'settings.sectionAppearance': 'Appearance',
    'settings.themeSystem': 'System',
    'settings.themeLight': 'Light',
    'settings.themeDark': 'Dark',
    'settings.themeOled': 'OLED',
    'settings.sectionLanguage': 'Language',
    'settings.languageSystem': 'System',
    'settings.languageRu': 'Русский',
    'settings.languageEn': 'English',
    'settings.sectionHaptics': 'Haptics and sound',
    'settings.haptics': 'Haptics',
    'settings.hapticsSubtitle': 'Short vibration for actions and errors',
    'settings.sounds': 'Interface sounds',
    'settings.soundsSubtitle': 'Quiet system interface sounds',
    'settings.sectionCurrency': 'Currency and rates',
    'settings.currencyRates': 'Exchange rates',
    'settings.rateUpdatedNow': 'Updated just now',
    'settings.rateUpdatedMinutes': 'Updated {n} min ago',
    'settings.rateUpdatedHours': 'Updated {n} h ago',
    'settings.rateUpdatedDays': 'Updated {n} d ago',
    'settings.rateUpdatedDaysCount': 'Updated {count} {days} ago',
    'settings.day_one': 'day',
    'settings.day_few': 'days',
    'settings.day_many': 'days',
    'settings.chat_one': 'chat',
    'settings.chat_few': 'chats',
    'settings.chat_many': 'chats',
    'settings.message_one': 'message',
    'settings.message_few': 'messages',
    'settings.message_many': 'messages',
    'settings.photo_one': 'photo',
    'settings.photo_few': 'photos',
    'settings.photo_many': 'photos',
    'settings.rateFallback':
        'Fallback rate; it will refresh when the network is available',
    'settings.rateSource': 'Source: {source}',
    'settings.refreshRate': 'Refresh rate',
    'settings.rateUpdated': 'Rate updated',
    'settings.rateUpdateFailed': "Couldn't refresh the rate",
    'settings.sectionAbout': 'About',
    'settings.appTitle': 'Ownkey Chat — unofficial client',
    'settings.legalese':
        'GPL-3.0. Unofficial DeepSeek client. Not affiliated with DeepSeek.',
    'settings.version': 'Version {version} ({build})',
    'settings.notAffiliated': 'Not affiliated with or supported by DeepSeek.',
    'settings.aiTitle': 'AI-generated answers',
    'settings.aiSubtitle':
        'They can be inaccurate. Verify important information.',
    'settings.privacy': 'Privacy policy',
    'settings.privacySubtitle':
        'What is stored on the device and what is sent to DeepSeek',
    'settings.terms': 'Terms of use',
    'settings.termsSubtitle': 'Rules for using the app',
    'settings.source': 'Source code',
    'settings.sourceSubtitle': 'GitHub · GPL-3.0',
    'settings.report': 'Report a problem',
    'settings.reportSubtitle': 'GitHub Issues (public)',
    'settings.license': 'GPL-3.0 license',
    'settings.licenseSubtitle': 'Full license text',
    'settings.licenses': 'Component licenses',
    'settings.licensesSubtitle': 'Third-party open-source libraries',
    'settings.checkUpdates': 'Check for updates',
    'settings.checkingUpdates': 'Checking for updates…',
    'settings.updatesFromGitHub': 'Updates are downloaded from GitHub',
    'settings.sectionBackground': 'Background work',
    'settings.backgroundWork': 'Work in the background',
    'settings.backgroundWorkSubtitle':
        'Keep the process active while a response or script is running',
    'settings.notifyOnComplete': 'Notify on completion',
    'settings.notifyOnCompleteSubtitle':
        'Show a notification when a response is ready or fails',
    'settings.backgroundHint':
        'Android may still stop the app under aggressive battery saving. '
        'Response drafts are saved in the database.',
    'settings.sectionData': 'Data',
    'settings.exportAll': 'Export all chats',
    'settings.exportAllSubtitle': 'JSON file with all conversations',
    'settings.import': 'Import chats',
    'settings.importSubtitle':
        'Ownkey Chat JSON, password-protected .ownkey or DeepSeek ZIP',
    'settings.importUnsupported':
        'Only .json, .zip and .ownkey files are supported.',
    'settings.exportEncrypted': 'Encrypted export',
    'settings.exportEncryptedSubtitle':
        'A .ownkey file encrypted with AES-256-GCM',
    'settings.lanSync': 'Wi-Fi sync',
    'settings.lanSyncSubtitle':
        'Send your history to another device on the same network',
    'settings.deleteAll': 'Delete all chats',
    'settings.deleteAllSubtitle':
        'Permanently delete all history and attachments from this device',
    'settings.footer':
        'Ownkey Chat · GPL-3.0 · open source\n'
        'Unofficial DeepSeek API client · by default requests go directly to '
        'api.deepseek.com',
    'settings.sectionProviderModel': 'Provider and model',
    'settings.provider': 'Provider',
    'settings.providerEnableHint':
        'Third-party providers are disabled. Enable them in Advanced settings.',
    'settings.keySubtitleProvider':
        'Stored on this device, sent only to {host}',
    'settings.sectionExperimental': 'Experimental features',
    'settings.experimentalProviders': 'Third-party providers (beta)',
    'settings.experimentalProvidersSubtitle':
        'OpenRouter, SiliconFlow and custom OpenAI-compatible gateways. '
        'DeepSeek models only.',
    'providers.title': 'Providers',
    'providers.deepseek': 'DeepSeek (official)',
    'providers.defaultBadge': 'Default',
    'providers.add': 'Add provider',
    'providers.securityHint':
        'Keys are stored on the device separately for each provider. The '
        'DeepSeek key is never sent to third-party services, and a third-party '
        'key is never sent to DeepSeek.',
    'providers.experimentalHint':
        'Third-party providers are an experimental feature. Enable it in '
        'Advanced settings.',
    'providers.keySet': 'Key saved',
    'providers.keyNotSet': 'No key',
    'providers.apiKey': 'API key',
    'providers.keyOptionalHint':
        'You can leave it empty and add it later on the provider screen',
    'providers.keyReplaceOptionalHint': 'Leave empty to keep the saved key',
    'providers.keySentWarning':
        'The key will be sent to this server: {url}. Use only a gateway you '
        'trust.',
    'providers.sectionDefault': 'Default provider',
    'providers.defaultHint':
        'New chats will use this provider. Existing chats keep their provider.',
    'providers.makeDefault': 'Make default provider',
    'providers.isDefault': 'This provider is used for new chats',
    'providers.sectionModels': 'DeepSeek models',
    'providers.modelsHint':
        'The app uses two model IDs. Set how they are named at this provider.',
    'providers.modelFlash': 'DeepSeek V4.1 Flash',
    'providers.modelPro': 'DeepSeek V4 Pro',
    'providers.modelMapped': 'Provider model ID: {model}',
    'providers.resetModel': 'Profile default',
    'providers.pickModelTitle': 'Model for {model}',
    'providers.manualModel': 'Model ID manually',
    'providers.loadModels': 'Load DeepSeek models',
    'providers.modelsLoading': 'Loading models…',
    'providers.modelsEmpty':
        'The provider returned no DeepSeek models. Enter the ID manually.',
    'providers.modelsFailed': 'Could not load models: {error}',
    'providers.sectionCapabilities': 'Provider capabilities',
    'providers.capWebSearch': 'Web search',
    'providers.capFiles': 'Documents (Files API)',
    'providers.capImages': 'Images',
    'providers.capThinking': 'Reasoning (thinking)',
    'providers.capReasoningObject': 'Reasoning (reasoning)',
    'providers.capReasoningEffort': 'Reasoning effort (reasoning_effort)',
    'providers.capEnableThinking': 'Reasoning (enable_thinking)',
    'providers.capCache': 'Cache tokens in usage',
    'providers.capStreamUsage': 'stream_options.include_usage',
    'providers.capAvailable': 'available',
    'providers.capUnavailable': 'unavailable',
    'providers.sectionConnection': 'Connection check',
    'providers.testConnection': 'Test connection',
    'providers.checking': 'Checking…',
    'providers.connectionOk': 'Connection and key work',
    'providers.connectionNoKey': 'Add an API key first',
    'providers.saveUnverifiedBody': 'Could not validate the key at the provider. Save it without validation?',
    'providers.edit': 'Edit',
    'providers.delete': 'Delete provider',
    'providers.deleteTitle': 'Delete provider?',
    'providers.deleteBody':
        'The profile and saved key for {name} will be deleted. Chats created '
        'with this provider will no longer be able to send requests.',
    'providers.addTitle': 'New provider',
    'providers.editTitle': 'Edit provider',
    'providers.label': 'Name',
    'providers.labelHint': 'For example, "My gateway"',
    'providers.labelRequired': 'Enter a provider name',
    'providers.keyInvalid':
        'The API key contains invalid characters or is too long',
    'providers.urlChangedKeyRequired':
        'The provider URL changed — enter the API key again so the old key '
        'is not sent to the new server',
    'providers.baseUrl': 'API base URL',
    'providers.urlPrivate':
        'Local and private addresses (localhost, 127.0.0.1, 10.x, 192.168.x, '
        '::1) are not allowed. Use a public HTTPS address.',
    'providers.baseUrlHint': 'https://example.com/v1',
    'providers.auth': 'Authentication',
    'providers.authBearer': 'Bearer',
    'providers.authApiKey': 'x-api-key header',
    'providers.aliasesSection': 'Model mapping',
    'providers.flashAlias': 'Fast model (Flash)',
    'providers.proAlias': 'Strong model (Pro)',
    'providers.aliasHint': 'For example, deepseek/deepseek-chat',
    'providers.capabilitiesSection': 'API capabilities',
    'providers.capThinkingSubtitle': 'Send thinking: {type}',
    'providers.capReasoningObjectSubtitle':
        'Send reasoning: {enabled, effort} (OpenRouter, RouterAI)',
    'providers.capReasoningSubtitle': 'Send reasoning_effort',
    'providers.capEnableThinkingSubtitle': 'Send enable_thinking (SiliconFlow)',
    'providers.capServerToolsSubtitle': 'DeepSeek server-side search',
    'providers.capFilesSubtitle': 'Upload files via /files',
    'providers.capImageSubtitle': 'Send images (base64)',
    'providers.validateModels':
        'Validate the key via /models (otherwise with a short request)',
    'providers.customWarning':
        'A third-party server will receive your API key and request history. '
        'Use only an HTTPS address you trust.',
    'providers.urlEmpty': 'Enter the API URL',
    'providers.urlInvalid': 'Invalid API URL',
    'providers.urlNotHttps': 'An HTTPS URL is required',
    'providers.urlUserInfo': 'The URL must not contain a username or password',
    'providers.urlHost': 'The URL has no host',
    'providers.urlPort': 'Only the standard port 443 is allowed',
    'providers.urlQuery': 'The URL must not contain a query or fragment',
    'providers.saved': 'Provider saved',
    'providers.deleted': 'Provider deleted',
    'providers.notFound': 'Provider not found',
    'providers.aliasSaved': 'Model mapping saved',
    'settings.exportTitle': 'Export all chats?',
    'settings.exportBody':
        'The JSON file will contain all conversations and attachment '
        'metadata. Your API key is not included. The file is not encrypted by '
        "the app — store it safely and don't publish it.",
    'settings.export': 'Export',
    'settings.exportSubject': 'Ownkey Chat — chat export',
    'settings.exportFailed': "Couldn't export chats. Try again.",
    'settings.importTitleZip': 'Import DeepSeek archive?',
    'settings.importTitleJson': 'Import chats?',
    'settings.importBodyZip':
        'The archive will add chats, branches and photos. Current chats will '
        "not change; duplicates will be skipped. Import only your own archive.",
    'settings.importBodyJson':
        'Chats from the file will be added to the current ones. Existing '
        'chats are never overwritten; duplicates will be skipped.',
    'settings.importAction': 'Import',
    'settings.importFailed':
        "Couldn't import. Make sure this is an Ownkey Chat or DeepSeek export.",
    'settings.importProgressTitle': 'Importing chats',
    'settings.importProcessed': 'Processed {done} of {total}',
    'settings.importDone': 'Import complete',
    'settings.importResultEmpty': 'No new chats: they may already be imported.',
    'settings.importSkipped':
        'Skipped: {count} (already in history or damaged).',
    'settings.importResult': 'Imported: {chats}, {messages}, {photos}.',
    'settings.importJsonCountZero':
        'No new chats: they may already be in your history.',
    'settings.importJsonCount': 'Imported {count} {chats}.',
    'lan.title': 'Wi-Fi sync',
    'lan.modeSend': 'Send',
    'lan.modeReceive': 'Receive',
    'lan.sendTitle': 'Send history',
    'lan.sendHint':
        'Pick a device on the same Wi-Fi network. No internet is used and '
        'all data is encrypted.',
    'lan.receiveTitle': 'Receive history',
    'lan.receiveHint':
        'The sending device will find this phone automatically. Compare the '
        'code on both screens before transferring.',
    'lan.searching': 'Looking for devices…',
    'lan.noPeers':
        'No devices yet. Start receiving on the other device and make sure '
        'both phones are on the same Wi-Fi network.',
    'lan.refresh': 'Search again',
    'lan.startReceive': 'Wait for a device',
    'lan.waiting': 'Waiting for a connection…',
    'lan.connecting': 'Connecting to {name}…',
    'lan.codeTitle': 'Compare the code',
    'lan.peerLabel': 'Device: {name}',
    'lan.codeBody':
        'Both the code and the device name must match on the other device. '
        'If anything differs, cancel: someone else may be connecting.',
    'lan.codeConfirm': 'Codes match',
    'lan.codeDecline': 'Cancel',
    'lan.sending': 'Sending history…',
    'lan.receiving': 'Receiving history…',
    'lan.sent': 'Done: imported {count} {chats}.',
    'lan.received': 'Done: imported {count} {chats}.',
    'lan.declined': 'The transfer was cancelled on one of the devices.',
    'lan.timeout': "Couldn't connect. Check Wi-Fi and try again.",
    'lan.failed': "Couldn't sync. Try again.",
    'lan.peerHint': 'Tap a device to send your history.',
    'lan.secureHint':
        'A direct local-network connection. The key comes from a one-time '
        'X25519 exchange and data is encrypted with AES-256-GCM. No internet '
        'server is involved.',
    'lan.passwordTitle': 'Password for .ownkey',
    'lan.passwordBody':
        'The password encrypts your history. Remember it: the file cannot be '
        'opened without it.',
    'lan.password': 'Password',
    'lan.passwordConfirm': 'Repeat password',
    'lan.passwordToggle': 'Show password',
    'lan.passwordEncrypt': 'Encrypt',
    'lan.passwordDecrypt': 'Decrypt',
    'lan.passwordMismatch': 'The passwords do not match',
    'lan.passwordShort': 'The password must be at least {count} characters',
    'lan.wrongPassword': 'Wrong password or corrupted file.',
    'lan.fileCorrupted': 'The file is corrupted or not an Ownkey export.',
    'lan.fileTooLarge': 'The .ownkey file is too large (maximum {max} MB).',
    'lan.importPasswordTitle': 'File password',
    'lan.importPasswordBody':
        'Enter the password used to encrypt the .ownkey file. It is never sent '
        'to the internet.',
    'lan.importTitle': 'Import .ownkey?',
    'lan.importBody':
        'The file will be decrypted on this device. Chats are added to the '
        'current history; duplicates are skipped.',
    'lan.exportSubject': 'Ownkey — encrypted history',
    'settings.deleteAllTitle': 'Delete all chats?',
    'settings.deleteAllBody':
        'All chats and app attachments will be permanently deleted. Your key '
        'and settings will remain. Files saved to Downloads/Ownkey must be '
        'deleted separately.',
    'settings.deleteAllConfirm': 'Delete all',
    'settings.latestVersion': "You're on the latest version",

    // ------------------------------------------------------------- background
    'background.chatTitle': 'Ownkey Chat is generating a response…',
    'background.workspaceTitle': 'Ownkey Workspace is running a script…',
    'background.chatRunning': 'Generating a response…',
    'background.workspaceRunning': 'Script is running…',
    'background.completedTitle': 'Response ready',
    'background.scriptCompletedTitle': 'Script finished',
    'background.scriptFailedTitle': 'Script failed',
    'background.awaitingTitle': 'Confirmation needed',
    'background.awaitingBody':
        'In «{title}» the agent is waiting for: {action}',
    'background.awaitingTool': 'confirmation of {name}',
    'background.failedTitle': 'Request failed',
    'background.permissionTitle': 'Completion notifications',
    'background.permissionBody':
        'Allow notifications to see generation progress and know when a '
        'response is ready, even when the app is in the background.',
    'background.permissionAllow': 'Allow',

    // ----------------------------------------------------------------- update
    'update.title': 'Update {version}',
    'update.whatsNew': "What's new",
    'update.size': 'Size: {size}',
    'update.mb': 'MB',
    'update.downloading': 'Downloading: {percent}%',
    'update.later': 'Later',
    'update.downloadInstall': 'Download and install',
    'update.cancel': 'Cancel',
    'update.verificationFailed':
        'The update file failed verification. Download it again from GitHub '
        'Releases.',
    'update.installerFailed':
        "Couldn't open the installer. Allow installation from this app and "
        'try again.',
    'update.downloadFailed':
        "Couldn't download the update. Check your connection and try again.",
    'update.sourceNote':
        'The APK is downloaded from GitHub Releases. Its signature and version '
        'are verified before installation. Android may ask for install '
        'permission.',
    'update.checkFailed':
        "Couldn't check for updates. Check your connection and try again.",
    'update.githubError':
        "Couldn't check for updates. GitHub returned an error.",
    'update.badResponse':
        'GitHub returned an unexpected response. Try again later.',
    'update.noVersion': "Couldn't determine the latest release version.",
    'update.noApk':
        'The latest release has no suitable APK. Check GitHub Releases.',
    'update.apkTooBig':
        'The update APK is too large. Download it from GitHub Releases.',
    'update.latest': "You're on the latest version",
    'update.available': 'Update {version} available',

    // ------------------------------------------------------------ API status
    'status.online': 'API is healthy',
    'status.degraded': 'DeepSeek is under load',
    'status.slow': 'DeepSeek is responding slowly',
    'status.rateLimited': 'Too many requests',
    'status.invalidKey': 'API key problem',
    'status.payment': 'Insufficient balance',
    'status.forbidden': 'API access denied',
    'status.offline': 'No response from the API',
    'status.noNetwork': 'No internet connection',
    'status.unknown': 'API status unknown',
    'status.healthyDetail': 'The last request succeeded.',
    'status.latency': 'Responded in {latency}.',
    'status.slowDetail':
        'The server is responding slowly: the last response took {latency}.',
    'status.slowNoLatency': 'The server is responding slowly.',
    'status.rateDetail':
        'DeepSeek is temporarily rate-limiting requests. Wait a moment.',
    'status.unavailable':
        'DeepSeek servers are under load. Responses may take longer.',
    'status.serverError': 'DeepSeek-side error. Try again later.',
    'status.timeout':
        "The server didn't respond in time. Check your connection and try "
        'again.',
    'status.connectionLost':
        'No response from the API. Check your connection or try again later.',
    'status.noInternetDetail': 'The problem is your connection, not DeepSeek.',
    'status.invalidKeyDetail': 'The key is invalid. Replace it in Settings.',
    'status.forbiddenDetail': 'Check that the key has API access.',
    'status.paymentDetail': 'Top up your balance at platform.deepseek.com.',
    'status.unknownDetail':
        'The API returned an unexpected response. Try again later.',
    'status.checking': 'Checking connection…',
    'status.semantics': 'DeepSeek API status: {title}',
    'status.providerSemantics': '{provider} API status: {title}',
    'status.providerDegraded': '{provider} is under load',
    'status.providerSlow': '{provider} is responding slowly',
    'status.providerUnavailable': '{provider} is temporarily unavailable',
    'status.providerServerError': '{provider}-side error. Try again later.',
    'status.providerPaymentDetail': 'Top up your balance at {provider}.',
    'status.ms': '{value} ms',
    'status.seconds': '{value} s',

    // ------------------------------------------------------------- API errors
    'error.providerUnauthorized':
        'Provider {provider} rejected the API key. Check the key and the '
        'selected provider.',
    'error.providerModelUnavailable':
        'The model is unavailable at provider {provider}, or the API address '
        'is invalid.',
    'error.providerServer':
        'Provider {provider} returned a server error. Try again.',
    'error.providerUnavailable':
        'Provider {provider} is overloaded. Try again later.',
    'error.badRequest':
        'DeepSeek rejected the request. Check the selected model and response '
        'limit.',
    'error.unauthorized': 'Invalid API key. Check it and try again.',
    'error.payment':
        'Insufficient DeepSeek balance. Top up at platform.deepseek.com.',
    'error.forbidden':
        "Access denied. Check the key's permissions in your DeepSeek account.",
    'error.notFound':
        'The DeepSeek service changed or is temporarily unavailable. Check '
        'for app updates.',
    'error.tooLarge':
        'The file is too large for DeepSeek. Reduce it and try again.',
    'error.unprocessable':
        'DeepSeek rejected the request parameters. Start a new chat; if it '
        'happens again, report it via Settings → Report a problem.',
    'error.rateLimit': 'Too many requests. Wait a moment and try again.',
    'error.server': 'DeepSeek-side error. Try again.',
    'error.unavailable': 'DeepSeek is overloaded. Try again later.',
    'error.unknown': 'DeepSeek error (code {code}). Try again.',
    'error.noConnection':
        'No internet connection. Check your network and try again.',
    'error.timeout': "The server didn't respond in time. Try again.",
    'error.tls': "Couldn't establish a secure connection. Try again.",
    'error.saveFailed':
        "Couldn't save the file. Check free space and write permission, then "
        'try again.',
    'error.fileTooLarge': 'The file is too large. Reduce it and try again.',
    'error.exportVersion':
        "This export version isn't supported. Update the app.",
    'error.corruptFile': 'The file is damaged or has an unsupported format.',
    'error.generic': "Couldn't complete the action. Try again.",

    // --------------------------------------------------------------- import
    'import.reading': 'Reading archive…',
    'import.extracting': 'Extracting archive…',
    'import.dialogN': 'Importing chat {n} of {total}…',
    'import.dialogNamed': 'Importing "{title}"…',
    'import.doneN': 'Imported {done} of {total}',
    'import.zipTooLarge':
        'ZIP is {size}; the limit is {max}. Import a smaller archive.',
    'import.manifestTooLarge': 'manifest.json is too large: {size}.',
    'import.jsonTooLarge': 'Chat JSON is too large: {size}.',
    'import.tooManyItems':
        'The file contains too many chats, messages or attachments.',
    'import.jsonLimit': 'Chat JSON is too large: {size}. The limit is {max}.',
    'import.unknownVersion': 'Unknown DeepSeek export version',
    'import.noManifest': 'The archive has no manifest.json',
    'import.tooManyEntries':
        'The archive has {count} files; the limit is {max}.',
    'import.entryTooLarge':
        'File "{name}" is {size} unpacked; the limit is {max}.',
    'import.totalTooLarge':
        'The archive is {size} unpacked; the limit is {max}.',
    'import.noId': 'Chat has no id',
    'import.noMessages': 'No messages',
    'import.emptyDialog': 'Empty chat',
    'import.importedError': 'Imported response with an error',
    'import.unnamedFile': 'unnamed',
    'import.importedChat': 'Imported chat',

    // ---------------------------------------------------------------- export
    'export.you': 'You',
    'export.assistant': 'DeepSeek',
    'export.model': 'Model: {model} · {date}',
    'export.attachments': 'Attachments: {names}',
    'export.usage': '> {tokens} {tokensLabel} · {cost} USD (estimate)',

    // ------------------------------------------------------------ system
    'systemPrompt.off': 'Off — no custom instruction',
    'systemPrompt.toolsDisabled':
        'Tools are currently disabled: you have no access to web search, the '
        "exact time, the calculator, or the user's files. Don't make up this "
        'data — say honestly that you have no access and, if needed, ask the '
        'user to enable the relevant mode in settings.',
  },
};

@visibleForTesting
Map<String, Map<String, String>> get debugAppStrings => _strings;
