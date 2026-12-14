# Архитектура Ownkey Chat

Android-приложение (minSdk 24, targetSdk 36) на Flutter для работы с DeepSeek API по собственному ключу. Серверной части нет: всё состояние хранится на устройстве, сеть используется только для запросов к выбранному провайдеру, курсов валют, обновлений и явной установки Python-пакетов.

## Стек

| Слой | Технологии |
|---|---|
| UI | Flutter 3.50 / Dart 3.14, Material 3, `flutter_riverpod` |
| Локальные данные | `sqflite_sqlcipher` (SQLCipher, FTS5), `shared_preferences` |
| Секреты | `flutter_secure_storage` (Android Keystore) |
| Сеть | `http`, собственный SSE-парсер, HTTPS-only для провайдеров и обновлений |
| Криптография | `cryptography`: Argon2id / PBKDF2, AES-256-GCM, X25519, HKDF |
| Workspace | `flutter_js` (QuickJS), `serious_python` (CPython 3.14), `lua_dardo_plus` (Lua 5.3), `archive` |
| UI-контент | `flutter_markdown_plus`, `flutter_math_fork`, `markdown` |
| Файлы и медиа | `file_picker`, `image_picker`, `path_provider`, `share_plus`, `open_filex` |
| Голос и звук | `speech_to_text`, `flutter_tts`, `audioplayers` |
| Синхронизация | `bonsoir` (mDNS), TCP-сокеты, X25519 + AES-256-GCM |
| Обновления | `package_info_plus`, GitHub Releases API, нативная проверка APK в `MainActivity` |

## Структура кода

```text
lib/
  main.dart
  app/                 оболочка, темы, адаптивная вёрстка, сервисы
  core/
    api/               ChatProvider, ProviderRegistry, DeepSeek API, SSE
    background/        foreground-сервис и локальные уведомления
    billing/           тарифы DeepSeek, пиковые часы, валюты
    db/                AppDatabase (схема v12), ChatRepository
    export/            JSON/Markdown, DeepSeek ZIP, `.ownkey`, санитайзеры
    files/             правила вложений
    legal/             ссылки на документы
    models/            доменные модели
    network/           безопасное открытие внешних ссылок
    storage/           KeyStore, настройки, вложения, загрузки, кэш
    sync/              LAN-протокол, криптография, сервис синхронизации
    tools/             клиентские инструменты и allowlist агента
    update/            проверка GitHub Releases, скачивание, проверка APK
    workspace/         WorkspaceService, раннеры, пакеты, история запусков
  features/
    onboarding/        ввод ключа и «Продолжить без ключа»
    chats/             история, поиск, статистика
    chat/              экран чата, контроллер стрима, виджеты
    settings/          базовые и расширенные настройки, провайдеры
    workspace/         файловый браузер, редактор, консоль, библиотеки
    sync/              экран синхронизации по Wi-Fi
    update/            диалог обновления
  l10n/                строки RU / EN
```

Принцип: `features/` владеют экранами и контроллерами, `core/` не зависит от UI. Сервисы создаются в `app/app_services.dart`.

## Данные

### SQLCipher

Файл `ownkey.db` шифруется SQLCipher; ключ базы хранится в Android Keystore. Схема версии 12:

- `conversations`: `id`, `title`, `title_auto`, `model`, `provider_id`, `thinking`, `effort`, `web_search`, `pinned`, `preview`, `draft_text`, `current_message_id`, временные метки.
- `messages`: дерево веток (`parent_id`, `variant`, `active`), `role`, `content`, `reasoning`, `status`, `error`, `attachments_json`, `blocks_json`, `citations_json`, `usage_json`, `tool_calls_json`, `tool_results_json`, `seq`, `created_at`.
- `messages_fts` и `conversations_fts`: полнотекстовый поиск FTS5 с LIKE-fallback.

Неотправленные черновики хранятся в `conversations.draft_text`. Старые plaintext-базы один раз мигрируют в зашифрованный файл с recovery-механизмом.

### Остальное хранилище

- `provider_key_<id>` в `flutter_secure_storage` — API-ключи провайдеров; legacy `deepseek_api_key` переносится в `provider_key_deepseek` при первом чтении. Там же ключ базы данных.
- `shared_preferences` — несекретные настройки (`AppSettings`), кэш курсов валют, время проверки обновлений.
- Приватная папка приложения — `ownkey_workspace`, `imported_images`, временные экспорты; кэш обновлений — `cache/updates`.
- `Downloads/Ownkey` на Android 10+ — файлы, сохранённые инструментом `save_file`.

## Запрос и провайдеры

`ProviderRegistry` объединяет встроенные профили (`deepseek`, `openrouter`, `siliconflow`) и пользовательские HTTPS-шлюзы из настроек. Каждый `ChatProvider` содержит:

