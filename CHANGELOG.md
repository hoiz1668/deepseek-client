# История изменений

Все заметные изменения проекта документируются в этом файле.

## [Unreleased]

### Добавлено

- **Веб-поиск вместе с инструментами.** При включённых инструментах поиск
  выполняется клиентскими инструментами `web_search` и `read_url` отдельным
  служебным запросом к DeepSeek, а основной запрос сохраняет Workspace,
  файлы, калькулятор и время. Найденные источники возвращаются модели и
  учитываются в расходе токенов. Без инструментов веб-поиск по-прежнему
  использует серверные `deepseek_web_search` и `deepseek_read_url`.

### Исправлено

- **Системная инструкция.** Служебный список доступных инструментов
  отправляется модели, даже если пользовательская инструкция отключена или
  не содержит плейсхолдер.
- **Повторные вызовы инструментов.** Повторное нажатие на устаревшую
  карточку не запускает инструмент ещё раз и не создаёт дубли
  `tool_call_id`; старые дубли в истории отфильтровываются при отправке.
- **Падение приложения из Python-скрипта.** Встроенный Python работает в
  процессе приложения, поэтому вызов `os._exit()` из пользовательского
  скрипта завершал всё приложение (например, при ошибке ввода в
  `selftest/calc.py`). Теперь `os._exit`, `os.abort` и `os.kill` для
  собственного процесса перехватываются обёрткой и возвращаются как ошибка
  запуска скрипта.

## [4.0.0] — 2026-12-14

### Добавлено

- **Настройки разделены на базовые и расширенные.** На первом экране остались
  ключ, модель, тема, язык, звук и тактильная отдача; лимиты агента, системная
  инструкция, валюта, данные и «О приложении» переехали в «Расширенные
  настройки» со сводкой текущих параметров.
- **Язык интерфейса** можно явно выбрать: системный, русский или английский.
- **Продолжить без ключа.** Ключ теперь можно добавить позже; без него доступны
  настройки, темы и Workspace. При попытке отправить сообщение или прикрепить
  файл открывается диалог ключа, текст не теряется.
- **Тихая проверка обновлений.** На старте модальный диалог больше не
  открывается: доступное обновление показывается точкой на настройках и
  строкой в шторке. Ошибки тихой проверки не беспокоят пользователя.
- **Чистые превью чатов.** Markdown, код, ссылки, таблицы и LaTeX очищаются
  при записи и для старых записей при отображении.
- **Автономный агент** вместо «секретного режима»: красное предупреждение,
  постоянная плашка в чате, allowlist только для `workspace_*` и отдельное
  разрешение на запуск кода (`workspace_run`), выключенное по умолчанию.
- **Схема БД v12:** колонка `provider_id` у чатов — выбранный провайдер закрепляется за диалогом.
- **Библиотеки Python в Workspace.** В APK через `python_app/requirements.txt`
  встроены `requests`, `certifi`, `urllib3`, `idna` и `charset-normalizer`
  (офлайн, зафиксированные версии). В Workspace появился экран «Библиотеки
  Python» с манифестом `assets/python_packages.json` и read-only инструментом
  `workspace_packages`. Опциональный установщик принимает только
  `py3-none-any` колёса без зависимостей: проверяет SHA-256, отклоняет
  нативные библиотеки, sdist, path traversal и слишком большие архивы,
  распаковывает в `.ownkey/packages` и подключает пакеты к `sys.path`.
  Установка из UI требует подтверждения; агентский инструмент
  `workspace_install_package` включается настройкой, в автономном режиме
  работает только по allowlist. `tool/build_android_release.ps1` и оба
  workflow обновлены для установки зависимостей при сборке.

- **Звуки интерфейса.** Короткие WAV-ассеты для успеха и ошибки
  (`audioplayers`, громкость ~0.35) с fallback на системный звук; настройка
  «Звуки интерфейса» соблюдается для всех откликов.
- **Фоновая работа и уведомления.** На время генерации ответа или выполнения
  скрипта Workspace запускается foreground-сервис `dataSync` с постоянным
  уведомлением прогресса. По завершении или ошибке в фоне приходит
  уведомление с превью ответа; тап открывает нужный чат (в том числе после
  холодного старта). На Android 13+ разрешение на уведомления запрашивается
  с объяснением; в «Расширенных настройках» есть переключатели фоновой работы
  и уведомлений о завершении.
- **Сторонние API-провайдеры (бета).** В «Расширенных настройках» появился
  флаг «Сторонние провайдеры (бета)», а на базовом экране — строка
  «Провайдер» со списком профилей: официальный DeepSeek, OpenRouter,
  SiliconFlow и пользовательские OpenAI-совместимые HTTPS-шлюзы (только
  модели DeepSeek). Для каждого провайдера свой API-ключ в защищённом
  хранилище (`provider_key_<id>`); старый ключ DeepSeek переносится
  автоматически. Провайдер закрепляется за чатом при создании; ключи разных
  провайдеров не смешиваются. Матрица возможностей скрывает недоступные
  веб-поиск, документы и изображения и не отправляет лишние поля
  (`thinking`, `reasoning_effort`, `stream_options`, серверные tools).
  Маппинг моделей можно переопределить, список `/models` фильтруется по
  `deepseek`. Ошибки 401/404/5xx содержат имя провайдера; для сторонних
  провайдеров оценка стоимости помечена как приблизительная.

### Изменено

