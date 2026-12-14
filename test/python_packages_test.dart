import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ownkey/core/storage/settings_controller.dart';
import 'package:ownkey/core/tools/client_tools.dart';
import 'package:ownkey/core/workspace/package_installer.dart';
import 'package:ownkey/core/workspace/python_packages.dart';
import 'package:ownkey/core/workspace/python_runner.dart';
import 'package:ownkey/core/workspace/workspace_service.dart';

const _wheelUrl =
    'https://files.pythonhosted.org/packages/mini_pkg-1.0.0-py3-none-any.whl';

Uint8List _buildZip(Map<String, List<int>> files, {ArchiveFile? extra}) {
  final archive = Archive();
  for (final entry in files.entries) {
    archive.addFile(ArchiveFile.bytes(entry.key, entry.value));
  }
  if (extra != null) archive.addFile(extra);
  return ZipEncoder().encodeBytes(archive);
}

String _metadata({
  String name = 'mini-pkg',
  String version = '1.0.0',
  String? filename,
  String url = _wheelUrl,
  String? sha256,
  int? size,
  String packagetype = 'bdist_wheel',
  List<String>? requiresDist,
}) {
  final file = filename ?? 'mini_pkg-1.0.0-py3-none-any.whl';
  return jsonEncode({
    'info': {'name': name, 'version': version, 'requires_dist': requiresDist},
    'urls': [
      {
        'filename': file,
        'url': url,
        'packagetype': packagetype,
        'size': size ?? 100,
        'digests': {if (sha256 != null) 'sha256': sha256},
      },
    ],
  });
}

