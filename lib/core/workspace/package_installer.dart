import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'workspace_service.dart';

/// Ошибка установки пакета. Код используется для локализации сообщения в UI и
/// инструменте агента, а [details] содержит безопасное пояснение (имя пакета,
/// список зависимостей и т.п.).
class PackageInstallException implements Exception {
  const PackageInstallException(this.code, [this.details]);

  final String code;
  final String? details;

  @override
  String toString() => details == null ? code : '$code: $details';
}

/// Разрешённая версия и SHA-256 pure-wheel пакета для автономной установки.
class PinnedPythonPackage {
  const PinnedPythonPackage({
    required this.name,
    required this.version,
    required this.sha256,
  });

  final String name;
  final String version;
  final String sha256;
}

/// Описание установленного в Workspace pure-Python пакета.
class InstalledPackage {
  const InstalledPackage({
    required this.name,
    required this.version,
    required this.sha256,
    required this.sizeBytes,
    required this.installedAt,
  });

  final String name;
  final String version;
  final String sha256;
  final int sizeBytes;
  final DateTime installedAt;

  Map<String, dynamic> toJson() => {
    'name': name,
    'version': version,
    'sha256': sha256,
    'size_bytes': sizeBytes,
    'installed_at': installedAt.toUtc().toIso8601String(),
  };

  static InstalledPackage fromJson(Object? raw) {
    if (raw is! Map) {
      throw const PackageInstallException('brokenLock');
    }
    final name = raw['name'];
    final version = raw['version'];
    final sha256 = raw['sha256'];
    final size = raw['size_bytes'];
    final installedAt = raw['installed_at'];
    if (name is! String ||
        version is! String ||
        sha256 is! String ||
        size is! num ||
        size < 0 ||
        installedAt is! String) {
      throw const PackageInstallException('brokenLock');
    }
    if (!_isSafePackageName(name) ||
        !_isSafeVersion(version) ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha256)) {
      throw const PackageInstallException('brokenLock');
    }
    final DateTime parsed;
    try {
      parsed = DateTime.parse(installedAt);
    } catch (_) {
      throw const PackageInstallException('brokenLock');
    }
    return InstalledPackage(
      name: name,
      version: version,
      sha256: sha256,
      sizeBytes: size.toInt(),
      installedAt: parsed,
    );
  }
}

class WorkspacePackageLock {
  const WorkspacePackageLock({this.packages = const []});

  final List<InstalledPackage> packages;

  Map<String, dynamic> toJson() => {
    'schema': 1,
    'packages': [for (final package in packages) package.toJson()],
  };

  static WorkspacePackageLock fromJson(Object? raw) {
    if (raw is! Map || raw['schema'] != 1) {
      throw const PackageInstallException('brokenLock');
    }
    final entries = raw['packages'];
    if (entries is! List) {
      throw const PackageInstallException('brokenLock');
    }
    final packages = <InstalledPackage>[];
    final seen = <String>{};
    for (final entry in entries) {
      final package = InstalledPackage.fromJson(entry);
      if (!seen.add(package.name.toLowerCase())) {
        throw const PackageInstallException('brokenLock');
      }
      packages.add(package);
    }
    return WorkspacePackageLock(packages: List.unmodifiable(packages));
  }
}

/// Хранилище lock-файла `.ownkey/packages.json` и распакованных пакетов
/// `.ownkey/packages/<name>-<version>` внутри Workspace.
class WorkspacePackageStore {
  const WorkspacePackageStore(this.workspace);

  static const int maxLockBytes = 256 * 1024;

  final WorkspaceService workspace;

