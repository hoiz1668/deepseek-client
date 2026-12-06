# План переименования: DeepChat → Ownkey Chat

> Составлен по состоянию кода **2.4.0** (2026-12-06). Номера строк могут
> сместиться после правок — ориентируйтесь на имена файлов и поиск по строкам.
> Палитра и обоснование — в `docs/BRAND.md`.

## Статус выполнения

Ветка: `rebrand/ownkey-chat`. Решения приняты, код переименован.

- [x] Имя: **Ownkey Chat**
- [x] `applicationId`: `io.github.hoiz1668.ownkey`
- [x] Новый пакет (вариант 3A), версия 3.0.0
- [x] Dart-пакет `ownkey`, 17 файлов тестов
- [x] Kotlin-пакет, MethodChannel, путь `Downloads/Ownkey`
- [x] Тексты RU/EN, заголовок, персона в системном промте
- [x] Внутренние ключи и имена БД (`ownkey.db` и т.п.)
- [x] README / PRIVACY / TERMS / STORE_LISTING / SIGNING / SETUP / ARCHITECTURE
- [x] CI: артефакт `ownkey-*.apk`, заголовок релиза
- [x] Палитра «латунь на тёплой тьме»
- [x] Иконка: `tool/generate_icon.py` + `flutter_launcher_icons`
- [x] Мостовой релиз 2.5.0 для старого пакета — ветка `release/2.5.0-bridge`,
      worktree `../ownkey-bridge-2.5`
- [ ] Переименовать GitHub-репозиторий и обновить `update_service.dart` / `legal_links.dart`
- [ ] Проверка товарного знака перед публикацией в сторе

### Как выпускать

1. `rebrand/ownkey-chat` → тег `v3.0.0` → релиз Ownkey Chat.
2. `release/2.5.0-bridge` → тег `v2.5.0` → релиз-мост для старых установок.
   Сначала публикуется мост, потом 3.0.0: иначе старые пользователи получат
   «APK принадлежит другому приложению» без объяснений.
3. После переименования репозитория — заменить `owner`/`repo` в
   `lib/core/update/update_service.dart` и ссылки в `legal_links.dart`.

## 0. Принятые решения

| # | Решение | Значение |
|---|---|---|
| 1 | Имя | **Ownkey Chat** (`BRAND.md` §6) |
| 2 | `applicationId` | `io.github.hoiz1668.ownkey` — без домена, занять нельзя |
| 3 | Обновления | вариант **3A**: новый пакет, версия 3.0.0 |
| 4 | Палитра | вариант **B**: акцент + тёплые нейтрали |

### Что означает выбор 3A

Смена `applicationId` — это **новое приложение для Android**. Старая версия не
сможет обновиться на неё: в `MainActivity.verifyApk` есть проверка
`archive.packageName != packageName`, поэтому OTA-апдейт честно упадёт с
«APK принадлежит другому приложению». Пользователю придётся:

1. В старом приложении: **Настройки → Экспорт в JSON**.
2. Установить Ownkey Chat.
3. **Импорт JSON** (формат совместим, см. §5.4).

Побочный эффект выбора 3A: внутренние ключи (`ownkey_database_key_v1`,
`ownkey.db`) можно было переименовать без миграции — старой базы в новом пакете
всё равно нет. Именно так и сделано. Для варианта 3B их пришлось бы оставить
под старыми именами.

---

## 1. Фаза 0. Ветка и точка возврата

```powershell
git switch main
git pull
git tag v2.4.0-deepchat-brand
git switch -c rebrand/ownkey-chat
flutter pub get
flutter analyze
flutter test          # фиксируем зелёный baseline до правок
```

Если тесты уже красные — чините до начала, иначе не отличите свои поломки от
чужих.

---

## 2. Карта изменений

Легенда риска: 🟢 безопасно · 🟡 нужен тест · 🔴 риск потери данных или
совместимости.

### 2.1 Идентификаторы Android 🔴