- Документация переведена на единый русский набор: обновлены `README.md`,
  политика конфиденциальности, условия использования, архитектура, Workspace,
  синхронизация, безопасность, бренд, сравнение с аналогами и store listing;
  удалены устаревшие планы и английские дубли юридических документов.
- Обновлены скриншоты интерфейса в `docs/screenshots/`.

### Безопасность

- **Стабилизация и аудит безопасности.** Зафиксированы рамки, threat model и
  backlog в `docs/SECURITY.md`; в CI добавлены `gitleaks` и
  `osv-scanner` для Dart/Flutter и Python, еженедельный запуск и Dependabot.
- **Lua-раннер.** Удалены опасные глобалы (`os.execute/remove/rename/exit/
  getenv`, `loadfile/dofile`, `package/require`); `io` создаётся только с
  `read/write/flush`. Скрипты больше не могут выйти за пределы песочницы,
  удалять файлы приложения или завершать процесс.
- **Workspace.** `readText`/`search` не читают файлы через symlink за
  пределами Workspace; поиск ограничен по длине запроса/строки/объёму.
- **Установщик Python-пакетов.** Предварительная проверка центрального
  каталога ZIP до декомпрессии (symlink/размеры/число записей), ручная
  проверка каждого редиректа, порт 443 и потоковые лимиты метаданных/пакета.
- **Провайдеры.** Смена URL custom-провайдера не переиспользует старый
  API-ключ без повторного ввода; монитор статуса сбрасывается при
  редактировании/удалении провайдера; валидация ключа запрещает управляющие
  символы; убран release-лог сырых ошибок валидации.
- **Шифрованный экспорт.** Минимальная длина пароля увеличена до 12,
  добавлены лимит 64 МБ и максимум 600 000 итераций, безопасная обработка
  не-ASCII magic; временные JSON чистятся на всех путях, включая
  `ownkey-import-*`.
- **Обновления.** Проверяются SHA-256 digest из GitHub API, `versionName`
  и строго больший `versionCode`; APK складывается в `cache/updates`.
- **Android.** Удалены лишние `READ_MEDIA_IMAGES`/`READ_EXTERNAL_STORAGE`;
  FileProvider `open_filex` ограничен каталогом обновлений; X25519 отклоняет
  нулевой shared secret.
- **Автономный агент.** `workspace_write` исключён из автономного allowlist и
  всегда требует подтверждения; включение `autonomousCodeRun` требует
  отдельного диалога-предупреждения; установка пакетов в автономном режиме
  закреплена версией и SHA-256 из `assets/python_packages.json`; runtime
  использует загруженный манифест.
- **Preview и запуск.** Подтверждение `workspace_run`, `workspace_write` и
  `save_file` показывает полный код/дифф/текст; запуск исполняет именно
  показанный пользователю снимок исходника, а не перечитанный файл.
- **Лимиты выполнения.** Интерактивные сессии ограничены 2 МБ вывода и
  удаляют временные файлы после завершения; Lua/JS/Python ограничивают вывод
  и размер строки, QuickJS получил лимит памяти 32 МБ; Workspace получил
  квоту 32 МБ/2000 файлов; `workspace_search` ограничен; вложения проверяются
  по сигнатуре изображения и нормализуют MIME.
- **Синхронизация LAN.** 8-значный SAS, имя/адрес пира на обеих сторонах,
  AAD с направлением и номером кадра (защита от повторов/перестановок),
  лимит времени/кадров, отказ пустых чанков, нейтральное mDNS-имя, очистка
  временного экспорта при ошибках.
- **Экспорт `.ownkey`.** Новый формат v2: Argon2id + AES-256-GCM с заголовком
  в AAD; старый v1 (PBKDF2) поддерживается для чтения. Импорт DeepSeek ZIP
  получил preflight каталога, `createTemp`, SHA-256 путей и проверки лимитов
  до записи; импорт JSON ограничен по числу сущностей и нормализует
  model/effort/provider, не переносит local_path/цитаты/ошибки; провайдеры
  не принимают loopback/private IP; очистка вложений ограничена
  `imported_images`; `save_file` валидирует имя и лимит 5 МБ в Dart.

### Исправлено

- **Краш диалогов с текстовым полем в debug-сборке.** Закрытие диалога
  создания/переименования файла Workspace, переименования чата, редактирования
  сообщения или системной инструкции больше не приводит к
  `_dependents.isEmpty`: текстовые контроллеры принадлежат State диалога и
  освобождаются после завершения анимации закрытия маршрута.
- В экране статистики повторная загрузка после ошибки больше не передаёт
  `Future` в `setState` (аналогичная debug-проверка Flutter).
- **Поворот экрана.** При смене ориентации layout-анимации (`AnimatedSize`,
  `AnimatedContainer`, `AnimatedPadding`) пропускаются на первый кадр, поэтому
  текст больше не сжимается и не обрезается, пока контейнер догоняет новый
  размер. На Android системная анимация поворота переключена на `crossfade`
  (`ROTATION_ANIMATION_CROSSFADE`) вместо растягивающего скриншот
  `seamless`/`rotate`, поэтому экран больше не «дёргается» при перевороте.
- **DeepThink.** Переключение DeepThink и глубины размышлений в чате теперь
  запоминается и как значение по умолчанию для новых чатов, поэтому новый чат
  больше не открывается с выключенным размышлением после включения в текущем
  чате.