MockClient _fixtureClient({
  required String metadataJson,
  required Uint8List zip,
  void Function(Uri uri)? onRequest,
}) {
  return MockClient((request) async {
    onRequest?.call(request.url);
    if (request.url.host == 'pypi.org' &&
        request.url.path.startsWith('/pypi/mini-pkg/') &&
        request.url.path.endsWith('/json')) {
      return http.Response(metadataJson, 200);
    }
    if (request.url.host == 'files.pythonhosted.org') {
      return http.Response.bytes(zip, 200);
    }
    return http.Response('not found', 404);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PythonPackagesManifest', () {
    test('ассет, fallback и requirements.txt согласованы', () {
      final raw = File('assets/python_packages.json').readAsStringSync();
      final manifest = PythonPackagesManifest.parse(raw);
      expect(
        manifest.pythonVersion,
        PythonPackagesManifest.fallback.pythonVersion,
      );
      expect(
        manifest.bundled.map((item) => item.name).toSet(),
        PythonPackagesManifest.fallback.bundled
            .map((item) => item.name)
            .toSet(),
      );
      expect(
        manifest.installableAllowlist,
        PythonPackagesManifest.fallback.installableAllowlist,
      );
      expect(
        manifest.installablePackages.keys.toSet(),
        manifest.installableAllowlist
            .map(PythonPackagesManifest.normalizePackageName)
            .toSet(),
      );
      for (final entry in manifest.installablePackages.entries) {
        final fallbackPin =
            PythonPackagesManifest.fallback.installablePackages[entry.key];
        expect(fallbackPin, isNotNull, reason: entry.key);
        expect(entry.value.version, fallbackPin!.version, reason: entry.key);
        expect(entry.value.sha256, fallbackPin.sha256, reason: entry.key);
      }
      final requirements = File('python_app/requirements.txt')
          .readAsLinesSync()
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty && !line.startsWith('#'))
          .toList();
      for (final item in manifest.bundled) {
        expect(requirements, contains('${item.name}==${item.version}'));
      }
      expect(
        PythonPackagesManifest.isAllowlistedPackage('typing_extensions'),
        isTrue,
      );
      expect(PythonPackagesManifest.isAllowlistedPackage('requests'), isFalse);
    });

    test(
      'пустой или битый манифест отклоняется, load возвращает fallback',
      () async {
        expect(() => PythonPackagesManifest.parse('{}'), throwsFormatException);
        final loaded = await PythonPackagesManifest.load();
        expect(loaded.bundled.any((item) => item.name == 'requests'), isTrue);
      },
    );
  });

  group('WorkspacePackageInstaller', () {
    late Directory root;
    late WorkspaceService workspace;
    late Uint8List zip;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('ownkey-packages-test');
      workspace = WorkspaceService(root: root);
      zip = _buildZip({
        'mini_pkg/__init__.py': utf8.encode('VALUE = 42\n'),
        'mini_pkg-1.0.0.dist-info/METADATA': utf8.encode('Name: mini-pkg\n'),
      });
    });

    tearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });

    test(
      'ставит pure wheel, проверяет sha256, пишет lock и скрывает .ownkey',
      () async {
        final sha = sha256.convert(zip).toString();
        final requests = <Uri>[];
        final installer = WorkspacePackageInstaller(
          workspace: workspace,
          client: _fixtureClient(
            metadataJson: _metadata(sha256: sha, size: zip.length),
            zip: zip,
            onRequest: (uri) {
              if (uri.host == 'files.pythonhosted.org') requests.add(uri);
            },
          ),
        );

        final installed = await installer.install('mini-pkg');
        expect(installed.name, 'mini-pkg');
        expect(installed.version, '1.0.0');
        expect(installed.sha256, sha);
        expect(installed.sizeBytes, greaterThan(0));

        final extracted = File(
          '${root.path}/.ownkey/packages/mini-pkg-1.0.0/mini_pkg/__init__.py',
        );
        expect(await extracted.readAsString(), 'VALUE = 42\n');

        final store = WorkspacePackageStore(workspace);
        final saved = await store.readLock();
        expect(saved.packages.single.name, 'mini-pkg');

        // Служебная папка не попадает в список файлов Workspace.
        expect(
          (await workspace.list()).map((entry) => entry.path),
          isNot(anyElement(startsWith('.ownkey'))),
        );

        // Повторная установка той же версии идемпотентна и не качает снова.
        final before = requests.length;
        final again = await installer.install('mini-pkg');
        expect(again.version, '1.0.0');
        expect(requests.length, before);
      },
    );

    test('нативное колесо отклоняется с объяснением', () async {
      final installer = WorkspacePackageInstaller(
        workspace: workspace,
        client: _fixtureClient(
          metadataJson: _metadata(
            filename: 'mini_pkg-1.0.0-cp314-cp314-android_24_arm64_v8a.whl',
            sha256: sha256.convert(zip).toString(),
          ),
          zip: zip,
        ),
      );
      await expectLater(
        installer.install('mini-pkg'),
        throwsA(
          isA<PackageInstallException>().having(
            (error) => error.code,
            'code',
            'nativeUnsupported',
          ),
        ),
      );
    });

    test('sdist без pure wheel отклоняется', () async {
      final installer = WorkspacePackageInstaller(
        workspace: workspace,
        client: _fixtureClient(
          metadataJson: _metadata(
            filename: 'mini_pkg-1.0.0.tar.gz',
            packagetype: 'sdist',
            sha256: sha256.convert(zip).toString(),
          ),
          zip: zip,
        ),
      );
      await expectLater(
        installer.install('mini-pkg'),
        throwsA(
          isA<PackageInstallException>().having(
            (error) => error.code,
            'code',
            'noPureWheel',
          ),
        ),
      );
    });

    test('sha256 mismatch и отсутствие sha256 отклоняются', () async {
      final mismatch = WorkspacePackageInstaller(
        workspace: workspace,
        client: _fixtureClient(
          metadataJson: _metadata(sha256: List.filled(64, '0').join()),
          zip: zip,
        ),
      );
      await expectLater(
        mismatch.install('mini-pkg'),
        throwsA(
          isA<PackageInstallException>().having(
            (error) => error.code,
            'code',
            'checksum',
          ),
        ),
      );

      final noDigest = WorkspacePackageInstaller(
        workspace: workspace,
        client: _fixtureClient(metadataJson: _metadata(), zip: zip),
      );
      await expectLater(
        noDigest.install('mini-pkg'),
        throwsA(
          isA<PackageInstallException>().having(
            (error) => error.code,
            'code',
            'checksum',
          ),
        ),
      );
    });

    test('zip-slip отклоняется и не оставляет файлов вне Workspace', () async {
      final evilZip = _buildZip({
        'mini_pkg/__init__.py': utf8.encode('VALUE = 1\n'),
      }, extra: ArchiveFile.bytes('../evil.txt', utf8.encode('pwned')));
      final installer = WorkspacePackageInstaller(
        workspace: workspace,
        client: _fixtureClient(
          metadataJson: _metadata(sha256: sha256.convert(evilZip).toString()),
          zip: evilZip,
        ),
      );
      await expectLater(
        installer.install('mini-pkg'),
        throwsA(
          isA<PackageInstallException>().having(
            (error) => error.code,
            'code',
            'archiveUnsafe',
          ),
        ),
      );
      expect(await File('${root.parent.path}/evil.txt').exists(), isFalse);
      expect(
        await Directory('${root.path}/.ownkey/packages/mini-pkg-1.0.0')
            .exists(),
        isFalse,
      );
      final lock = await WorkspacePackageStore(workspace).readLock();
      expect(lock.packages, isEmpty);
    });

    test('зависимости, чужие URL и неверные имена отклоняются', () async {
      final deps = WorkspacePackageInstaller(
        workspace: workspace,
        client: _fixtureClient(
          metadataJson: _metadata(
            sha256: sha256.convert(zip).toString(),
            requiresDist: ['urllib3>=1', 'pytest; extra == "test"'],
          ),
          zip: zip,
        ),
      );
      await expectLater(
        deps.install('mini-pkg'),
        throwsA(
          isA<PackageInstallException>().having(
            (error) => error.code,
            'code',
            'hasDependencies',
          ),
        ),
      );

      final untrusted = WorkspacePackageInstaller(
        workspace: workspace,
        client: _fixtureClient(
          metadataJson: _metadata(
            sha256: sha256.convert(zip).toString(),
            url: 'https://evil.example.com/a.whl',
          ),
          zip: zip,
        ),
      );
      await expectLater(
        untrusted.install('mini-pkg'),
        throwsA(
          isA<PackageInstallException>().having(
            (error) => error.code,
            'code',
            'untrustedUrl',
          ),
        ),
      );

      final invalid = WorkspacePackageInstaller(workspace: workspace);
      await expectLater(
        invalid.install('../evil'),
        throwsA(
          isA<PackageInstallException>().having(
            (error) => error.code,
            'code',
            'invalidName',
          ),
        ),
      );
    });

    test('редирект загрузки на чужой хост отклоняется', () async {
      final sha = sha256.convert(zip).toString();
      final client = MockClient((request) async {
        if (request.url.host == 'pypi.org') {
          return http.Response(_metadata(sha256: sha), 200);
        }
        return http.Response(
          '',
          302,
          headers: {'location': 'https://evil.example/mini.whl'},
        );
      });
      final installer = WorkspacePackageInstaller(
        workspace: workspace,
        client: client,
      );
      await expectLater(
        installer.install('mini-pkg'),
        throwsA(
          isA<PackageInstallException>().having(
            (error) => error.code,
            'code',
            'untrustedUrl',
          ),
        ),
      );
    });

    test(
      'автономный режим ставит только закреплённую версию и SHA-256',
      () async {
        final sha = sha256.convert(zip).toString();
        final pin = PinnedPythonPackage(
          name: 'mini-pkg',
          version: '1.0.0',
          sha256: sha,
        );
        final installer = WorkspacePackageInstaller(
          workspace: workspace,
          client: _fixtureClient(
            metadataJson: _metadata(sha256: sha, size: zip.length),
            zip: zip,
          ),
        );
        await expectLater(
          installer.install(
            'mini-pkg',
            version: '2.0.0',
            pins: {'mini-pkg': pin},
          ),
          throwsA(
            isA<PackageInstallException>().having(
              (error) => error.code,
              'code',
              'versionNotAllowed',
            ),
          ),
        );
        await expectLater(
          installer.install('mini-pkg', pins: const {}),
          throwsA(
            isA<PackageInstallException>().having(
              (error) => error.code,
              'code',
              'notAllowlisted',
            ),
          ),
        );
        final installed = await installer.install(
          'mini-pkg',
          pins: {'mini-pkg': pin},
        );
        expect(installed.version, '1.0.0');
      },
    );

    test('битый packages.json даёт brokenLock и не перезаписывается', () async {
      final internal = Directory('${root.path}/.ownkey');
      await internal.create(recursive: true);
      final lock = File('${internal.path}/packages.json');
      await lock.writeAsString('{broken');
      final installer = WorkspacePackageInstaller(
        workspace: workspace,
        client: _fixtureClient(
          metadataJson: _metadata(sha256: sha256.convert(zip).toString()),
          zip: zip,
        ),
      );
      await expectLater(
        installer.install('mini-pkg'),
        throwsA(
          isA<PackageInstallException>().having(
            (error) => error.code,
            'code',
            'brokenLock',
          ),
        ),
      );
      expect(await lock.readAsString(), '{broken');
    });
  });

  group('Workspace packages integration', () {
    late Directory root;
    late WorkspaceService workspace;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('ownkey-pkg-tools-test');
      workspace = WorkspaceService(root: root);
    });

    tearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });

    test('WorkspaceService не даёт читать и писать .ownkey', () async {
      await expectLater(
        workspace.readText('.ownkey/packages.json'),
        throwsA(isA<WorkspaceException>()),
      );
      await expectLater(
        workspace.writeText('.ownkey/x.txt', 'x'),
        throwsA(isA<WorkspaceException>()),
      );
    });

    test(
      'workspace_packages показывает встроенные и установленные пакеты',
      () async {
        final bundled = await ClientTools.execute(
          'workspace_packages',
          const {},
          workspace: workspace,
        );
        expect(bundled.ok, isTrue);
        expect(bundled.content, contains('requests 2.34.2'));
        expect(bundled.content, contains('Пока нет'));

        final store = WorkspacePackageStore(workspace);
        await store.writeLock(
          WorkspacePackageLock(
            packages: [
              InstalledPackage(
                name: 'six',
                version: '1.17.0',
                sha256: List.filled(64, 'a').join(),
                sizeBytes: 100,
                installedAt: DateTime.utc(2026, 12, 14),
              ),
            ],
          ),
        );
        final withInstalled = await ClientTools.execute(
          'workspace_packages',
          const {},
          workspace: workspace,
        );
        expect(withInstalled.ok, isTrue);
        expect(withInstalled.content, contains('six 1.17.0'));
      },
    );

    test(
      'workspace_install_package выключен без настройки и работает при ней',
      () async {
        final disabled = await ClientTools.execute(
          'workspace_install_package',
          const {'name': 'six'},
          workspace: workspace,
        );
        expect(disabled.ok, isFalse);
        expect(disabled.content, contains('выключена'));

        final zip = _buildZip({
          'mini_pkg/__init__.py': utf8.encode('VALUE = 42\n'),
        });
        final installer = WorkspacePackageInstaller(
          workspace: workspace,
          client: _fixtureClient(
            metadataJson: _metadata(sha256: sha256.convert(zip).toString()),
            zip: zip,
          ),
        );
        final enabled = await ClientTools.execute(
          'workspace_install_package',
          const {'name': 'mini-pkg'},
          workspace: workspace,
          packageInstaller: installer,
          allowWorkspacePackages: true,
        );
        expect(enabled.ok, isTrue);
        expect(enabled.content, contains('mini-pkg 1.0.0'));
      },
    );

    test('clientToolsFor скрывает установку пакетов без разрешения', () {
      List<String> names(bool allow) => clientToolsFor(
        'ru',
        allowWorkspacePackages: allow,
      ).map((tool) => (tool['function'] as Map)['name'] as String).toList();
      expect(names(false), contains('workspace_packages'));
      expect(names(false), isNot(contains('workspace_install_package')));
      expect(names(true), contains('workspace_install_package'));
    });

    test('автономная установка только для allowlist и с настройкой', () {
      expect(
        autonomousToolAllowed(
          'workspace_install_package',
          autonomousAgent: true,
          allowCodeRun: true,
          allowWorkspacePackages: false,
          packageName: 'six',
        ),
        isFalse,
      );
      expect(
        autonomousToolAllowed(
          'workspace_install_package',
          autonomousAgent: true,
          allowCodeRun: true,
          allowWorkspacePackages: true,
          packageName: 'six',
        ),
        isTrue,
      );
      expect(
        autonomousToolAllowed(
          'workspace_install_package',
          autonomousAgent: true,
          allowCodeRun: true,
          allowWorkspacePackages: true,
          packageName: 'six',
          packageVersion: '0.1.0',
        ),
        isFalse,
      );
      expect(
        autonomousToolAllowed(
          'workspace_install_package',
          autonomousAgent: true,
          allowCodeRun: true,
          allowWorkspacePackages: true,
          packageName: 'six',
          packageVersion: '1.17.0',
        ),
        isTrue,
      );
      expect(
        autonomousToolAllowed(
          'workspace_install_package',
          autonomousAgent: true,
          allowCodeRun: true,
          allowWorkspacePackages: true,
          packageName: 'requests',
        ),
        isFalse,
      );
      expect(
        autonomousToolAllowed(
          'workspace_packages',
          autonomousAgent: true,
          allowCodeRun: false,
        ),
        isTrue,
      );
    });

    test('Python-обёртки подключают .ownkey/packages к sys.path', () {
      final run = buildPythonWrapper(
        source: 'import requests',
        resultPath: 'result.json',
        filename: 'main.py',
        workingDirectory: '/workspace',
        timeout: const Duration(seconds: 5),
      );
      final session = buildPythonSessionWrapper(
        source: 'import requests',
        resultPath: 'result.json',
        inputPath: 'input.txt',
        outputPath: 'output.txt',
        stopPath: 'stop.txt',
        eofPath: 'eof.txt',
        filename: 'main.py',
        workingDirectory: '/workspace',
        maxDuration: const Duration(seconds: 5),
      );
      expect(run, contains('".ownkey"'));
      expect(run, contains('sys.path.insert(1, _pkg_path)'));
      expect(session, contains('".ownkey"'));
      expect(session, contains('sys.path.insert(1, _pkg_path)'));
    });

    test('настройка allowWorkspacePackages сохраняется', () {
      const settings = AppSettings();
      expect(settings.allowWorkspacePackages, isFalse);
      final enabled = settings.copyWith(allowWorkspacePackages: true);
      expect(
        AppSettings.fromJson(enabled.toJson()).allowWorkspacePackages,
        isTrue,
      );
    });
  });
}
