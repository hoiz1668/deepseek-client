import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../../l10n/app_strings.dart';
import 'github_roots.dart';

class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.tag,
    required this.notes,
    required this.apkUrl,
    this.sizeBytes = 0,
    this.publishedAt,
  });

  final String version;
  final String tag;
  final String notes;
  final String apkUrl;
  final int sizeBytes;
  final DateTime? publishedAt;
}

class UpdateCheckResult {
  const UpdateCheckResult({this.update, this.error});

  final AppUpdate? update;
  final String? error;

  bool get failed => error != null;
}

class UpdateCancelled implements Exception {
  const UpdateCancelled();
}

/// Обновления «по воздуху» через GitHub Releases.
class UpdateService {
  UpdateService({http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? _createClient;

  /// HTTP-клиент с системными корнями плюс ISRG Root X1.
  ///
  /// GitHub отдаёт файлы релизов через `release-assets.githubusercontent.com`
  /// с сертификатом Let's Encrypt. На Android 7.0 и ниже этого корня нет в
  /// системном хранилище, поэтому стандартный клиент падает с
  /// `HandshakeException` на скачивании APK (хотя `api.github.com` работает).
  static http.Client _createClient() {
    final context = SecurityContext(withTrustedRoots: true);
    try {
      context.setTrustedCertificatesBytes(utf8.encode(isrgRootX1Pem));
    } catch (_) {
      // Если корень добавить не удалось, остаются системные сертификаты.
    }
    return IOClient(HttpClient(context: context));
  }

  static const String owner = 'hoiz1668';
  static const String repo = 'deepseek-client';

  static const int maxApkBytes = 200 * 1024 * 1024;

  static const String _lastCheckKey = 'update_last_check_v1';
  static const Duration _checkInterval = Duration(hours: 24);

  /// Разрешаем скачивать APK только с HTTPS-хостов GitHub.
  static bool isTrustedApkUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.hasPort && uri.port != 443)) {
      return false;
    }
    final host = uri.host.toLowerCase();
    if (host == 'github.com') {
      // Только конкретный релиз этого репозитория, а не любой файл GitHub.
      final parts = uri.pathSegments;
      return parts.length >= 6 &&
          parts[0] == owner &&
          parts[1] == repo &&
          parts[2] == 'releases' &&
          parts[3] == 'download';
    }
    return host == 'objects.githubusercontent.com' ||
        host == 'githubusercontent.com' ||
        host.endsWith('.githubusercontent.com');
  }

  final http.Client Function() _clientFactory;
  http.Client? _client;
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );

  http.Client _httpClient() => _client ??= _clientFactory();

  void close() {
    _client?.close();
    _client = null;
  }

  /// Возвращает обновление, если на GitHub есть релиз новее установленного,
  /// либо ошибку, если проверка не удалась.
  Future<UpdateCheckResult> checkForUpdate({bool force = false}) async {
    if (!force && !await _shouldCheck()) return const UpdateCheckResult();

    try {
      final response = await _httpClient()
          .get(
            Uri.parse(
              'https://api.github.com/repos/$owner/$repo/releases/latest',
            ),
            headers: {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'OwnkeyChat-Android',
            },
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        return UpdateCheckResult(
          error: AppStrings.current.t('update.githubError'),
        );
      }

      final json = jsonDecode(response.body);
      if (json is! Map<String, dynamic>) {
        return UpdateCheckResult(
          error: AppStrings.current.t('update.badResponse'),
        );
      }
      if (json['draft'] == true) {
        await _markChecked();
        return const UpdateCheckResult();
      }

      final tag = (json['tag_name'] as String? ?? '').trim();
      final latest = _normalizeVersion(tag);
      if (latest.isEmpty) {
        return UpdateCheckResult(
          error: AppStrings.current.t('update.noVersion'),
        );
      }

      final info = await PackageInfo.fromPlatform();
      if (_compareVersions(latest, info.version) <= 0) {
        await _markChecked();
        return const UpdateCheckResult();
      }

      final assets = json['assets'];
      String? apkUrl;
      var size = 0;
      if (assets is List) {
        for (final asset in assets) {
          if (asset is! Map<String, dynamic>) continue;
          final name = (asset['name'] as String? ?? '').toLowerCase();
          if (name.endsWith('.apk')) {
            apkUrl = asset['browser_download_url'] as String?;
            size = asset['size'] as int? ?? 0;
            break;
          }
        }
      }
      if (apkUrl == null || !isTrustedApkUrl(apkUrl)) {
        return UpdateCheckResult(error: AppStrings.current.t('update.noApk'));
      }
      if (size > maxApkBytes) {
        return UpdateCheckResult(
          error: AppStrings.current.t('update.apkTooBig'),
        );
      }

      await _markChecked();
      return UpdateCheckResult(
        update: AppUpdate(
          version: latest,
          tag: tag,
          notes: (json['body'] as String? ?? '').trim(),
          apkUrl: apkUrl,
          sizeBytes: size,
          publishedAt: DateTime.tryParse(json['published_at'] as String? ?? ''),
        ),
      );
    } catch (_) {
      return UpdateCheckResult(
        error: AppStrings.current.t('update.checkFailed'),
      );
    }
  }

  /// Скачивает APK релиза во временную папку.
  Future<File> download(
    AppUpdate update, {
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() ?? false) throw const UpdateCancelled();
    if (!isTrustedApkUrl(update.apkUrl)) {
      throw const FormatException('Недоверенный адрес обновления');
    }
    if (update.sizeBytes > maxApkBytes) {
      throw HttpException('Обновление слишком большое');
    }

    final request = http.Request('GET', Uri.parse(update.apkUrl));
    request.headers['User-Agent'] = 'OwnkeyChat-Android';
    final response = await _httpClient()
        .send(request)
        .timeout(const Duration(seconds: 30));

    // В http/IOClient итоговый адрес после редиректов находится в url
    // (BaseResponseWithUrl), а request.url остаётся исходным.
    final finalUrl = response is http.BaseResponseWithUrl
        ? (response as http.BaseResponseWithUrl).url
        : response.request?.url;
    if (finalUrl != null && !isTrustedApkUrl(finalUrl.toString())) {
      throw HttpException('Редирект обновления на недоверенный адрес');
    }
    if (response.statusCode != 200) {
      throw HttpException(
        'Не удалось скачать обновление',
        uri: response.request?.url,
      );
    }
    if (response.contentLength != null &&
        response.contentLength! > maxApkBytes) {
      throw HttpException('Обновление слишком большое');
    }

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/ownkey-${update.version}.apk');
    if (await file.exists()) await file.delete();

    final total = response.contentLength ?? update.sizeBytes;
    if (total > maxApkBytes) {
      throw HttpException('Обновление слишком большое');
    }

    var received = 0;
    try {
      final sink = file.openWrite();
      try {
        await for (final chunk in response.stream.timeout(
          const Duration(minutes: 2),
        )) {
          if (isCancelled?.call() ?? false) {
            throw const UpdateCancelled();
          }
          received += chunk.length;
          if (received > maxApkBytes) {
            throw HttpException('Обновление слишком большое');
          }
          sink.add(chunk);
          if (total > 0) onProgress?.call(received / total);
        }
      } finally {
        await sink.close();
      }

      if (total > 0 && received != total) {
        throw HttpException('Загрузка обновления неполная');
      }
    } catch (_) {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
      rethrow;
    }

    return file;
  }

  Future<bool> _shouldCheck() async {
    try {
      final raw = await _storage.read(key: _lastCheckKey);
      if (raw == null) return true;
      final at = DateTime.tryParse(raw);
      if (at == null) return true;
      return DateTime.now().difference(at) > _checkInterval;
    } catch (_) {
      return true;
    }
  }

  Future<void> _markChecked() async {
    try {
      await _storage.write(
        key: _lastCheckKey,
        value: DateTime.now().toIso8601String(),
      );
    } catch (_) {}
  }

  /// true, если релиз `latest` новее установленной версии `current`.
  static bool isNewer({required String latest, required String current}) {
    final normalized = _normalizeVersion(latest);
    if (normalized.isEmpty) return false;
    return _compareVersions(normalized, current) > 0;
  }

  static String _normalizeVersion(String tag) {
    var value = tag.trim();
    if (value.startsWith('v') || value.startsWith('V')) {
      value = value.substring(1);
    }
    final match = RegExp(r'^\d+(\.\d+)*').firstMatch(value);
    return match?.group(0) ?? '';
  }

  static int _compareVersions(String a, String b) {
    final left = a.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final right = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final length = left.length > right.length ? left.length : right.length;
    for (var i = 0; i < length; i++) {
      final l = i < left.length ? left[i] : 0;
      final r = i < right.length ? right[i] : 0;
      if (l != r) return l > r ? 1 : -1;
    }
    return 0;
  }
}