- **Размышления сторонних провайдеров.** DeepThink теперь явно включается и
  выключается: OpenRouter/RouterAI получают `reasoning: {enabled, effort}`,
  SiliconFlow — `enable_thinking`, шлюзы только с `reasoning_effort` — `none`
  при выключенном режиме. Раньше при выключенном DeepThink поле не
  отправлялось, и модели с thinking по умолчанию продолжали думать.
- Парсер SSE проверяет `reasoning_content` и `reasoning` независимо: пустой
  `reasoning_content` больше не затирает `reasoning` стороннего провайдера.
- В диалоге провайдера исправлена подпись `thinking: enabled|disabled` и
  добавлены переключатели `reasoning` и `enable_thinking`.
- Удаление API-ключа сбрасывает пропуск онбординга и возвращает экран ввода
  ключа.

## [3.1.2] — 2026-12-12

### Добавлено

- **Интерактивная консоль запуска.** Кнопка «Запустить» в редакторе теперь
  открывает полноэкранную консоль: вывод появляется по мере работы программы,
  внизу есть поле ввода, а сверху — кнопка остановки.
- Ввод работает во всех трёх рантаймах: Python `input()`, JavaScript
  `readLine()`/`read()`/`prompt()`, Lua `io.read()`/`read()`.
- `workspace_run` принимает необязательный параметр `input` — строки
  стандартного ввода для программы. После последней строки ввод закрывается.
- У запуска появился признак «остановлено пользователем»: он сохраняется в
  истории запусков.

### Исправлено

- Программы больше не завершаются сразу из-за пустого stdin: в интерактивной
  консоли они ждут ввод, пока пользователь не отправит строку или не нажмёт
  «Остановить».
- В редакторе кода и в поле ввода консоли отключена автоматическая заглавная
  буква — регистр важен для кода и имён переменных.
- Enter в строке ввода отправляет её в программу, а не добавляет новую строку.

## [3.1.1] — 2026-12-12

### Добавлено

- **Секретный режим** в настройках агента: инструменты выполняются без
  подтверждений. При включении показывается предупреждение, что агент сможет
  писать файлы и запускать код автоматически. `read_local_file` в этом режиме
  отклоняется, потому что требует выбора файла пользователем.

### Исправлено

- Подтверждение инструмента больше не может «молча» ничего не сделать:
  `resolveTool` не блокируется внутренним флагом `_busy`, а при занятости
  показывает понятное сообщение.
- Во время выполнения инструмента карточка показывает «Выполняю…» и не даёт
  нажать «Разрешить» повторно.
- В системный промт добавлено правило не вызывать один и тот же инструмент
  повторно без причины — это уменьшает циклы `workspace_list`.

## [3.1.0] — 2026-12-12

### Добавлено

- **Ownkey Workspace** — приватная папка приложения для кода и заметок:
  файловый браузер, создание, переименование, удаление и текстовый редактор.
  Пути ограничены workspace: абсолютные пути, `..` и симлинки запрещены.
- **Агентные инструменты Workspace**: `workspace_list`, `workspace_read`,
  `workspace_search`, `workspace_write`, `workspace_run`. Запись и запуск
  требуют подтверждения; для записи показывается diff, для запуска — исходник.
- **Три языка выполнения**: JavaScript (QuickJS), Python 3.14 (встроенный
  CPython) и Lua 5.3 (чистый Dart). У всех есть таймаут и захват вывода;
  Python дополнительно возвращает traceback и работает в каталоге workspace.
- **Консоль запусков**: история из редактора и от агента, язык, время,
  статус, вывод и ошибки. До 50 записей в памяти.
- **Настраиваемые лимиты агента**: шаги (4/8/16/32), токены (100K–1M) и
  стоимость ($0.10–$1.00) на один запрос. При исчерпании агент
  останавливается с понятным сообщением.
- **Шифрованный экспорт `.ownkey`**: PBKDF2-HMAC-SHA256 (210 000 итераций,
  соль 16 байт) + AES-256-GCM. Импорт по паролю, неверный пароль и подмена
  файла отклоняются.
- **Синхронизация по Wi-Fi**: mDNS-поиск, прямое TCP-соединение, одноразовый
  X25519-обмен, шестизначный код сверки (SAS) и AES-256-GCM для кадров.
  Данные не проходят через интернет-сервер.

### Изменено

- Импорт чатов принимает `.json`, `.zip` DeepSeek и `.ownkey`.
- В настройках появились «Экспорт с паролем» и «Синхронизация по Wi-Fi».
- История запусков и консоль доступны из Workspace.
- Системный промт и описания инструментов обновлены под Python и Lua.

### Исправлено

- На Android `.ownkey` больше не скрывается в системном выборе файлов:
  убран MIME-фильтр, расширение проверяется после выбора.
- Python-ошибки и таймауты корректно попадают в консоль вместо тихого сбоя.
- Запуск скриптов с пробелом перед расширением (`Main. py`) определяется
  как Python.

### Безопасность

- Python — полноценный CPython в процессе приложения, а не отдельная ОС-
  песочница: он может обращаться к сети и файлам в рамках прав приложения.
  Поэтому запуск подтверждается, а перед запуском показывается код.
- JavaScript и Lua изолированы сильнее: без сети и доступа к файлам.

### Сборка

- Добавлен `serious_python`; release APK собирается скриптом
  `tool/build_android_release.ps1`.
- В release оставлен только `arm64-v8a`, размер APK — около 51 МБ.
- CI и release-workflow упаковывают Python-приложение перед Gradle-сборкой.

## [3.0.2] — 2026-12-12

### Добавлено

