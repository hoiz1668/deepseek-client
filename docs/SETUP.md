# Настройка окружения (Windows)

## Требования

| Компонент | Версия |
|---|---|
| Flutter | 3.50.1 (stable) |
| Dart | 3.14.0 |
| JDK | Temurin 17 |
| Android SDK | platform 36, build-tools 36.0.0 |
| Android NDK | 28.2.13676358 |
| platform-tools (adb) | 37.0.3+ |

Достаточно Android SDK без Android Studio: нужны `platform-tools`,
`cmdline-tools` и указанные выше пакеты SDK.

## Переменные окружения

Укажите пути к своим установкам JDK и Android SDK:

```text
JAVA_HOME        = <JDK 17>
ANDROID_HOME     = <Android SDK>
ANDROID_SDK_ROOT = <Android SDK>
Path            += %JAVA_HOME%\bin;%ANDROID_HOME%\platform-tools;%ANDROID_HOME%\cmdline-tools\latest\bin
```

После изменения переменных откройте новый терминал. Затем привяжите SDK к
Flutter:

```powershell
flutter config --android-sdk "<Android SDK>"
flutter config --jdk-dir "<JDK 17>"
```

## Сборка

В приложение встроен CPython для Python-раннера. Поэтому перед **любой**
Android-сборкой нужно упаковать `python_app` и выставить переменные
`SERIOUS_PYTHON_APP` и `SERIOUS_PYTHON_SITE_PACKAGES`, иначе Gradle завершится
ошибкой. Для release на Windows:

```powershell
flutter pub get
.\tool\build_android_release.ps1
```

Для debug/`flutter run`:

```powershell
$env:SERIOUS_PYTHON_VERSION = "3.14"
$env:SERIOUS_PYTHON_APP = (Join-Path (Get-Location) "build\serious_python_app")
$env:SERIOUS_PYTHON_SITE_PACKAGES = (Join-Path (Get-Location) "build\serious_python_site_packages")
New-Item -ItemType Directory -Force -Path $env:SERIOUS_PYTHON_APP, $env:SERIOUS_PYTHON_SITE_PACKAGES | Out-Null
dart run serious_python:main package python_app -p Android
flutter run
```

Готовый debug-файл: `build\app\outputs\flutter-apk\app-debug.apk`.
Release-APK собирается только под `arm64-v8a` и весит около 51 МБ.

Debug-сборка использует `applicationId` `io.github.hoiz1668.ownkey.debug`, поэтому
ставится рядом с release-версией и не заменяет её данные.

## Тесты

```powershell
flutter analyze --no-fatal-infos
flutter test
```

Device-тест большого чата (5 000 сообщений в реальной SQLCipher-базе, подгрузка,
сохранение позиции и дальний переход):

```powershell
flutter test integration_test/large_chat_seed_test.dart -d <id-устройства>
```

Первая сборка занимает несколько минут: Gradle скачивает зависимости и
Python-рантайм. Debug-APK содержит отладочные символы и весит больше
release-сборки; для распространения используйте APK из GitHub Releases.

## Телефон

1. На телефоне: «Настройки → О телефоне → Номер сборки» — 7 тапов, включаются
   «Параметры разработчика».
2. «Для разработчиков → Отладка по USB» — включить.
3. Подключить кабелем, на телефоне подтвердить «Разрешить отладку».
4. Проверка:

```powershell
adb devices
flutter devices
```

Должно появиться устройство в статусе `device`.

Запуск на телефоне:

```powershell
flutter run -d <id-устройства>
```

Установка готового APK без Flutter:

```powershell
adb install -r build\app\outputs\flutter-apk\app-debug.apk
```

## Если что-то пошло не так

- `Unable to locate Android SDK` → `flutter config --android-sdk <путь>`.
- `No Java executable found` → добавить `%JAVA_HOME%\bin` в `Path`,
  перезапустить терминал.
- Долгая первая сборка — норма: Gradle скачивает дистрибутив и зависимости.
- Ошибка про NDK → установить: `sdkmanager "ndk/28.2.13676358"`.