| Что | Где | Примечание |
|---|---|---|
| `namespace` | `android/app/build.gradle.kts:37` | должно совпадать с пакетом Kotlin |
| `applicationId` | `android/app/build.gradle.kts:47` | см. §0.3 |
| Пакет Kotlin | `android/app/src/main/kotlin/ai/deepchat/app/MainActivity.kt:1` | файл переезжает в `kotlin/io/github/hoiz1668/ownkey/` |
| `android:label` | `android/app/src/main/AndroidManifest.xml:23` | имя под иконкой |
| MethodChannel | `MainActivity.kt:18`, `lib/core/storage/download_service.dart:7`, `lib/core/update/apk_verifier.dart:30` | **три места, одна строка**, обязаны совпадать |
| Путь сохранения | `MainActivity.kt:171,187,193` | `Downloads/DeepChat` → `Downloads/Ownkey` |
| Подпись | `android/app/build.gradle.kts:14-15,110` | env `DEEPCHAT_SIGNING_DIR`, `~/.deepchat-signing` |
| Иконка | `res/values/colors.xml`, `res/mipmap-*`, `res/drawable-*` | см. §3, шаг 3 |

Команда для пакета Kotlin:

```powershell
git mv android/app/src/main/kotlin/ai/deepchat android/app/src/main/kotlin/io/github/hoiz1668/ownkey
```

`MainActivity.kt:1` → `package io.github.hoiz1668.ownkey`.

**Важно:** `applicationId` и `namespace` должны совпадать: `verifyApk` и
`LabeledIntent` в Flutter ожидают, что активити `.MainActivity` лежит в
`namespace`. Если разнести — приложение упадёт на старте.

### 2.2 Dart-пакет 🟡

| Что | Где |
|---|---|
| `name:` | `pubspec.yaml:1` → `ownkey` |
| `description:` | `pubspec.yaml:2` |
| импорты в тестах | `test/*.dart` — 26 вхождений `package:deepchat/` |
| класс приложения | `lib/app/app.dart:13-14`, `lib/main.dart:20` |
| debug-лог | `lib/main.dart:28` |
| IDE | `deepchat.iml`, `android/deepchat_android.iml`, `.idea/modules.xml` |

В `lib/` импорты относительные, поэтому переписывать нужно **только тесты**.

```powershell
Get-ChildItem test -Recurse -Filter *.dart | ForEach-Object {
  $t = [IO.File]::ReadAllText($_.FullName) -replace 'package:deepchat/', 'package:ownkey/'
  [IO.File]::WriteAllText($_.FullName, $t, [Text.UTF8Encoding]::new($false))
}
flutter pub get
```

`[IO.File]::WriteAllText` с `UTF8Encoding($false)` — чтобы не поймать BOM,
который ломает первый символ файла при `flutter analyze`.

`.iml` и `.idea/modules.xml` проще удалить и дать IDE пересоздать (они не в
git-истории проекта по смыслу).

### 2.3 Пользовательские тексты 🟢

`lib/l10n/app_strings.dart` — 18 вхождений, обе локали (RU 81–501,
EN 665–1077):

| Строка | Ключ | Замена |
|---|---|---|
| 81, 665 | `app.title` | `Ownkey Chat` |
| 294, 875 | путь «Загрузки/DeepChat» | «Загрузки/Ownkey» |
| 386, 967 | `settings.promptHint` | `Ты — Ownkey Chat…` / `You are Ownkey Chat…` |
| 426, 1008 | `settings.appTitle` | `Ownkey Chat — неофициальный клиент` |
| 457, 1037 | формат экспорта | `JSON Ownkey Chat …` |
| 462, 1042 | about-строка | `Ownkey Chat · GPL-3.0 …` |
| 471, 1051 | тема письма экспорта | `Ownkey Chat — экспорт чатов` |
| 485, 1063 | ошибка импорта | «…экспорт Ownkey Chat или DeepSeek» |
| 501, 1077 | предупреждение об удалении | путь к папке |

Плюс хардкод вне l10n:

| Файл | Строка | Что |
|---|---|---|
| `lib/features/onboarding/onboarding_screen.dart` | 175 | `'DeepChat'` под логотипом |
| `lib/features/chats/chats_drawer.dart` | 222 | `'DeepChat'` в шапке ящика |
| `lib/core/prompts/system_prompt.dart` | 13, 31 | персона в системном промте |
| `lib/core/tools/client_tools.dart` | 60, 132 | описание инструмента `save_file` |
| `lib/core/export/chat_export.dart` | 103, 114, 137 | поле `app`, имя файла, текст ошибки |
| `lib/core/update/update_service.dart` | 117, 207, 228 | `User-Agent`, имя APK в кэше |