- В меню чатов появился пункт «Статистика расхода»: суммарные токены и деньги
  по всем чатам на устройстве, число ответов и разбивка по моделям.

### Исправлено

- Веб-поиск снова работает при включённых инструментах. DeepSeek отвечает
  `400`, если объявить `deepseek_web_search` вместе с function-calling
  инструментами, поэтому теперь режимы взаимоисключающие: при включённом
  поиске отправляются только серверные инструменты, а локальные (время,
  калькулятор, файлы) временно недоступны — об этом сообщают системная
  инструкция и подсказка в композере.
- Для веб-поиска запрос автоматически использует `deepseek-flash`: это
  единственная модель с поддержкой серверного поиска.
- Системная инструкция переписана: список инструментов — единственный источник
  правды, модель больше не перечисляет несуществующие возможности и не путает
  отключённый поиск с ошибкой. Старые промты по умолчанию обновляются
  автоматически, пользовательские не затрагиваются.

## [3.0.1] — 2026-12-06

Стабилизирующее обновление после 3.0.0: большие чаты, черновики, проверка
вложений и ландшафт с клавиатурой.

### Добавлено

- Черновики пользователя сохраняются в зашифрованной БД (`conversations.draft_text`,
  схема `10 → 11`) с дебаунсом 300 мс и восстанавливаются после перезапуска и
  force-stop. Чат без сообщений, но с черновиком, виден в истории с превью
  «Черновик: …».
- Клиентская проверка вложений до `POST /files`: лимиты по типу (изображения
  64 МБ, PDF/Word/PowerPoint 100 МБ, текст/таблицы/книги 32 МБ), расширение и
  имя файла до 512 байт. Таймаут upload: 120 секунд для документов, 10 минут
  для остальных.
- Интеграционный тест на устройстве: 5 000 сообщений в реальной SQLCipher-базе,
  проверка подгрузки, сохранения позиции и дальнего перехода.
- Debug-сборка использует `applicationId` `io.github.hoiz1668.ownkey.debug` и
  ставится рядом с release-версией без замены её данных.

### Изменено

- Лента чата перевёрнута (`reverse: true`, offset 0 — низ). «Загрузить ещё»
  вставляет старые сообщения сверху и больше не сдвигает читаемое сообщение;
  ручная коррекция offset не нужна.
- Подгрузка старых сообщений обновляет только новую страницу и индекс текущей
  ветки, а не пересобирает карты всего загруженного чата.
- `usage_json` исторических ответов разбирается лениво; markdown-кэш увеличен
  до 40 записей и ограничен бюджетом символов.
- Пункты меню, списков и настроек используют единые размеры из темы; убраны
  локальные `fontSize` в меню чатов.
- В ландшафте телефона при открытой клавиатуре шапка скрывается, чтобы поле
  ввода, инструменты и кнопка отправки оставались над клавиатурой. Поддерево
  `ChatScreen` при этом не пересоздаётся и не теряет фокус.

### Исправлено

- «Загрузить ещё» в большом чате больше не показывает начало новой страницы.
- Дальний переход к последнему сообщению не анимируется через весь список и не
  вызывает лаг на больших чатах.
- SwiftKey в ландшафте: поле ввода больше не прячется за клавиатурой.
- Неподдерживаемые вложения и файлы сверх лимита отклоняются до сети, с
  понятным сообщением RU/EN.
- Черновик не удаляется вместе с пустым чатом при переходе на другой диалог.

### Проверено

- `flutter analyze --no-fatal-infos` — без ошибок и предупреждений.
- `flutter test` — 117 тестов.
- Device-тест на Samsung SM-S906B (Android 16): открытие окна 150 сообщений
  15–48 мс, подгрузка 300 старых 21–23 мс, позиция чтения сохраняется,
  дальний переход применяется синхронно.
- Меню и настройки при системном шрифте 100% и 200%.

## [3.0.0] — 2026-12-06

Приложение переименовано: **DeepChat → Ownkey Chat**, новый `applicationId`
`io.github.hoiz1668.ownkey`.

### Несовместимые изменения

- Это **новое приложение для Android**, а не обновление DeepChat 2.x. Автоматически
  обновиться нельзя: Android считает разные `applicationId` разными
  приложениями, а проверка подписи ожидает совпадения имени пакета.
- Перенос истории: в DeepChat 2.4.0 → **Настройки → Экспорт в JSON**, затем в
  Ownkey Chat → **Импорт**. Формат `format: 1` не менялся, старые файлы читаются.
- API-ключ нужно ввести заново: защищённое хранилище привязано к пакету.
- Файлы, сохранённые инструментом `save_file`, остаются в `Downloads/DeepChat`.
  Новые сохраняются в `Downloads/Ownkey`.

### Добавлено

- Предпросмотр фото в чате: тап по миниатюре открывает полноэкранный просмотр
  с зумом щипком и свайпом между картинками сообщения.

### Изменено

- Новая палитра «латунь на тёплой тьме» вместо синего DeepSeek: акцент
  `#E3A64B` в тёмной теме и `#8F5300` в светлой. Все пары «текст/фон»
  проходят WCAG AA (было 4.2–4.3:1, стало 6.2–15.5:1).
- Акцент берётся из `ColorScheme.primary`, а не из одной константы: на тёмном
  фоне он светлый, на белом — тёмный. Внутри акцентных заливок теперь
  `onPrimary`, а не жёстко белый.
- Градиент логотипа вынесен в `AppColors.brandGradient` (был скопирован в трёх
  экранах) и стал латунным.
