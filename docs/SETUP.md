# Сборка и окружение (Windows)

## Требования

| Компонент | Версия |
|---|---|
| Flutter | 3.50.1 (stable) |
| Dart | 3.14.0 |
| JDK | Temurin 17 |
| Android SDK | platform 36, build-tools 36.0.0 |
| Android NDK | 28.2.13676358 |
| platform-tools (adb) | 37.0.3+ |

Достаточно Android SDK без Android Studio: нужны `platform-tools`, `cmdline-tools` и указанные выше пакеты SDK.

## Окружение

Укажите пути к JDK и Android SDK:

```text
JAVA_HOME        = <JDK 17>
ANDROID_HOME     = <Android SDK>
ANDROID_SDK_ROOT = <Android SDK>
Path            += %JAVA_HOME%\bin;%ANDROID_HOME%\platform-tools;%ANDROID_HOME%\cmdline-tools\latest\bin
```

Откройте новый терминал и привяжите SDK к Flutter:

```powershell
flutter config --android-sdk "<Android SDK>"
flutter config --jdk-dir "<JDK 17>"
```

## Сборка

В приложение встроен CPython для Python-раннера. Перед любой Android-сборкой упакуйте `python_app` и зависимости из `python_app/requirements.txt`, иначе Gradle завершится ошибкой.

Release на Windows:

```powershell
flutter pub get
.\tool\build_android_release.ps1
```

Debug или `flutter run`:

```powershell
$env:SERIOUS_PYTHON_VERSION = "3.14"
$env:SERIOUS_PYTHON_APP = (Join-Path (Get-Location) "build\serious_python_app")
$env:SERIOUS_PYTHON_SITE_PACKAGES = (Join-Path (Get-Location) "build\serious_python_site_packages")
New-Item -ItemType Directory -Force -Path $env:SERIOUS_PYTHON_APP, $env:SERIOUS_PYTHON_SITE_PACKAGES | Out-Null
dart run serious_python:main package python_app -p Android -r -r -r python_app/requirements.txt
flutter run
```

Артефакты:

- release: `build\app\outputs\flutter-apk\app-release.apk`, только `arm64-v8a`, около 53 МБ;
- debug: `build\app\outputs\flutter-apk\app-debug.apk`, отдельный `applicationId` `io.github.hoiz1668.ownkey.debug` — ставится рядом с release и не заменяет его данные.

Release-подпись настраивается через `android/key.properties` и `android/app/release.jks` или каталог `OWNKEY_SIGNING_DIR`; без неё release-сборка завершается ошибкой. Для распространения используйте только APK из GitHub Releases.

## Тесты

```powershell
flutter analyze --no-fatal-infos
flutter test
```

Device-тест большого чата (5 000 сообщений в реальной SQLCipher-базе):

```powershell
flutter test integration_test/large_chat_seed_test.dart -d <id-устройства>
```

## Устройство

1. «Настройки → О телефоне → Номер сборки» — 7 тапов, включите «Параметры разработчика».
2. «Для разработчиков → Отладка по USB» — включите.
3. Подключите кабель и подтвердите разрешение отладки на телефоне.
4. Проверьте подключение:

```powershell
adb devices
flutter devices
```

Запуск и установка готового APK:

```powershell
flutter run -d <id-устройства>
adb install -r build\app\outputs\flutter-apk\app-debug.apk
```

## Диагностика

- `Unable to locate Android SDK` → `flutter config --android-sdk <путь>`.
- `No Java executable found` → добавьте `%JAVA_HOME%\bin` в `Path`, перезапустите терминал.
- Долгая первая сборка — норма: Gradle скачивает дистрибутив и зависимости.
- Ошибка про NDK → `sdkmanager "ndk/28.2.13676358"`.