  Future<Directory> internalDirectory() async {
    final root = await workspace.root();
    final dir = Directory(p.join(root.path, '.ownkey'));
    if (await Link(dir.path).exists()) {
      throw const PackageInstallException('archiveUnsafe');
    }
    await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> packagesDirectory() async {
    final internal = await internalDirectory();
    final dir = Directory(p.join(internal.path, 'packages'));
    if (await Link(dir.path).exists()) {
      throw const PackageInstallException('archiveUnsafe');
    }
    await dir.create(recursive: true);
    return dir;
  }

  Future<File> lockFile() async {
    final internal = await internalDirectory();
    final file = File(p.join(internal.path, 'packages.json'));
    if (await Link(file.path).exists()) {
      throw const PackageInstallException('archiveUnsafe');
    }
    return file;
  }

  Future<WorkspacePackageLock> readLock() async {
    final file = await lockFile();
    if (!await file.exists()) return const WorkspacePackageLock();
    try {
      final length = await file.length();
      if (length > maxLockBytes) {
        throw const PackageInstallException('brokenLock');
      }
      final decoded = jsonDecode(await file.readAsString());
      return WorkspacePackageLock.fromJson(decoded);
    } on PackageInstallException {
      rethrow;
    } catch (_) {
      throw const PackageInstallException('brokenLock');
    }
  }

  Future<void> writeLock(WorkspacePackageLock lock) async {
    final file = await lockFile();
    final temp = File('${file.path}.tmp');
    try {
      if (await Link(temp.path).exists()) {
        throw const PackageInstallException('archiveUnsafe');
      }
      if (await temp.exists()) await temp.delete();
      await temp.writeAsString(jsonEncode(lock.toJson()), flush: true);
      if (await Link(file.path).exists()) {
        throw const PackageInstallException('archiveUnsafe');
      }
      if (await file.exists()) await file.delete();
      await temp.rename(file.path);
    } catch (_) {
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {}
      throw const PackageInstallException('io');
    }
  }
}

final RegExp _safePackageName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$');
final RegExp _safeVersion = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._+-]{0,99}$');
final RegExp _pureWheelPythonTag = RegExp(r'^py[23]$');

bool _isSafePackageName(String value) =>
    _safePackageName.hasMatch(value) && !value.contains('..');

bool _isSafeVersion(String value) =>
    _safeVersion.hasMatch(value) && !value.contains('..');

class _PackageFile {
  const _PackageFile({
    required this.filename,
    required this.url,
    required this.sha256,
    required this.sizeBytes,
    required this.pureWheel,
    required this.isWheel,
    required this.isSdist,
  });

  final String filename;
  final String url;
  final String sha256;
  final int sizeBytes;
  final bool pureWheel;
  final bool isWheel;
  final bool isSdist;
}

class _PackageMetadata {
  const _PackageMetadata({
    required this.name,
    required this.version,
    required this.requiresDist,
    required this.files,
  });

  final String name;
  final String version;
  final List<String> requiresDist;
  final List<_PackageFile> files;
}

/// Устанавливает только чистые Python-пакеты (колесо `py3-none-any` или
/// `py2.py3-none-any`) с PyPI в приватную папку Workspace.
///
/// Нативные колёса, sdist и пакеты с зависимостями отклоняются: для нативных
/// библиотек нужна отдельная сборка APK, а зависимости подключаются только
/// курируемым набором на этапе сборки. Установка не выполняет код пакета и не
/// запускает pip.
class WorkspacePackageInstaller {
  WorkspacePackageInstaller({
    required this.workspace,
    http.Client? client,
    String pypiBaseUrl = 'https://pypi.org',
    String filesHost = 'files.pythonhosted.org',
    this.timeout = const Duration(seconds: 30),
  }) : _client = client ?? http.Client(),
       _pypiBaseUrl = pypiBaseUrl.replaceFirst(RegExp(r'/$'), ''),
       _filesHost = filesHost.toLowerCase();

  static const int maxPackages = 20;
  static const int maxPackageBytes = 25 * 1024 * 1024;
  static const int maxMetadataBytes = 2 * 1024 * 1024;
  static const int maxExtractedBytes = 50 * 1024 * 1024;
  static const int maxTotalInstalledBytes = 50 * 1024 * 1024;
  static const int maxArchiveEntries = 5000;
  static const int maxRedirects = 3;

  final WorkspaceService workspace;
  final http.Client _client;
  final String _pypiBaseUrl;
  final String _filesHost;
  final Duration timeout;