- Статус «деградация» в индикаторе API сдвинут в оранжевый `#FF9500`, чтобы не
  сливаться с брендовым акцентом.
- Фон сплэша и иконки `#16130E`; обоснование и таблица контрастов —
  `docs/BRAND.md`.
- Переменная подписи: `OWNKEY_SIGNING_DIR` (по умолчанию `~/.ownkey-signing`).
  `DEEPCHAT_SIGNING_DIR` и `~/.deepchat-signing` продолжают работать, чтобы
  не переносить выпущенный ключ.
- Релизные артефакты: `ownkey-*.apk`. Keystore и alias (`deepchat`) не менялись.
- Документация приведена к 3.0.0: добавлены release notes, обновлены скриншоты
  README, примеры проверки APK и настройки окружения, удалён внутренний план
  переименования.

### Исправлено

- Импорт ZIP DeepSeek: лимит архива поднят с 256 МБ до **1 ГБ** — ровно как
  обещает подпись в интерфейсе. Распакованный объём ограничен 2 ГБ, отдельная
  запись — 128 МБ.
- Индикатор состояния API больше не краснеет зря: коды 400/404/413/422 — это
  ответ живого сервера, а не падение; одиночный таймаут проверки не красит
  статус (нужны два подряд, между ними — быстрая перепроверка); запоздавшая
  ошибка больше не перекрывает уже прошедший успешный запрос.
- Пилюля выбора модели в нижней панели получила фиксированную ширину, а
  подсказка про изображения больше не зависит от модели: переключение
  Flash/Pro не меняет геометрию панели.
- Меню выбора модели больше не забирает фокус у поля ввода — клавиатура не
  закрывается, и вся нижняя панель не прыгает при открытии меню.
- Ряд пилюль (DeepThink / Веб-поиск / модель) больше не прокручивается вбок:
  он всегда целиком в пределах панели, при нехватке места равномерно
  уменьшается вместо обрезки по краям.
- Длинный чат открывается быстрее: стартовое окно уменьшено с 400 до 150
  сообщений, пересчёт расхода токенов убран с пути загрузки. Замер на
  устройстве: 491 → 132 мс на чате из 535 сообщений.
- Смена версии сообщения (‹ 1/3 ›) больше не уводит чат в самый конец
  списка.
- Веб-поиск и локальные инструменты (время, калькулятор, файлы) теперь работают
  одновременно: убрана плашка «локальные инструменты недоступны» и строка об
  этом в системном промте.
- Расстояние между микрофоном и скрепкой уменьшено.
- Большие чаты: расход токенов считается в фоновом изоляте и после ответа
  обновляется инкрементально (было O(n) чтение и разбор JSON на каждую
  генерацию); тело запроса собирается в изоляте; отрисованный markdown
  кэшируется между пересозданиями элементов списка при прокрутке.
- Чип вложения не переполняется при системном шрифте 200%.
- «Повторить» после ошибки загрузки вложения больше не запускает платную
  регенерацию ответа: повторяется именно upload, а вложение возвращается в
  composer.
- Ошибки валидации (например, пустое сообщение при редактировании) больше не
  превращаются в платный запрос по кнопке «Повторить».
- Неудачная попытка ответа при повторной генерации переиспользует свою строку,
  а не создаёт отдельную «мёртвую» ветку с одним текстом ошибки.
- Ответ модели с raw HTML (`<script>…</script>`, `<b>…</b>`) больше не
  отображается пустым: теги экранируются и показываются как обычный текст
  (XSS не выполняется), плюс добавлен fallback на plain text.
- В авиарежиме отправка сразу показывает «Нет подключения» вместо ожидания
  ~90-секундного таймаута: перед платным запросом выполняется быстрая проверка
  сети с таймаутом 3 секунды.
- Zero-width space и другие невидимые format-символы больше не активируют
  кнопку отправки и не уходят в запрос как сообщение.
- Пустые чаты («Новый чат» без единого сообщения) не показываются в истории и
  не переживают перезапуск; накопленные пустые черновики удаляются при старте.
- Неотправленный текст сохраняется за чатом при переключении диалогов в рамках
  сессии и восстанавливается в composer.
- Заголовок открытого чата обновляется сразу после переименования, без
  переключения на другой чат.
- При системном шрифте 200% кнопка «Вернуть по умолчанию» в блоке системной
  инструкции переносится, а стоимость в шапке масштабируется целиком вместо
  обрезки валюты.
- В ландшафте с высокой клавиатурой (SwiftKey) composer остаётся над ней:
  IME-inset учитывается явно, панель переходит в компактный режим и при нехватке
  места прокручивается, сохраняя доступ к кнопке отправки.
- Диалоги на планшете ограничены шириной 560 dp: экспорт, переименование,
  согласие на голосовой ввод и другие длинные тексты больше не растягиваются
  почти на весь экран.
- Bottom sheet’ы на планшете центрируются в панели чата, а не по всему экрану.
- Snackbar’ы на планшете ограничены шириной 560 dp и больше не перекрывают
  список чатов.
- Диалог системной инструкции при открытой клавиатуре прокручивается, а кнопки
  «Отмена», «Сохранить» и «Вернуть по умолчанию» остаются доступны над ней.
- Пустой API-ключ больше не закрывает диалог молча: кнопка «Проверить и
  сохранить» неактивна, пока поле пустое.
- Переключение DeepThink/веб-поиска не забирает фокус у поля ввода и не
  закрывает клавиатуру.
