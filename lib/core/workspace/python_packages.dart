import 'dart:convert';

import 'package:flutter/services.dart';

import '../../l10n/app_strings.dart';
import 'package_installer.dart';

/// Описание библиотеки, доступной Python-раннеру Workspace.
class PythonLibrary {
  const PythonLibrary({
    required this.name,
    required this.version,
    required this.summaryRu,
    required this.summaryEn,
  });

  final String name;
  final String version;
  final String summaryRu;
  final String summaryEn;

  String summary(String languageCode) =>
      languageCode == 'en' ? summaryEn : summaryRu;
}

/// Манифест встроенных библиотек и allowlist пакетов для автономной установки.
///
/// Источник правды — `assets/python_packages.json`; [fallback] нужен только
/// на случай повреждённого или отсутствующего ассета (например, в unit-тестах
/// без загруженного asset bundle).
class PythonPackagesManifest {
  const PythonPackagesManifest({
    required this.pythonVersion,
    required this.bundled,
    required this.installableAllowlist,
    required this.installablePackages,
  });

  static const String assetPath = 'assets/python_packages.json';

  /// Пакеты, которые агент может устанавливать в автономном режиме без
  /// отдельного подтверждения (при включённой настройке `allowWorkspacePackages`).
  static const List<String> defaultAllowlist = [
    'click',
    'colorama',
    'packaging',
    'six',
    'typing-extensions',
  ];

  static const Map<String, PinnedPythonPackage> defaultPinnedPackages = {
    'click': PinnedPythonPackage(
      name: 'click',
      version: '8.5.1',
      sha256: '8bb5376d2006950386f8c6427613334a2acadc5f559cb80e638d00b4df957e37',
    ),
    'colorama': PinnedPythonPackage(
      name: 'colorama',
      version: '0.4.6',
      sha256: '4f1d9991f5acc0ca119f9d443620b77f9d6b33703e51011c16baf57afb285fc6',
    ),
    'packaging': PinnedPythonPackage(
      name: 'packaging',
      version: '26.4',
      sha256: '81383611a09c1bc0b08b76e0fd5829d7c6824c65b27a6aee339da133f4233ea2',
    ),
    'six': PinnedPythonPackage(
      name: 'six',
      version: '1.17.0',
      sha256: '4721f391ed90541fddacab5acf947aa0d3dc7d27b2e1e8eda2be8970586c3274',
    ),
    'typing-extensions': PinnedPythonPackage(
      name: 'typing-extensions',
      version: '4.16.0',
      sha256: '481caa481374e813c1b176ada14e97f1f67a4539ce9cfeb3f350d78d6370c2e8',
    ),
  };

  static const PythonPackagesManifest fallback = PythonPackagesManifest(
    pythonVersion: '3.14',
    bundled: [
      PythonLibrary(
        name: 'requests',
        version: '2.34.2',
        summaryRu: 'Удобный HTTP-клиент: GET, POST, JSON, заголовки и сессии.',
        summaryEn:
            'Ergonomic HTTP client: GET, POST, JSON, headers and sessions.',
      ),
      PythonLibrary(
        name: 'certifi',
        version: '2026.11.20',
        summaryRu: 'Проверенный набор корневых CA-сертификатов для HTTPS.',
        summaryEn: 'Curated bundle of root CA certificates for HTTPS.',
      ),
      PythonLibrary(
        name: 'urllib3',
        version: '2.8.0',
        summaryRu:
            'Низкоуровневый HTTP-клиент с пулами соединений и повторами.',
        summaryEn: 'Low-level HTTP client with connection pools and retries.',
      ),
      PythonLibrary(
        name: 'idna',
        version: '3.22',
        summaryRu: 'Поддержка интернационализированных доменных имён (IDNA).',
        summaryEn: 'Internationalized domain names (IDNA) support.',
      ),
      PythonLibrary(
        name: 'charset-normalizer',
        version: '3.5.3',
        summaryRu: 'Определение кодировки текста и ответов сервера.',
        summaryEn:
            'Character encoding detection for text and server responses.',
      ),
    ],
    installableAllowlist: defaultAllowlist,
    installablePackages: defaultPinnedPackages,
  );

  final String pythonVersion;
  final List<PythonLibrary> bundled;
  final List<String> installableAllowlist;

  /// Нормализованное имя -> закреплённая версия и SHA-256 wheel.
  final Map<String, PinnedPythonPackage> installablePackages;

  /// Манифест, загруженный при старте приложения; до загрузки — fallback,
  /// чтобы проверки были безопасными и в unit-тестах без asset bundle.
  static PythonPackagesManifest current = fallback;