### 2.4 Что менять НЕЛЬЗЯ 🔴

Это внутренние ключи. Их переименование = потеря данных, а не ребрендинг.

| Константа | Где | Почему нельзя |
|---|---|---|
| `deepchat_database_key_v1` | `lib/core/storage/key_store.dart:27` | Ключ шифрования SQLCipher в Keystore. Новое имя → ключ не найден → база не расшифруется |
| `deepchat.db` | `lib/core/db/app_database.dart:24,44` | Имя файла БД |
| `deepchat.recovery.db` | `app_database.dart:33,48,497` | Файл восстановления |
| `deepchat.plaintext.db` | `app_database.dart:46,404` | Бэкап при миграции |
| `deepchat.migrated` | `app_database.dart:349` | Маркер миграции |
| `deepseek_api_key` | `key_store.dart:26` | Ключ DeepSeek пользователя |
| `app_settings_v1`, `fx_rates_v1`, `update_last_check_v1` | настройки | Сбросят настройки, не критично, но зачем |

Эти имена не видны пользователю. Ребрендинг их не касается.

`lib/features/chat/widgets/math_markdown.dart:91` (`deepchat_code_`) — внутренний
плейсхолдер парсера, менять можно, но смысла нет.

### 2.5 Легальные и описательные документы 🟡

| Файл | Объём |
|---|---|
| `README.md` | заголовок, бейджи, install, signing, структура, RU-блок |
| `PRIVACY.md` / `PRIVACY.en.md` | заголовок + все упоминания |
| `TERMS.md` / `TERMS.en.md` | заголовок + дисклеймер |
| `docs/STORE_LISTING.md` | полностью (это черновик витрины) |
| `docs/SIGNING.md` | имя APK, `ai.deepchat.app`, subject DN |
| `docs/SETUP.md` | env-переменная, пакет |
| `docs/ARCHITECTURE.md` | заголовок + пометка «исторический черновик» |

**Не переписывайте историю:** `CHANGELOG.md` (94, 205, 321) и
`docs/release-notes/*` — это архив. Добавьте в начало `CHANGELOG.md` одну
строку: «До 3.0 приложение называлось DeepChat» — и оставьте остальное.

### 2.6 CI и репозиторий 🟡

`​.github/workflows/release.yml`: 88 (имя артефакта), 97 и 158 (заголовок
релиза), 108/110 (ссылки), 127 (upload glob), 156 (`gh release create`).

```yaml
mv build/app/outputs/flutter-apk/app-release.apk "ownkey-$TAG.apk"
```

`UpdateService` скачивает **любой** ассет с `.apk` (`update_service.dart:159`),
к имени не привязан — переименование артефакта апдейты не ломает.

### 2.7 Прочее

| Что | Где |
|---|---|
| `KEY_ALIAS` | секрет CI и `key.properties` — **оставить** `deepchat`, это невидимый алиас в уже созданном keystore. Пересоздание ключа сломает обновления у всех |
| `deepchat-*.apk` в тестах | `test/update_test.dart:37` |
| ссылки на репозиторий | `lib/core/legal/legal_links.dart:3-16`, `update_service.dart:66-67` |
| subject DN сертификата | `docs/SIGNING.md:7` — **оставить**, сертификат уже выпущен |

---

## 3. Порядок работ

### Шаг 1. Идентификаторы (риск 🔴)

1. `pubspec.yaml:1` → `ownkey`, `flutter pub get`.
2. `android/app/build.gradle.kts`: `namespace`, `applicationId` → `app.ownkey`.
3. `git mv` папки Kotlin, поправить `package` в `MainActivity.kt`.
4. MethodChannel в трёх местах — **одна и та же строка** `app.ownkey/storage`.
5. `AndroidManifest.xml:23` → `android:label="Ownkey Chat"`.

Проверка:

```powershell
# ни одного старого пакета не осталось
rg -n "ai\.deepchat\.app" --glob '!build/**' --glob '!.dart_tool/**'
```

### Шаг 2. Тексты и персона (риск 🟢)

