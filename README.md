# Ownkey Chat

**Неофициальный Android-клиент DeepSeek API на вашем ключе.**

Ownkey Chat отправляет запросы напрямую в `api.deepseek.com`: без аккаунта, собственного сервера и телеметрии. API-ключ хранится на устройстве в Android Keystore, история чатов — в зашифрованной базе SQLCipher. Опционально в расширенных настройках включаются сторонние OpenAI-совместимые провайдеры (OpenRouter, SiliconFlow или собственный HTTPS-шлюз) — только для моделей DeepSeek и с отдельным ключом для каждого провайдера.

[![CI](https://github.com/hoiz1668/deepseek-client/actions/workflows/ci.yml/badge.svg)](https://github.com/hoiz1668/deepseek-client/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/hoiz1668/deepseek-client?display_name=tag&sort=semver)](https://github.com/hoiz1668/deepseek-client/releases/latest)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Android%2024%2B-3ddc84.svg)](https://developer.android.com)
[![Flutter](https://img.shields.io/badge/Flutter-3.50-02569B.svg)](https://flutter.dev)

<p align="center">
  <img src="docs/screenshots/01-new-chat.png" width="220" alt="Новый чат с подсказками">
  <img src="docs/screenshots/02-settings-dark.png" width="220" alt="Настройки в OLED-теме">
  <img src="docs/screenshots/03-settings-light.png" width="220" alt="Настройки в светлой теме">
</p>
<p align="center">
  <img src="docs/screenshots/04-usage.png" width="220" alt="Токены и стоимость чата">
  <img src="docs/screenshots/05-attachments.png" width="340" alt="Меню вложений">
</p>
<p align="center">
  <img src="docs/screenshots/06-tablet-adaptive.png" width="520" alt="Двухпанельный режим на планшете">
</p>
<p align="center">
  <img src="docs/screenshots/07-export.png" width="520" alt="Экспорт и импорт истории">
</p>

## Возможности

- **Чат и DeepThink.** Потоковые ответы моделей DeepSeek, размышления в сворачиваемой панели, глубина `low` / `high` / `max`, ветки сообщений и черновики, которые переживают перезапуск.
- **Большие чаты.** Постраничная загрузка истории без смены позиции чтения, мгновенный переход к последнему сообщению, поиск по истории, закрепление и статистика.
- **Веб-поиск с цитатами.** Инструменты `deepseek_web_search` / `deepseek_read_url` (или `web_search` / `read_url` при включённых локальных инструментах), карточки поиска, список источников и ссылки-цитаты. Веб-поиск работает вместе с Workspace.
- **Файлы и фото.** PDF, Word, PowerPoint, таблицы, текст и изображения. Вложения проверяются на устройстве до отправки.
- **Отрисовка.** Markdown, таблицы, код с копированием и формулы LaTeX.
- **Стоимость и лимиты.** Оценка токенов и стоимости каждого ответа по тарифам DeepSeek с учётом пиковых часов, сводка по всем чатам, валюты RUB / USD / CNY / EUR, лимиты шагов, токенов и бюджета агентного хода.
- **Ownkey Workspace.** Приватная папка с браузером файлов, редактором, консолью запусков и интерактивным вводом. Агент умеет читать, искать, писать и запускать файлы с подтверждением и полным preview; запись всегда подтверждается.
- **Три локальных рантайма.** JavaScript (QuickJS), Python 3.14 (CPython) и Lua 5.3 (чистый Dart). В APK встроены `requests`, `certifi`, `urllib3`, `idna` и `charset-normalizer`; pure-Python пакеты можно опционально установить из PyPI в Workspace с проверкой версии и SHA-256.
- **Автономный агент.** Отключаемый режим, в котором инструменты чтения/поиска Workspace выполняются без диалогов; запуск кода (`workspace_run`) включается отдельно, запись файлов не автоматизируется.
- **Сторонние провайдеры (бета).** Только модели DeepSeek. Провайдер закрепляется за чатом, ключи хранятся раздельно (`provider_key_<id>`), неподдерживаемые функции скрываются матрицей возможностей.
- **Экспорт, импорт и синхронизация.** Markdown, JSON, шифрованный `.ownkey` (Argon2id + AES-256-GCM), импорт DeepSeek ZIP до 1 ГБ и передача истории по Wi-Fi (X25519, AES-256-GCM, 8-значный код сверки).
- **Интерфейс.** Тёмная, OLED и светлая темы, адаптивный двухпанельный режим для планшетов, RU / EN, системные голосовой ввод и TTS, звуки и тактильная отдача, фоновая работа с уведомлениями, тихая проверка обновлений через GitHub Releases.

## Установка

1. Скачайте последний `ownkey-*.apk` из [GitHub Releases](https://github.com/hoiz1668/deepseek-client/releases/latest).
2. Разрешите установку из неизвестных источников для файлового менеджера.
3. Откройте приложение, вставьте API-ключ DeepSeek и нажмите «Проверить и начать». Ключ можно добавить позже — без него доступны настройки, темы и Workspace.

> **Переход с DeepChat 2.x.** Ownkey Chat 3.x и новее использует новый package id `io.github.hoiz1668.ownkey` и не обновляет старое приложение автоматически. Экспортируйте историю в DeepChat (**Настройки → Экспорт в JSON**) и импортируйте её в Ownkey Chat (**Настройки → Импорт**). API-ключ потребуется ввести заново.

Ключ проверяется через `GET /models` и хранится только на устройстве. Обновления приходят через GitHub Releases: приложение тихо проверяет последний релиз и предлагает установить более новую версию.

## Документация

| Документ | Содержание |
|---|---|
| [Архитектура](docs/ARCHITECTURE.md) | Стек, слои, данные, поток запроса и релизы |
| [Ownkey Workspace](docs/WORKSPACE.md) | Файлы, агентские инструменты, рантаймы и Python-пакеты |
| [Экспорт и синхронизация](docs/SYNC.md) | Формат `.ownkey`, LAN-передача и проверка безопасности |
| [Безопасность](docs/SECURITY.md) | Модель угроз, меры защиты, остаточные риски и CI |
| [Сборка и окружение](docs/SETUP.md) | Подготовка Windows-окружения, сборка и тесты |
| [Проверка релизного APK](docs/SIGNING.md) | Сертификат, fingerprint и правила установки |
| [Сравнение с аналогами](docs/COMPARISON.md) | Позиционирование Ownkey Chat на декабрь 2026 |
| [Бренд](docs/BRAND.md) | Название, палитра, контрасты и иконка |
| [Магазин приложений](docs/STORE_LISTING.md) | Черновик описания и безопасность данных для Google Play |
| [История изменений](CHANGELOG.md) | Все релизы проекта |

## Сборка из исходников

Нужны Flutter 3.50+, JDK 17, Android SDK 36 и Python 3 для упаковки `serious_python`. Перед любой Android-сборкой упакуйте Python-рантайм и зависимости из `python_app/requirements.txt`.

Windows, release-сборка:

```powershell
flutter pub get
.\tool\build_android_release.ps1
```

Linux / macOS:

```bash
export SERIOUS_PYTHON_VERSION=3.14
export SERIOUS_PYTHON_APP="$PWD/build/serious_python_app"
export SERIOUS_PYTHON_SITE_PACKAGES="$PWD/build/serious_python_site_packages"
mkdir -p "$SERIOUS_PYTHON_APP" "$SERIOUS_PYTHON_SITE_PACKAGES"
dart run serious_python:main package python_app -p Android -r -r -r python_app/requirements.txt
flutter build apk --release --target-platform android-arm64
```

Результат: `build/app/outputs/flutter-apk/app-release.apk` (около 53 МБ, только `arm64-v8a`). Debug-сборка использует `applicationId` `io.github.hoiz1668.ownkey.debug` и ставится рядом с release-версией. Подробности — в [docs/SETUP.md](docs/SETUP.md) и [docs/WORKSPACE.md](docs/WORKSPACE.md).

Проверки:

```bash
flutter analyze --no-fatal-infos
flutter test
```

Релизы собираются GitHub Actions по тегу `v*`; подпись настраивается через `android/key.properties` и `android/app/release.jks` (или каталог `OWNKEY_SIGNING_DIR`). Debug-подпись для release не используется. Сертификат и SHA-256 fingerprint опубликованы в [docs/SIGNING.md](docs/SIGNING.md).

## Структура проекта

```text
lib/
  app/            оболочка приложения, темы, адаптивная вёрстка
  core/
    api/          SSE-клиент, провайдеры и матрица возможностей
    billing/      тарифы, пиковые часы, валюты
    db/           SQLite/SQLCipher схема и репозиторий
    export/       экспорт, импорт DeepSeek ZIP, `.ownkey`
    sync/         LAN-синхронизация: X25519, AES-GCM, mDNS
    tools/        клиентские инструменты агента
    update/       проверка и установка обновлений
    workspace/    файлы, раннеры JS / Python / Lua, пакеты
  features/       чаты, настройки, Workspace, онбординг, синхронизация
  l10n/           строки RU / EN
```

Подробное описание — в [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Приватность и безопасность

- Приложение не имеет собственного сервера, аналитики, рекламы и crash-репортинга.
- API-ключи хранятся в защищённом хранилище Android отдельно для каждого провайдера и никогда не логируются.
- История чатов и черновики — в зашифрованной базе SQLCipher; ключ базы хранится в Android Keystore.
- Запросы уходят только выбранному провайдеру: по умолчанию `api.deepseek.com`, либо явно настроенному HTTPS-провайдеру.
- Полный список сетевых запросов, хранение и удаление данных описаны в [PRIVACY.md](PRIVACY.md); условия использования — в [TERMS.md](TERMS.md). Меры защиты и принятые остаточные риски — в [docs/SECURITY.md](docs/SECURITY.md).

## Дисклеймер

Ownkey Chat — независимый проект сообщества. Он **не связан с DeepSeek, не одобрен и не поддерживается компанией DeepSeek**. DeepSeek и логотип DeepSeek являются товарными знаками их правообладателей. Ответственность за использование API и соблюдение условий DeepSeek Open Platform лежит на пользователе.

## Лицензия

[GNU General Public License v3.0](LICENSE).