- Подсказки приветствия при открытой клавиатуре больше не прячутся под
  composer: контент прижимается к верху и остаётся доступным.

## [2.4.0] — 2026-12-06

### Добавлено

- Adaptive two-pane tablet layout: the chat list is always visible next to the
  chat, with a dedicated app bar for the conversation pane. Phones keep the
  familiar drawer navigation, including in landscape.
- Shared adaptive breakpoints and a readable-width container for chat (840 px)
  and settings (820 px), with tablet-aware sidebar widths and page padding.
- Widget and unit tests for device classes, readable-width constraints,
  composer wrapping at 200% text scale, short landscape composer height and
  tablet onboarding.

### Изменено

- Chat feed, composer and welcome screen no longer stretch across the full
  tablet width; lines stay readable and the welcome content is centred.
- Settings use the same centred column. Segmented controls fall back to wrapped
  `ChoiceChip`s when the system font is large or the card is narrow.
- Composer moves the DeepThink / Search / model pills to a separate row in
  portrait with large text, keeps horizontal scrolling in short landscape, and
  limits the input to three lines in landscape.
- Attachment, message-action and usage sheets are width-limited on tablets.
- Update and system-prompt dialogs use the available width instead of a fixed
  420 px.
- Onboarding keeps a focused single-column form with adaptive page padding.

### Исправлено

- Welcome cards and suggestions no longer ignore their maximum width inside a
  vertical scroll view.
- Token and cost rows ellipsize instead of overflowing with large system fonts.
- Settings card content no longer becomes centred and misaligned at 130–200%
  system font scale.
- Cost text in the app bar is capped so it cannot push share/new-chat actions
  out of view.

## [2.3.2] — 2026-12-06

### Исправлено

- OTA updates download again on Android 7.0 and older. GitHub serves release
  assets from `release-assets.githubusercontent.com` with a Let's Encrypt
  certificate whose ISRG Root X1 is missing from the old system store, which
  caused `HandshakeException` ("couldn't establish a secure connection") after
  a successful update check. The update client now trusts that public root in
  addition to the system roots.
- APK signature and version verification before installation is unchanged.

### Обновление

- The fix only applies once it is installed. On Android 7.0 and older, users
  still running 2.3.1 or earlier have to install this release manually from
  GitHub Releases once; later updates work over the air.

## [2.3.1] — 2026-12-06

### Добавлено

- Full Russian/English localization, including system Material strings, API errors, update/import flows and English legal documents.
- English system instruction and tool descriptions.

### Исправлено

- API key deletion now explains that history stays encrypted but requires a key to open.
- Onboarding opens the DeepSeek key page; API keys can be saved with a warning on 402/429/network errors.
- JSON import limit is described correctly (256 MB, ZIP up to 1 GB).
- File confirmation discloses the 120,000-character model limit instead of promising the whole file.
- Images use Flash only for the image turn; Pro remains the chat model and text requests continue on Pro.
- Settings explain which options apply to new chats and which apply globally.
- Duplicate chat error banner and error message removed.
- OTA dialog explains APK source, signature verification and install permission; downloads can be cancelled.
- Light theme contrast, dialog/popup surfaces, OLED dialogs and native splash/status bar colors fixed.
- Auto-scroll, update-check chevron, pill cross-fades, ripples, banner/composer shifts and scroll-to-bottom appearance fixed.
- Added accessibility labels for icon-only controls and toggle state semantics.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.3.0] — 2026-12-06

### Добавлено

- Configurable response limit in Settings: 8K, 32K or 128K tokens.
- Encrypted recovery file if a plaintext-to-SQLCipher migration cannot finish.
- Database indexes for faster chat lists, branch switching and active-message queries.

### Безопасность

- Release signing material moved out of the project tree; local builds use
  `DEEPCHAT_SIGNING_DIR` / `~/.deepchat-signing`. CI keeps signing secrets in
  the build job only and publishes from a separate job.
- GitHub Actions pinned to full commit SHAs; release build uses least-privilege
  permissions and removes the keystore before uploading artifacts.
- `blocks_json` and imported tool blocks are validated before being sent back to
  the API.
- Import limits for JSON exports and DeepSeek ZIP sessions; `save_file` no
  longer overwrites existing files on Android 9 and below.
- Android manifest no longer requests `READ_MEDIA_VIDEO` / `READ_MEDIA_AUDIO`.
- Reading a local file now requires a second explicit confirmation after the
  file is selected.

### Исправлено

- Streaming finalization race could lose the last tokens or leave a message
  stuck in `streaming` when a new message was sent immediately after completion.
- A keystore read failure could silently generate a new SQLCipher key and make
  existing history unreadable; the key is now never rotated automatically.
- Deleting a chat while it was streaming could insert orphan messages.
- The composer no longer loses text when sending is rejected (pending tool,
  missing key, busy/finalizing state).
- Imported message trees are validated: missing parents, cycles and duplicate
  IDs are repaired.
- Home screen errors (bootstrap/open/create/delete) are shown with retry
  instead of leaving an endless spinner.
- `finish_reason=length` / `content_filter` are surfaced as warnings instead of
  silently being treated as complete answers.
- Renaming no longer loses `title_auto`; custom titles survive restarts.
- Update checks are marked complete only after a valid GitHub response.
- Chat previews, markdown links, LaTeX-in-code and cost estimation were fixed.

### Производительность

- Live streaming render is throttled and long answers temporarily switch to
  plain text; math parsing is disabled for long live responses.