`app_strings.dart`, `onboarding_screen.dart`, `chats_drawer.dart`,
`system_prompt.dart`, `client_tools.dart`, `chat_export.dart`.

**Отдельно про системный промт.** Сейчас модель представляется как DeepChat.
После смены — как Ownkey Chat. Это влияет на ответы: «Кто ты?» → «Я Ownkey Chat». Если
не хотите ассоциации с брендом в ответах, формулируйте нейтрально: «полезный
ИИ-ассистент, работающий через API DeepSeek».

**Совместимость экспорта.** Поле `'app': 'DeepChat'` в JSON менять можно:
импорт (`chat_export.dart:136`) проверяет только наличие списка `conversations`,
поле `app` не валидируется. Старые бэкапы прочитаются.

### Шаг 3. Иконка и палитра

**Палитра уже применена** (см. `CHANGELOG.md`, раздел Unreleased). Осталось
только изображение иконки:

1. `assets/icon/app_icon.png`, `app_icon_512.png`, `app_icon_foreground.png` —
   новые (скважина, тёмный глиф на латуни).
2. `pubspec.yaml:122` → `adaptive_icon_background: "#E3A64B"` (сейчас
   `#16130E` — временно, потому что глиф пока белый).
3. `res/values/colors.xml`: `ic_launcher_background` → `#E3A64B`.
4. `dart run flutter_launcher_icons` — перегенерирует `mipmap-*` и
   `drawable-*`.

Что уже сделано в коде (для контроля):

- `lib/app/theme.dart` — новые токены, `accentDark`/`accentLight`,
  `brandGradient`.
- Градиент вынесен в `AppColors.brandGradient` и используется в
  `chat_screen.dart:720`, `chats_drawer.dart:209`,
  `onboarding_screen.dart:161`.
- Белый на акценте заменён на `colorScheme.onPrimary` в
  `composer.dart`, `onboarding_screen.dart:250`, `tool_request_card.dart`.
- `api_status_indicator.dart:174` — «деградация» `#FF9500`.

Проверка:

```powershell
rg -n "4D6BFE|7A5CFF" lib android assets pubspec.yaml
# пусто = ни одного старого фирменного цвета
```

### Шаг 4. Документы (риск 🟢)

README → PRIVACY → TERMS → STORE_LISTING → SIGNING → SETUP → ARCHITECTURE.
Единая формулировка дисклеймера:

> Ownkey Chat — независимый клиент. Не связан с DeepSeek, не поддерживается
> компанией DeepSeek. DeepSeek и DeepSeek Chat — товарные знаки их
> правообладателей.

### Шаг 5. Репозиторий и CI (риск 🟡)

1. Переименовать GitHub-репозиторий `deepseek-client` → `ownkey`.
   GitHub ставит 301-редиректы, поэтому старые ссылки и **старые установки
   продолжат получать обновления** через `api.github.com`.
2. Обновить `update_service.dart:66-67` (owner/repo) и `legal_links.dart`.
3. Прогнать `release.yml`: артефакт, заголовки, ссылки.
4. Бейджи в README (старые URL работают, но лучше обновить).

### Шаг 6. Релиз и миграция (риск 🔴)

Вариант **3A** (новый пакет):

1. Перед публикацией 3.0 соберите **последний релиз старого пакета 2.5.0** —
   в нём только баннер «Приложение переехало: Ownkey Chat, экспортируйте чаты и
   установите новую версию» со ссылкой. Иначе старые пользователи получат
   «ошибка проверки APK» без объяснений.
2. Публикуйте 3.0.0 с новым `applicationId`.
3. В release notes — инструкция из 3 шагов (экспорт → установка → импорт).
4. Старый тег и APK оставьте доступными минимум на 2 месяца.

Вариант **3B** (пакет не меняется):

1. Версия 2.5.0, обычный OTA.
2. В release notes — «имя и цвет изменились, данные на месте».

`versionCode` в CI считается как `1000 + run_number` и продолжит расти — ничего
менять не нужно.

---

## 4. Проверка после правок

### Автоматически

```powershell
flutter analyze
flutter test
flutter build apk --debug
flutter build apk --release      # требует keystore
```

### Гейты по строкам