  /// Скачивает и распаковывает пакет. Возвращает запись lock-файла.
  ///
  /// Если передан [pins] (автономная установка), разрешены только пакеты
  /// из карты, строго указанная версия и заранее закреплённый SHA-256 wheel.
  Future<InstalledPackage> install(
    String packageName, {
    String? version,
    Map<String, PinnedPythonPackage>? pins,
  }) async {
    final requestedName = packageName.trim();
    if (!_isSafePackageName(requestedName)) {
      throw const PackageInstallException('invalidName');
    }
    PinnedPythonPackage? pin;
    if (pins != null) {
      final normalizedName = requestedName
          .toLowerCase()
          .replaceAll(RegExp(r'[-_.]+'), '-');
      pin = pins[normalizedName];
      if (pin == null) {
        throw const PackageInstallException('notAllowlisted');
      }
    }
    var requestedVersion = version?.trim();
    if (requestedVersion != null && requestedVersion.isNotEmpty) {
      if (!_isSafeVersion(requestedVersion)) {
        throw const PackageInstallException('invalidVersion');
      }
      if (pin != null && requestedVersion != pin.version) {
        throw const PackageInstallException('versionNotAllowed');
      }
    }
    if (pin != null) requestedVersion = pin.version;

    final store = WorkspacePackageStore(workspace);
    final lock = await store.readLock();
    final metadata = await _fetchMetadata(
      requestedName,
      (requestedVersion == null || requestedVersion.isEmpty)
          ? null
          : requestedVersion,
    );

    // Уже установленная точная версия — идемпотентный повтор.
    if (!_isSafePackageName(metadata.name) ||
        !_isSafeVersion(metadata.version)) {
      throw const PackageInstallException('invalidName');
    }
    if (pin != null && metadata.version != pin.version) {
      throw const PackageInstallException('versionNotAllowed');
    }
    final existing = _findByName(
      lock.packages,
      metadata.name,
      version: metadata.version,
    );
    final packagesDir = await store.packagesDirectory();
    if (existing != null) {
      final existingDir = Directory(
        p.join(packagesDir.path, _dirNameFor(metadata.name, metadata.version)),
      );
      if (await existingDir.exists()) return existing;
    }

    final required = _requiredDependencies(metadata.requiresDist);
    if (required.isNotEmpty) {
      throw PackageInstallException('hasDependencies', required.join(', '));
    }

    final file = _selectWheel(metadata);
    if (file.sha256.isEmpty ||
        !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(file.sha256)) {
      throw const PackageInstallException('checksum');
    }
    if (pin != null && file.sha256.toLowerCase() != pin.sha256) {
      throw const PackageInstallException('checksum');
    }
    final expectedSha = pin?.sha256 ?? file.sha256.toLowerCase();
    final downloadUri = _validateDownloadUrl(file.url);
    if (file.sizeBytes > maxPackageBytes) {
      throw const PackageInstallException('tooLarge');
    }

    final archiveBytes = await _download(downloadUri);
    if (archiveBytes.length > maxPackageBytes) {
      throw const PackageInstallException('tooLarge');
    }
    final actualSha = sha256.convert(archiveBytes).toString();
    if (actualSha != expectedSha) {
      throw const PackageInstallException('checksum');
    }

    _preflightZipDirectory(archiveBytes);
    final files = _validateArchive(archiveBytes);

    final internal = await store.internalDirectory();
    final tmpRoot = Directory(p.join(internal.path, 'tmp'));
    if (await Link(tmpRoot.path).exists()) {
      throw const PackageInstallException('archiveUnsafe');
    }
    await tmpRoot.create(recursive: true);
    final tmpDir = Directory(
      p.join(
        tmpRoot.path,
        '${DateTime.now().microsecondsSinceEpoch}-'
        '${identityHashCode(archiveBytes)}',
      ),
    );
    if (await Link(tmpDir.path).exists()) {
      throw const PackageInstallException('archiveUnsafe');
    }
    await tmpDir.create(recursive: true);
    await _ensureNoLinks(tmpRoot, tmpDir);

    final target = Directory(
      p.join(packagesDir.path, _dirNameFor(metadata.name, metadata.version)),
    );
    if (!p.isWithin(packagesDir.path, target.path)) {
      await _deleteQuietly(tmpDir);
      throw const PackageInstallException('archiveUnsafe');
    }

    var extractedBytes = 0;
    try {
      for (final entry in files) {
        final segments = entry.name.split('/');
        final path = p.joinAll([tmpDir.path, ...segments]);
        if (!p.isWithin(tmpDir.path, path)) {
          throw const PackageInstallException('archiveUnsafe');
        }
        final out = File(path);
        if (await Link(out.path).exists()) {
          throw const PackageInstallException('archiveUnsafe');
        }
        await out.parent.create(recursive: true);
        await _ensureNoLinks(tmpDir, out.parent);
        final data = entry.bytes;
        extractedBytes += data.length;
        if (extractedBytes > maxExtractedBytes) {
          throw const PackageInstallException('tooLarge');
        }
        await out.writeAsBytes(data, flush: false);
      }

      final previous = _findByName(lock.packages, metadata.name);
      final nextCount = lock.packages.length + (previous == null ? 1 : 0);
      if (nextCount > maxPackages) {
        throw const PackageInstallException('tooMany');
      }
      final nextTotal =
          lock.packages.fold<int>(0, (sum, item) => sum + item.sizeBytes) -
          (previous?.sizeBytes ?? 0) +
          extractedBytes;
      if (nextTotal > maxTotalInstalledBytes) {
        throw const PackageInstallException('totalSize');
      }

      if (await Link(target.path).exists()) {
        throw const PackageInstallException('archiveUnsafe');
      }
      await _ensureNoLinks(packagesDir, target);
      if (await target.exists()) await target.delete(recursive: true);
      await tmpDir.rename(target.path);

      final installed = InstalledPackage(
        name: metadata.name.toLowerCase(),
        version: metadata.version,
        sha256: expectedSha,
        sizeBytes: extractedBytes,
        installedAt: DateTime.now().toUtc(),
      );
      final nextPackages = [
        for (final item in lock.packages)
          if (item.name.toLowerCase() != metadata.name.toLowerCase()) item,
        installed,
      ]..sort((a, b) => a.name.compareTo(b.name));
      try {
        await store.writeLock(
          WorkspacePackageLock(packages: List.unmodifiable(nextPackages)),
        );
      } catch (_) {
        await _deleteQuietly(target);
        rethrow;
      }
      if (previous != null) {
        final oldDir = Directory(
          p.join(
            packagesDir.path,
            _dirNameFor(previous.name, previous.version),
          ),
        );
        if (oldDir.path != target.path) {
          await _deleteQuietly(oldDir);
        }
      }
      return installed;
    } finally {
      await _deleteQuietly(tmpDir);
    }
  }

