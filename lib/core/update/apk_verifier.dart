import 'package:flutter/services.dart';

class ApkVerificationResult {
  const ApkVerificationResult({
    required this.packageName,
    required this.versionCode,
    required this.versionName,
  });

  final String packageName;
  final int versionCode;
  final String versionName;

  static ApkVerificationResult fromMap(Object? raw) {
    if (raw is! Map) {
      throw const FormatException('Некорректный ответ проверки APK');
    }
    return ApkVerificationResult(
      packageName: raw['packageName'] as String? ?? '',
      versionCode: (raw['versionCode'] as num?)?.toInt() ?? 0,
      versionName: raw['versionName'] as String? ?? '',
    );
  }
}

/// Проверяет скачанный APK нативным `PackageManager`: имя пакета, подпись
/// и отсутствие downgrade. Это защищает от подмены файла обновления.
class ApkVerifier {
  static const MethodChannel _channel = MethodChannel(
    'io.github.hoiz1668.ownkey/storage',
  );

  static Future<ApkVerificationResult> verify(String path) async {
    final raw = await _channel.invokeMethod<Object?>('verifyApk', {
      'path': path,
    });
    return ApkVerificationResult.fromMap(raw);
  }
}