```powershell
rg -ni "deepchat" --glob '!build/**' --glob '!.dart_tool/**' --glob '!CHANGELOG.md' --glob '!docs/release-notes/**'
# ожидаемо пусто, кроме осознанных исключений

rg -n "4D6BFE|7A5CFF" --glob '!build/**'
# пусто

rg -n "ai\.deepchat\.app" --glob '!build/**'
# пусто
```

### Вручную на устройстве

- [ ] Иконка и имя «Ownkey Chat» в лончере.
- [ ] Нет вспышки чужого цвета на сплэше (тёмный `#16130E`).
- [ ] Онбординг: ключ валидируется, заголовок Ownkey Chat.
- [ ] Стриминг ответа, DeepThink, поиск с цитатами.
- [ ] `save_file` пишет в `Downloads/Ownkey`.
- [ ] Экспорт JSON → импорт **старым** файлом DeepChat → диалоги на месте.
- [ ] Импорт ZIP DeepSeek.
- [ ] Индикатор статуса API различим на фоне акцента.
- [ ] Тёмная / OLED / светлая темы: контраст текста и кнопок.
- [ ] Обновление с предыдущей версии **того же** пакета (вариант 3B) либо
      чистая установка рядом со старой (3A).
- [ ] Планшет: двухпанельный режим не сломался от новых отступов.

---

## 5. Особые случаи

### 5.1 Уже существующие данные

- Вариант **3A**: старая база остаётся в старом приложении. Перенос — только
  через JSON-экспорт. SQLCipher-файл скопировать между пакетами нельзя: ключ
  лежит в Keystore, привязанном к пакету.
- Вариант **3B**: ничего не происходит, если не трогать §2.4.

### 5.2 Файлы в `Downloads/DeepChat`

Новый код пишет в `Downloads/Ownkey`. Старые файлы остаются на месте — это
нормально, но упомяните в release notes, иначе пользователи решат, что файлы
пропали.

### 5.3 Совместимость экспорта

| Направление | Работает? | Почему |
|---|---|---|
| DeepChat JSON → Ownkey Chat | ✅ | импорт не проверяет поле `app` |
| Ownkey Chat JSON → DeepChat 2.4 | ✅ | формат `format: 1` не менялся |
| DeepSeek ZIP → Ownkey Chat | ✅ | отдельный импортёр, бренд не участвует |

### 5.4 Подпись

Keystore, alias (`deepchat`) и пароли **не меняются**. Иначе обновления
сломаются у всех, включая вариант 3B. Переименование — только про витрину и
код, не про криптографию.

---

## 6. Откат

| Шаг | Откат |
|---|---|
| Всё сразу | `git reset --hard v2.4.0-deepchat-brand` на ветке `rename/ownkey` |
| Только палитра | вернуть `lib/app/theme.dart` + 3 градиента из тега |
| Только пакет Android | вернуть `applicationId`/`namespace`, `git mv` папки обратно, MethodChannel в 3 местах |
| Релиз уже опубликован | старый тег и APK на месте; новый релиз снять или пометить pre-release |

Если релиз 3.0 с новым пакетом ушёл, откатить «обновлением» нельзя — это разные
приложения. Поэтому вариант 3A и требует моста 2.5.0.

---

## 7. Оценка

| Фаза | Время |
|---|---|
| Идентификаторы + Dart-пакет | 1–1.5 ч |
| Тексты и персона | 1–1.5 ч |
| Палитра и рефактор цветов | 1.5–2 ч |
| Иконка (3 PNG + проверка адаптивной) | 1–3 ч |
| Документы | 1.5–2 ч |
| CI и репозиторий | 30 мин |
| Сборка, тесты, прогон на устройстве | 1–2 ч |
| **Итого** | **≈ 8–12 ч** |

---

## 8. Чек-лист «готово»

- [ ] `BRAND.md` §6 — гейт по знаку и домену пройден.
- [ ] §0 решения 1–4 зафиксированы в этом файле.
- [ ] Все гейты из §4 пустые.
- [ ] `flutter analyze` и `flutter test` зелёные.
- [ ] Release APK собирается и подписан прежним сертификатом.
- [ ] Прогон на устройстве из §4 пройден.
- [ ] Release notes содержат инструкцию миграции.
- [ ] Тег `v2.4.0-deepchat-brand` существует как точка возврата.