  Future<_PackageMetadata> _fetchMetadata(String name, String? version) async {
    final encoded = Uri.encodeComponent(name);
    final path = version == null
        ? '/pypi/$encoded/json'
        : '/pypi/$encoded/${Uri.encodeComponent(version)}/json';
    final uri = Uri.parse('$_pypiBaseUrl$path');
    final bytes = await _fetchLimited(
      uri,
      maxBytes: maxMetadataBytes,
      validate: _validateMetadataUrl,
      notFoundIsNotFound: true,
    );
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const PackageInstallException('brokenMetadata');
    }
    if (decoded is! Map) throw const PackageInstallException('brokenMetadata');
    final info = decoded['info'];
    final urls = decoded['urls'];
    if (info is! Map || urls is! List) {
      throw const PackageInstallException('brokenMetadata');
    }
    final metaName = info['name'];
    final metaVersion = info['version'];
    if (metaName is! String ||
        metaVersion is! String ||
        !_isSafePackageName(metaName) ||
        !_isSafeVersion(metaVersion)) {
      throw const PackageInstallException('brokenMetadata');
    }
    final requiresDist = <String>[];
    final rawRequires = info['requires_dist'];
    if (rawRequires is List) {
      for (final item in rawRequires) {
        if (item is String) requiresDist.add(item);
      }
    }
    final files = <_PackageFile>[];
    for (final raw in urls) {
      if (raw is! Map) continue;
      final filename = raw['filename'];
      final url = raw['url'];
      final packagetype = raw['packagetype'];
      if (filename is! String || url is! String) continue;
      final lower = filename.toLowerCase();
      final isWheel = packagetype == 'bdist_wheel' || lower.endsWith('.whl');
      final isSdist =
          packagetype == 'sdist' ||
          lower.endsWith('.tar.gz') ||
          lower.endsWith('.zip');
      String checksum = '';
      final digests = raw['digests'];
      if (digests is Map && digests['sha256'] is String) {
        checksum = digests['sha256'] as String;
      }
      final size = raw['size'];
      files.add(
        _PackageFile(
          filename: filename,
          url: url,
          sha256: checksum,
          sizeBytes: size is num ? size.toInt() : 0,
          pureWheel: isWheel && _isPureWheel(filename),
          isWheel: isWheel,
          isSdist: isSdist,
        ),
      );
    }
    return _PackageMetadata(
      name: metaName,
      version: metaVersion,
      requiresDist: requiresDist,
      files: files,
    );
  }

  List<String> _requiredDependencies(List<String> requiresDist) {
    final result = <String>[];
    for (final raw in requiresDist) {
      final requirement = raw.trim();
      if (requirement.isEmpty) continue;
      final semicolon = requirement.indexOf(';');
      final marker = semicolon >= 0
          ? requirement.substring(semicolon + 1).toLowerCase()
          : '';
      if (marker.contains('extra')) continue;
      final beforeMarker = semicolon >= 0
          ? requirement.substring(0, semicolon)
          : requirement;
      final name = beforeMarker.split(RegExp(r'[\s\[<>=!~]')).first.trim();
      if (name.isNotEmpty && !result.contains(name)) result.add(name);
    }
    return result;
  }

  _PackageFile _selectWheel(_PackageMetadata metadata) {
    final pure = metadata.files.where((file) => file.pureWheel).toList();
    if (pure.isNotEmpty) {
      pure.sort((a, b) {
        final aPy3 = _wheelPreference(a.filename);
        final bPy3 = _wheelPreference(b.filename);
        return aPy3.compareTo(bPy3);
      });
      return pure.first;
    }
    if (metadata.files.any((file) => file.isWheel)) {
      throw const PackageInstallException('nativeUnsupported');
    }
    throw const PackageInstallException('noPureWheel');
  }

  static int _wheelPreference(String filename) {
    final base = filename
        .replaceAll(RegExp(r'\.whl$', caseSensitive: false), '')
        .split('-');
    if (base.length < 3) return 9;
    final pythonTag = base[base.length - 3].toLowerCase();
    return pythonTag == 'py3' ? 0 : 1;
  }

  static bool _isPureWheel(String filename) {
    final lower = filename.toLowerCase();
    if (!lower.endsWith('.whl')) return false;
    final base = lower.substring(0, lower.length - 4).split('-');
    if (base.length < 5) return false;
    final pythonTag = base[base.length - 3];
    final abiTag = base[base.length - 2];
    final platformTag = base[base.length - 1];
    if (abiTag != 'none' || platformTag != 'any') return false;
    final tags = pythonTag.split('.');
    if (tags.isEmpty) return false;
    return tags.every(_pureWheelPythonTag.hasMatch);
  }

  Uri _validateDownloadUrl(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.toLowerCase() != _filesHost ||
        uri.userInfo.isNotEmpty ||
        (uri.hasPort && uri.port != 443) ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const PackageInstallException('untrustedUrl');
    }
    return uri;
  }

  Uri _validateMetadataUrl(Uri uri) {
    if (uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        (uri.hasPort && uri.port != 443) ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const PackageInstallException('untrustedUrl');
    }
    final base = Uri.tryParse(_pypiBaseUrl);
    if (base == null ||
        uri.host.toLowerCase() != base.host.toLowerCase() ||
        !uri.path.startsWith(base.path.isEmpty ? '/' : base.path)) {
      throw const PackageInstallException('untrustedUrl');
    }
    return uri;
  }

  Future<Uint8List> _download(Uri uri) => _fetchLimited(
    uri,
    maxBytes: maxPackageBytes,
    validate: (value) => _validateDownloadUrl(value.toString()),
  );

  Future<Uint8List> _fetchLimited(
    Uri uri, {
    required int maxBytes,
    required Uri Function(Uri uri) validate,
    bool notFoundIsNotFound = false,
  }) async {
    var current = validate(uri);
    for (var redirect = 0; redirect <= maxRedirects; redirect++) {
      final request = http.Request('GET', current)
        ..followRedirects = false
        ..maxRedirects = 0;
      http.StreamedResponse response;
      try {
        response = await _client.send(request).timeout(timeout);
      } catch (_) {
        throw const PackageInstallException('network');
      }
      if (_isRedirect(response.statusCode)) {
        final location = response.headers['location'];
        await response.stream.drain<void>().catchError((_) {});
        if (location == null ||
            location.trim().isEmpty ||
            redirect == maxRedirects) {
          throw const PackageInstallException('untrustedUrl');
        }
        final next = current.resolve(location.trim());
        current = validate(next);
        continue;
      }
      if (response.statusCode == 404 && notFoundIsNotFound) {
        await response.stream.drain<void>().catchError((_) {});
        throw const PackageInstallException('notFound');
      }
      if (response.statusCode != 200) {
        await response.stream.drain<void>().catchError((_) {});
        throw PackageInstallException('network', '${response.statusCode}');
      }
      final declared = int.tryParse(response.headers['content-length'] ?? '');
      if (declared != null && declared > maxBytes) {
        await response.stream.drain<void>().catchError((_) {});
        throw const PackageInstallException('tooLarge');
      }
      final builder = BytesBuilder(copy: false);
      var total = 0;
      try {
        await for (final chunk in response.stream.timeout(timeout)) {
          total += chunk.length;
          if (total > maxBytes) {
            throw const PackageInstallException('tooLarge');
          }
          builder.add(chunk);
        }
      } on PackageInstallException {
        rethrow;
      } catch (_) {
        throw const PackageInstallException('network');
      }
      return builder.takeBytes();
    }
    throw const PackageInstallException('untrustedUrl');
  }

  static bool _isRedirect(int statusCode) =>
      statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;

  /// Проверяет центральный каталог ZIP до `ZipDecoder.decodeBytes`.
  /// Библиотека archive при декодировании сразу читает содержимое
  /// symlink-записей, поэтому без предварительной проверки crafted wheel
  /// мог бы распаковать гигабайты в память до срабатывания лимитов.
  static void _preflightZipDirectory(Uint8List bytes) {
    if (bytes.length < 22) {
      throw const PackageInstallException('archiveUnsafe');
    }
    final data = ByteData.sublistView(bytes);
    final minOffset = math.max(0, bytes.length - 22 - 65535);
    var eocd = -1;
    for (var i = bytes.length - 22; i >= minOffset; i--) {
      if (data.getUint32(i, Endian.little) == 0x06054b50) {
        eocd = i;
        break;
      }
    }
    if (eocd < 0) {
      throw const PackageInstallException('archiveUnsafe');
    }
    final entries = data.getUint16(eocd + 10, Endian.little);
    final directorySize = data.getUint32(eocd + 12, Endian.little);
    final directoryOffset = data.getUint32(eocd + 16, Endian.little);
    if (entries == 0xffff ||
        directorySize == 0xffffffff ||
        directoryOffset == 0xffffffff) {
      throw const PackageInstallException('archiveUnsafe');
    }
    if (entries > maxArchiveEntries) {
      throw const PackageInstallException('tooLarge');
    }
    if (directoryOffset + directorySize > bytes.length) {
      throw const PackageInstallException('archiveUnsafe');
    }
    var position = directoryOffset;
    var declaredTotal = 0;
    var namesTotal = 0;
    for (var index = 0; index < entries; index++) {
      if (position + 46 > bytes.length ||
          data.getUint32(position, Endian.little) != 0x02014b50) {
        throw const PackageInstallException('archiveUnsafe');
      }
      final madeBy = data.getUint16(position + 4, Endian.little);
      final flags = data.getUint16(position + 8, Endian.little);
      final uncompressed = data.getUint32(position + 24, Endian.little);
      final nameLength = data.getUint16(position + 28, Endian.little);
      final extraLength = data.getUint16(position + 30, Endian.little);
      final commentLength = data.getUint16(position + 32, Endian.little);
      final externalAttributes = data.getUint32(position + 38, Endian.little);
      if ((flags & 0x1) != 0) {
        throw const PackageInstallException('archiveUnsafe');
      }
      if (madeBy >> 8 == 3) {
        final fileType = (externalAttributes >> 16) & 0xf000;
        if (fileType != 0 && fileType != 0x8000 && fileType != 0x4000) {
          throw const PackageInstallException('archiveUnsafe');
        }
      }
      if (nameLength == 0 || nameLength > 1024) {
        throw const PackageInstallException('archiveUnsafe');
      }
      namesTotal += nameLength;
      if (namesTotal > 1024 * 1024) {
        throw const PackageInstallException('archiveUnsafe');
      }
      if (uncompressed > maxExtractedBytes) {
        throw const PackageInstallException('tooLarge');
      }
      declaredTotal += uncompressed;
      if (declaredTotal > maxExtractedBytes) {
        throw const PackageInstallException('tooLarge');
      }
      position += 46 + nameLength + extraLength + commentLength;
      if (position > bytes.length) {
        throw const PackageInstallException('archiveUnsafe');
      }
    }
  }

  List<_ArchiveEntry> _validateArchive(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: true);
    } catch (_) {
      throw const PackageInstallException('archiveUnsafe');
    }
    if (archive.length > maxArchiveEntries) {
      throw const PackageInstallException('tooLarge');
    }
    final entries = <_ArchiveEntry>[];
    var total = 0;
    final seen = <String>{};
    for (final entry in archive) {
      if (entry.isSymbolicLink || entry.isHardLink) {
        throw const PackageInstallException('archiveUnsafe');
      }
      final normalized = entry.name.replaceAll('\\', '/');
      if (normalized.isEmpty ||
          normalized.startsWith('/') ||
          RegExp(r'^[A-Za-z]:').hasMatch(normalized) ||
          normalized.contains('\u0000')) {
        throw const PackageInstallException('archiveUnsafe');
      }
      final segments = <String>[];
      for (final raw in normalized.split('/')) {
        if (raw.isEmpty || raw == '.') continue;
        if (raw == '..') {
          throw const PackageInstallException('archiveUnsafe');
        }
        if (raw.length > 120) {
          throw const PackageInstallException('archiveUnsafe');
        }
        segments.add(raw);
      }
      if (segments.isEmpty) continue;
      if (entry.isDirectory) continue;
      if (!entry.isFile) {
        throw const PackageInstallException('archiveUnsafe');
      }
      final cleanName = segments.join('/');
      if (!seen.add(cleanName)) {
        throw const PackageInstallException('archiveUnsafe');
      }
      if (entry.size > maxExtractedBytes) {
        throw const PackageInstallException('tooLarge');
      }
      total += entry.size;
      if (total > maxExtractedBytes) {
        throw const PackageInstallException('tooLarge');
      }
      final Uint8List data;
      try {
        data = entry.readBytes() ?? Uint8List(0);
      } catch (_) {
        throw const PackageInstallException('archiveUnsafe');
      }
      if (data.length > maxExtractedBytes) {
        throw const PackageInstallException('tooLarge');
      }
      total = total - entry.size + data.length;
      if (total > maxExtractedBytes) {
        throw const PackageInstallException('tooLarge');
      }
      entries.add(_ArchiveEntry(cleanName, data));
    }
    if (entries.isEmpty) {
      throw const PackageInstallException('archiveUnsafe');
    }
    return entries;
  }

  /// Проверяет, что ни один компонент пути от [root] до [entity] не является
  /// symlink (включая промежуточные каталоги и сам файл/каталог).
  static Future<void> _ensureNoLinks(
    Directory root,
    FileSystemEntity entity,
  ) async {
    var current = entity is Directory ? entity : entity.parent;
    final rootPath = p.normalize(root.path);
    while (true) {
      if (await Link(current.path).exists()) {
        throw const PackageInstallException('archiveUnsafe');
      }
      if (p.equals(p.normalize(current.path), rootPath)) break;
      final parent = current.parent;
      if (p.equals(p.normalize(parent.path), p.normalize(current.path))) {
        break;
      }
      current = parent;
      if (!p.isWithin(rootPath, current.path) && !p.equals(current.path, rootPath)) {
        throw const PackageInstallException('archiveUnsafe');
      }
    }
  }

  static String _dirNameFor(String name, String version) =>
      '${name.toLowerCase().replaceAll('_', '-')}-$version';

  static InstalledPackage? _findByName(
    List<InstalledPackage> packages,
    String name, {
    String? version,
  }) {
    final lower = name.toLowerCase();
    for (final item in packages) {
      if (item.name.toLowerCase() != lower) continue;
      if (version != null && item.version != version) continue;
      return item;
    }
    return null;
  }

  static Future<void> _deleteQuietly(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) await entity.delete(recursive: true);
    } catch (_) {}
  }
}

class _ArchiveEntry {
  const _ArchiveEntry(this.name, this.bytes);

  final String name;
  final Uint8List bytes;
}
