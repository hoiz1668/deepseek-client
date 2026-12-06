# Настройка окружения (Windows)

Всё поставлено **портативно, без прав администратора** и без Android Studio.

## Что установлено

| Компонент | Путь | Версия |
|---|---|---|
| Flutter | `C:\Users\afkho\dev\tools\flutter` | 3.50.1 (stable) |
| Dart | там же | 3.14.0 |
| JDK (Temurin) | `C:\Users\afkho\dev\tools\jdk-17` | 17.0.21.1+2 |
| Android SDK | `C:\Users\afkho\dev\tools\android-sdk` | platform 36, build-tools 36.0.0 |
| platform-tools (adb) | `...\android-sdk\platform-tools` | 37.0.3 |
| cmdline-tools | `...\android-sdk\cmdline-tools\latest` | 24.0.0 |
| NDK | `...\android-sdk\ndk\28.2.13676358` | 28.2 (по умолчанию у Flutter) |

## Переменные окружения (уровень пользователя)

```
JAVA_HOME      = C:\Users\afkho\dev\tools\jdk-17
ANDROID_HOME   = C:\Users\afkho\dev\tools\android-sdk
ANDROID_SDK_ROOT = C:\Users\afkho\dev\tools\android-sdk
Path          += %JAVA_HOME%\bin;%ANDROID_HOME%\platform-tools;%ANDROID_HOME%\cmdline-tools\latest\bin
```

Новые терминалы подхватят их автоматически. Текущий OpenCode-процесс — только после перезапуска.

Flutter настроен через:

```powershell
flutter config --android-sdk "C:\Users\afkho\dev\tools\android-sdk"
flutter config --jdk-dir "C:\Users\afkho\dev\tools\jdk-17"
```

## Версии, которые ожидает Flutter 3.50

- `compileSdk = 36`, `targetSdk = 36`, `minSdk = 24`, `ndkVersion = 28.2.13676358`
- Java/Kotlin toolchain: 17

## Сборка

```powershell
cd "C:\Users\afkho\Desktop\miene project\deepseek_api_app"
flutter pub get
flutter build apk --debug                          # debug APK
flutter build apk --release                        # release (key.properties в android/ или OWNKEY_SIGNING_DIR)
flutter build appbundle --release                  # AAB для Google Play
```

Готовый файл: `build\app\outputs\flutter-apk\app-debug.apk`.

Проверено на этой машине: `flutter build apk --debug` → `√ Built`, пакет `io.github.hoiz1668.ownkey`, minSdk 24, targetSdk 36. Первая сборка ~7 минут (Gradle скачивает зависимости), последующие — секунды.

Debug-APK весит ~150 МБ, потому что содержит все ABI и отладочные символы. Release-сборка с `--split-per-abi` — около 20 МБ на архитектуру.

## Телефон

1. На телефоне: «Настройки → О телефоне → Номер сборки» — 7 тапов, включаются «Параметры разработчика».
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
- `No Java executable found` → добавить `%JAVA_HOME%\bin` в `Path`, перезапустить терминал.
- Долгая первая сборка — норма: Gradle скачивает дистрибутив и зависимости (~5–10 минут один раз).
- Ошибка про NDK → установить: `sdkmanager "ndk/28.2.13676358"`.