- Import JSON parsing moved to isolates; plaintext migration copies rows in
  batches; branch migration uses one grouped query instead of N+1.
- Lazy attachment parsing for historical messages.
- APK verification runs off the Android main thread.
- Shared HTTP clients for DeepSeek, status probes, updates and FX rates.
- Image uploads from imported chats are limited to three concurrent requests
  and stop when the chat is closed.

## [2.2.0] — 2026-12-06

### Добавлено

- Editing your own messages: long-press a user bubble or tap the pencil icon.
  The edited message becomes a new branch, so the previous version stays
  available through the variant switcher.
- Editable system prompt in Settings with a tools placeholder, a "restore
  default" action and an option to disable it completely. The prompt is sent
  before every request and describes only the tools that are actually enabled.
- Currency rate mirrors: `open.er-api.com`, two `currency-api` mirrors
  (Cloudflare Pages and jsDelivr) and the Bank of Russia daily rates. The
  Sources line in Settings shows which provider was used.

### Исправлено

- Code blocks no longer have a double border: `flutter_markdown_plus` added its
  own `pre` decoration on top of the custom code block.
- The chat no longer jumps to the bottom when an answer starts. The list now
  follows new tokens smoothly only while you are near the bottom; scrolling up
  stops the auto-follow and shows a "jump to latest" button.
- Markdown is rendered during streaming as well, so `**bold**` and other markup
  appear formatted immediately instead of staying raw until the answer ends.
- Attachment uploads show a properly sized thumbnail chip with a small progress
  spinner instead of an oversized spinner next to an empty strip.
- The system prompt now nudges the model to call tools for time, maths and
  real-time data instead of inventing answers.

## [2.1.0] — 2026-12-06

### Добавлено

- API health dot in the app bar: green/yellow/red/grey states, animated colour
  transitions, a breathing pulse for degraded service, and tap/long-press
  details. Status is updated passively from real chat requests (TTFT and HTTP
  status) and rarely via a cached `GET /models` probe. Network loss is reported
  separately from a DeepSeek outage with `connectivity_plus`.
- Tactile and sound feedback for sending, switching modes, copying, model
  changes, tool confirmations and errors, with independent haptics and sound
  switches in Settings.
- Liquid Glass-style press scaling and animated surfaces for the composer,
  pills and send button, plus a smooth theme transition.
- Chat deletion now collapses and fades the row before the history is removed,
  with tactile feedback and a stable list position.

### Исправлено

- Large DeepSeek ZIP imports: archives are streamed to disk instead of being
  unpacked into memory, limits now allow a 1 GB ZIP / 4 GB unpacked with a
  256 MB per-file cap, and size errors show the actual size and the limit.
- ZIP import progress now shows "processed X of Y", keeps a fixed-size dialog,
  and no longer cross-fades chat titles that change too quickly to read.
- The pending-response label only says "searching the web" when a real
  server-side search/read step has arrived; ordinary DeepThink shows
  "thinking" / "preparing an answer".
- Tapping the API status dot shows a themed tooltip that auto-hides and lets
  pointer events through, instead of a snackbar covering the composer.

## [2.0.1] — 2026-12-06

### Исправлено

- Raw exceptions are no longer shown in the UI: onboarding, settings, import,
  export, updates, chat, sharing and tools now use human-readable errors.
- API errors include the next step; raw DeepSeek `error.message` is kept out
  of the interface.
- Update checks distinguish "no update" from "check failed" instead of showing
  "latest version" on a network error.
- File save location is described consistently: `Downloads/DeepChat` on
  Android 10+, app folder on Android 9 and below.
- ZIP import has a dedicated confirmation, reports skipped chats and explains
  an empty result. Export warns that the JSON file contains the full history.
- Attachments disclose that files and photos are uploaded to DeepSeek; voice
  input explains microphone access before the system permission dialog.
- Tools and web search no longer conflict silently: the UI explains that tools
  are unavailable while search is on. Images explain the automatic switch to
  Flash.
- Russian plural forms are fixed: sources, chats, messages, tokens and symbols.
- Effort levels, Search and other mixed-language labels are localized.
- About now links privacy policy, terms, source code, issues, GPL-3.0, component
  licenses, and includes AI and cost disclaimers.
- Signing verification is documented in `docs/SIGNING.md`, including the
  release certificate SHA-256 fingerprint.

### Изменено

- GitHub Releases now use curated notes from `docs/release-notes/<version>.md`
  or the matching CHANGELOG section instead of a bare compare link.
- README, CHANGELOG and ARCHITECTURE were corrected to match actual behavior
  and the real stack.

## [2.0.0] — 2026-12-06

### Безопасность

- SQLCipher encryption for the local history database; the database key is
  stored separately in the Android Keystore.
- Safer imports: path traversal in DeepSeek ZIP archives is blocked, imported
  chats cannot auto-upload arbitrary local files, and existing history is
  never overwritten by conflicting IDs.
- OTA APK verification: package name, signing certificate and versionCode are
  checked by Android PackageManager before opening the installer.
- Android backup disabled; cleartext traffic disabled.
- Markdown images from model output are no longer loaded; external links are
  restricted to HTTP/HTTPS.
- Native filename sanitisation for `save_file`; tool confirmation shows a
  content preview.

### Добавлено

- FTS5 search over message content, chat titles and previews with LIKE fallback.
- Draft persistence during streaming and automatic recovery after process death.
- Release pipeline checks signing secrets and derives a monotonic versionCode
  from `1000 + github.run_number`.