- `baseUrl`, пути chat/models, способ авторизации (`Authorization: Bearer` или `x-api-key`);
- матрицу возможностей: `thinking`, `reasoning`, `reasoning_effort`, `enable_thinking`, серверные tools, Files API, баланс, изображения, кэш-токены, `stream_options`;
- маппинг моделей DeepSeek (`deepseek-flash`, `deepseek-v4-pro`) и переопределения пользователя.

Провайдер фиксируется за чатом при создании. Запросы идут через `DeepSeekApi`:

- SSE-стрим `POST /chat/completions` с `stream_options.include_usage`, где это поддерживается;
- DeepThink передаётся явно включённым или выключенным (`thinking`, `reasoning`, `enable_thinking` или `reasoning_effort: none` в зависимости от возможностей);
- серверные инструменты (`deepseek_web_search`, `deepseek_read_url`) доступны только официальному DeepSeek и не смешиваются с клиентскими tools в одном запросе; при включённых инструментах веб-поиск выполняется клиентскими `web_search` / `read_url` отдельным запросом к DeepSeek; без инструментов используются серверные `deepseek_web_search` / `deepseek_read_url`;
- сырые `server_tool_calls` и `reasoning_content` сохраняются и возвращаются в следующих ходах;
- документы загружаются через `POST /files` только для провайдеров с Files API; изображения без Files API могут уходить как base64 `image_url`.

Клиентские инструменты (`get_current_time`, калькулятор, `read_local_file`, `save_file`, `workspace_*`) выполняются в цикле агента с лимитами шагов, токенов и стоимости на ход. Каждый вызов по умолчанию требует подтверждения; автономный режим описан в [WORKSPACE.md](WORKSPACE.md).

## Стоимость

`lib/core/billing/billing.dart` хранит версию тарифной таблицы DeepSeek и цены за 1M токенов (вход из кэша / вход без кэша / выход). Пиковые часы — 01:00–04:00 и 06:00–10:00 UTC по будням, кроме праздников Китая; вне пика применяется коэффициент 0.5. `usage` из финального чанка сохраняется в сообщении вместе с оценкой; валюта отображения — RUB, USD, CNY или EUR. Курсы обновляются раз в сутки с `open.er-api.com`, зеркал `currency-api` и Банка России, с резервной таблицей.

## Workspace

Файлы лежат в `ownkey_workspace`, служебный `.ownkey` скрыт. `WorkspaceService` проверяет канонические пути, symlink, квоты (32 МБ / 2000 файлов) и лимиты чтения/записи/поиска. Раннеры:

- JavaScript — QuickJS в отдельном изоляте, лимит памяти 32 МБ, без сети и файлов;
- Python — встроенный CPython 3.14, рабочий каталог Workspace, доступ к встроенным и установленным pure-Python пакетам;
- Lua — Lua 5.3 на Dart с урезанной песочницей.

Интерактивные сессии поддерживают stdin/stdout, ограничены 2 МБ вывода и 30 минутами. Подробно — в [WORKSPACE.md](WORKSPACE.md).

## Экспорт, импорт и синхронизация

- JSON/Markdown — локальные файлы через системное меню «Поделиться».
- `.ownkey` — Argon2id (v2) или PBKDF2 (чтение v1) + AES-256-GCM.
- DeepSeek ZIP — потоковая распаковка до 1 ГБ с preflight каталога и лимитами.
- LAN — mDNS `_ownkey._tcp`, TCP, X25519, восьмизначный SAS, AES-256-GCM-кадры с AAD и anti-replay.

Подробно — в [SYNC.md](SYNC.md).

## Фон, уведомления и обновления

Длительная генерация и запуск скриптов Workspace удерживают foreground-сервис `BackgroundRunService` (`dataSync`) с прогресс-уведомлением; завершение или ошибка показывают локальное уведомление, тап открывает нужный чат. Разрешение `POST_NOTIFICATIONS` запрашивается на Android 13+, сервис и `PendingIntent` не экспортируются.

`UpdateService` раз в сутки (с экспоненциальным интервалом после ошибок) проверяет `GET /repos/hoiz1668/deepseek-client/releases/latest`, сверяет версию, allowlist URL GitHub и SHA-256 digest. APK скачивается в `cache/updates` с лимитом 200 МБ; перед установкой `MainActivity.verifyApk` проверяет package id, совпадение сертификата подписи и строго больший `versionCode`.

## Сборка и проверка

- Release: только `arm64-v8a`, обязательная release-подпись (без fallback на debug), Python-рантайм и `requests`-стек упаковываются заранее. Инструкции — в [SETUP.md](SETUP.md) и [WORKSPACE.md](WORKSPACE.md).
- CI: `flutter analyze --no-fatal-infos`, `flutter test`, debug-сборка, `gitleaks`, `osv-scanner`, Dependabot.
- Тесты: `test/` (unit/widget, 256 тестов), `integration_test/large_chat_seed_test.dart` (большой чат на устройстве).
- Безопасность и остаточные риски — в [SECURITY.md](SECURITY.md).
