# Проверка релизного APK

Все релизы Ownkey Chat собираются GitHub Actions из этого репозитория и подписываются одним и тем же release-сертификатом. Debug-подпись для релизов не используется: если release-keystore не настроен, сборка завершается ошибкой.

## Сертификат

- **Subject DN:** `CN=DeepChat, OU=Android, O=DeepChat, C=RU` — сертификат выпущен до переименования. DN не меняется: иначе изменится fingerprint и обновления перестанут устанавливаться.
- **SHA-256 fingerprint:** `31e73eb58536b1440284e44121116647600812e6260525e916652af9c249042f`
- **SHA-1 fingerprint:** `ee579b66787cc17ce05c3ef96551f37a55755f7f`

Fingerprint относится к текущему release-ключу. Если он изменится, обновление поверх установленного приложения не установится — это ожидаемое поведение.

## Как проверить скачанный APK

Нужен `apksigner` из Android SDK build-tools.

```bash
apksigner verify --print-certs ownkey-v2.0.0.apk
sha256sum ownkey-v2.0.0.apk
```

Сверьте SHA-256 сертификата с fingerprint выше. SHA-256 самого APK сравните с digest ассета на странице GitHub Release или через GitHub API:

```bash
curl -s https://api.github.com/repos/hoiz1668/deepseek-client/releases/latest \
  | grep -A2 '"name": "Ownkey Chat'
```

## Что проверяет само приложение

Перед открытием системного установщика Ownkey Chat проверяет:

- имя пакета `io.github.hoiz1668.ownkey`;
- совпадение сертификата подписи с установленным приложением;
- отсутствие downgrade: versionCode нового APK не ниже установленного.

Это защищает от подмены файла, но не заменяет проверку fingerprint вручную.

## Правила безопасной установки

- Скачивайте APK только со страницы [GitHub Releases](https://github.com/hoiz1668/deepseek-client/releases/latest).
- Не устанавливайте APK с зеркал, файлообменников и из личных сообщений.
- Если fingerprint не совпадает, удалите файл и сообщите о проблеме через [GitHub Issues](https://github.com/hoiz1668/deepseek-client/issues).