### Изменено

- Settings and FX rates moved from secure storage to SharedPreferences.
- Streaming no longer rebuilds the whole chat or reparses markdown on every
  delta; only the active bubble updates.
- ZIP import and JSON export/import move heavy work off the UI isolate.
- Attachment files are deleted together with their chats when owned by the app.

### Исправлено

- `awaitingTool` status no longer becomes `done` after restart.
- Double-tap request races and Stop/stream finalization races.
- SSE streams without `[DONE]`/`finish_reason` are treated as interrupted.
- Cache hit/miss token accounting and cost estimation.
- v6 migration now preserves branches instead of chaining variants.
- Chat state is reset when switching conversations; delete-all no longer
  leaves a live controller writing into a deleted conversation.

## [1.5.0] — 2026-12-05

### Добавлено

- Copy button in the corner of every code block.
- Import progress dialog with a progress bar, percentage and the name of the
  chat being imported.

### Исправлено

- Long code lines wrap inside the block instead of being clipped on the right.

## [1.4.1] — 2026-12-05

### Исправлено

- Branch switcher is shown on user messages too, so branches created by
  editing a prompt can be flipped.

## [1.4.0] — 2026-12-05

### Добавлено

- Import of the official DeepSeek export (`deepseek_data-*.zip`,
  `export_format_version: 3`): full message tree with branches, images from
  the archive, thinking, search steps and pinned chats.
- Messages are now stored as a tree (`parent_id` + `current_message_id`);
  existing chats are migrated automatically.
- Branch switcher works for any message with siblings.
- Non-image attachments are kept as labels when the export has no file bytes.
- Imported images are uploaded to the Files API lazily on first use.

### Примечания

- The archive is parsed on the UI isolate; very large exports may block the
  interface while importing.

## [1.3.1] — 2026-12-05

### Изменено

- The model selector in the composer is labelled **Flash** / **Pro** and the
  whole pill row fits without horizontal scrolling, even with the microphone
  button.
- Removed the temporary model caption below the composer; full model names
  remain in Settings.

## [1.3.0] — 2026-12-05

### Добавлено

- Files saved by the model go to the public `Downloads/DeepChat` folder through
  MediaStore on Android 10+ and are visible in any file manager.
- **Share** button in the tool card for a saved file.
- Animated update check: rotating spinner and a live status line.

### Исправлено

- Fixed model caption at the bottom of the chat that does not scroll.

## [1.2.1] — 2026-12-05

### Исправлено

- Sending a new message while a tool call is still waiting for confirmation
  is blocked with a hint instead of producing an API error.
- Missing tool results in imported or interrupted history no longer break
  the next request.

## [1.2.0] — 2026-12-05

### Добавлено

- Client-side tools (function calling): current date and time, arithmetic
  calculator, reading a local text file, saving a file.
- Every tool call asks for confirmation in a card with **Разрешить** / **Отклонить**;
  the result is shown in the same card and sent back to the model.
- Tools toggle in settings.

### Примечания

- The DeepSeek API does not allow web-search tools and function tools in the
  same request, so Search mode takes precedence when both are enabled.

## [1.1.1] — 2026-12-05

### Исправлено

- The chat cost in the header and the usage sheet now include regenerated
  branches, not only the visible answer.

## [1.1.0] — 2026-12-05

### Добавлено

- Voice input: on-device speech recognition with a microphone button in the composer.
- Read aloud: any answer can be spoken with the system TTS engine.
- Chat history search by title, preview and full message text.
- Message branching: regenerating keeps earlier answers and the ‹ 1/2 › switcher flips between them.
- Export a single chat as Markdown, export and import the whole history as JSON.

### Исправлено

- The history filter no longer stays applied after the drawer is closed.

## [1.0.3] — 2026-12-05

### Добавлено

- OLED theme with a true black interface.

### Исправлено

- The keyboard no longer flashes when opening the chat drawer.
- All web-search results are visible: the source list expands to show every hit.

## [1.0.2] — 2026-12-05

### Изменено

- Release notes in the update dialog are rendered as markdown.

## [1.0.1] — 2026-12-05

### Добавлено

- Branded adaptive launcher icon (gradient sparkle) instead of the Flutter default.
- Unit tests for update version comparison.

### Изменено

- Settings footer now shows the project and license instead of a phase marker.

## [1.0.0] — 2026-12-05

First public release.

### Добавлено

- Streaming chat against the DeepSeek Chat Completions API with `deepseek-flash` and `deepseek-v4-pro`.
- DeepThink mode: `reasoning_content` panel, `low` / `high` / `max` effort, collapsible reasoning.
- Web search and URL reading through the server-side `deepseek_web_search` / `deepseek_read_url` tools:
  query cards, source list, inline citation links.
- Attachments: images (vision), PDF / Word / PowerPoint (layout recognition), plain text, spreadsheets and ebooks.
- Markdown with tables, code blocks and native LaTeX rendering.
- Token usage and cost per reply, peak/off-peak pricing, RUB / USD / CNY / EUR with daily FX refresh.
- Local SQLite history with rename, pin and delete.
- API key onboarding with validation, stored in the Android Keystore.
- Over-the-air updates through GitHub Releases with in-app download and install.
- Automatic retry on transient transport failures before the first token.

### Безопасность

- No backend and no telemetry; requests go directly to `api.deepseek.com`.
- Release builds signed with a dedicated keystore; the key is never committed.