  static String normalizePackageName(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'[-_.]+'), '-');

  static PinnedPythonPackage? pinnedPackage(String name) =>
      current.installablePackages[normalizePackageName(name)];

  static bool isAllowlistedPackage(String name, {String? version}) {
    final pin = pinnedPackage(name);
    if (pin == null) return false;
    if (version != null && version.trim().isNotEmpty) {
      return pin.version == version.trim();
    }
    return true;
  }

  static Future<PythonPackagesManifest> load({AssetBundle? bundle}) async {
    try {
      final raw = await (bundle ?? rootBundle).loadString(assetPath);
      final manifest = parse(raw);
      current = manifest;
      return manifest;
    } catch (_) {
      current = fallback;
      return fallback;
    }
  }

  static PythonPackagesManifest parse(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Python packages manifest is not an object');
    }
    final python = decoded['python'];
    final bundledRaw = decoded['bundled'];
    final allowRaw = decoded['installable_allowlist'];
    final pinnedRaw = decoded['installable_packages'];
    if (python is! String || bundledRaw is! List) {
      throw const FormatException('Python packages manifest is invalid');
    }
    final bundled = <PythonLibrary>[];
    for (final item in bundledRaw) {
      if (item is! Map) continue;
      final name = item['name'];
      final version = item['version'];
      final summary = item['summary'];
      if (name is! String || version is! String || summary is! Map) continue;
      bundled.add(
        PythonLibrary(
          name: name,
          version: version,
          summaryRu: summary['ru'] is String ? summary['ru'] as String : '',
          summaryEn: summary['en'] is String ? summary['en'] as String : '',
        ),
      );
    }
    final allowlist = <String>[];
    if (allowRaw is List) {
      for (final item in allowRaw) {
        if (item is String && !allowlist.contains(item)) allowlist.add(item);
      }
    }
    if (bundled.isEmpty) {
      throw const FormatException('Python packages manifest has no packages');
    }
    final effectiveAllow = allowlist.isEmpty ? defaultAllowlist : allowlist;
    final pinned = <String, PinnedPythonPackage>{};
    if (pinnedRaw is Map) {
      for (final entry in pinnedRaw.entries) {
        if (entry.key is! String || entry.value is! Map) continue;
        final item = entry.value as Map;
        final version = item['version'];
        final sha256 = item['sha256'];
        if (version is! String ||
            !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._+-]{0,99}$').hasMatch(version) ||
            sha256 is! String ||
            !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(sha256)) {
          throw const FormatException('Python packages manifest pin is invalid');
        }
        final normalized = normalizePackageName(entry.key as String);
        pinned[normalized] = PinnedPythonPackage(
          name: normalized,
          version: version,
          sha256: sha256.toLowerCase(),
        );
      }
    }
    // Каждый пакет из allowlist обязан иметь закреплённую версию и хеш:
    // иначе автономная установка не должна разрешать произвольную версию.
    for (final name in effectiveAllow) {
      if (!pinned.containsKey(normalizePackageName(name))) {
        throw const FormatException('Python packages manifest is missing pins');
      }
    }
    return PythonPackagesManifest(
      pythonVersion: python,
      bundled: List.unmodifiable(bundled),
      installableAllowlist: List.unmodifiable(effectiveAllow),
      installablePackages: Map.unmodifiable(pinned),
    );
  }
}

/// Локализованный текст ошибки установки пакета.
String packageInstallErrorText(AppStrings l10n, PackageInstallException error) {
  final details = error.details ?? '';
  return switch (error.code) {
    'invalidName' => l10n.t('tool.packageInvalidName'),
    'invalidVersion' => l10n.t('tool.packageInvalidVersion'),
    'notFound' => l10n.t('tool.packageNotFound'),
    'network' => l10n.t('tool.packageNetwork'),
    'noPureWheel' => l10n.t('tool.packageNoPureWheel'),
    'nativeUnsupported' => l10n.t('tool.packageNativeUnsupported'),
    'hasDependencies' => l10n.t('tool.packageHasDependencies', {
      'deps': details,
    }),
    'checksum' => l10n.t('tool.packageChecksum'),
    'tooLarge' => l10n.t('tool.packageTooLarge'),
    'archiveUnsafe' => l10n.t('tool.packageArchiveUnsafe'),
    'untrustedUrl' => l10n.t('tool.packageUntrustedUrl'),
    'tooMany' => l10n.t('tool.packageTooMany'),
    'totalSize' => l10n.t('tool.packageTotalSize'),
    'brokenLock' => l10n.t('tool.packageBrokenLock'),
    'brokenMetadata' => l10n.t('tool.packageNetwork'),
    'notAllowlisted' => l10n.t('tool.packageNotAllowlisted'),
    'versionNotAllowed' => l10n.t('tool.packageVersionNotAllowed'),
    'io' => l10n.t('tool.packageFailed'),
    _ => l10n.t('tool.packageFailed'),
  };
}
