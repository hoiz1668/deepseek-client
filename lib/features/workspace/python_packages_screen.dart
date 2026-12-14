import 'package:flutter/material.dart';

import '../../app/widgets/adaptive_layout.dart';
import '../../core/feedback/app_feedback.dart';
import '../../core/workspace/package_installer.dart';
import '../../core/workspace/python_packages.dart';
import '../../core/workspace/workspace_service.dart';
import '../../l10n/app_strings.dart';

class _PackagesData {
  const _PackagesData({required this.manifest, required this.installed});

  final PythonPackagesManifest manifest;
  final List<InstalledPackage> installed;
}

class _PackageRequest {
  const _PackageRequest(this.name, this.version);

  final String name;
  final String? version;
}

/// Экран «Доступные библиотеки»: встроенный набор Python и пакеты,
/// установленные в Workspace.
class PythonPackagesScreen extends StatefulWidget {
  const PythonPackagesScreen({
    super.key,
    required this.workspace,
    this.installer,
  });

  final WorkspaceService workspace;
  final WorkspacePackageInstaller? installer;

  @override
  State<PythonPackagesScreen> createState() => _PythonPackagesScreenState();
}

class _PythonPackagesScreenState extends State<PythonPackagesScreen> {
  late final WorkspacePackageStore _store;
  late Future<_PackagesData> _data;
  bool _installing = false;

  @override
  void initState() {
    super.initState();
    _store = WorkspacePackageStore(widget.workspace);
    _data = _load();
  }

  Future<_PackagesData> _load() async {
    final manifest = await PythonPackagesManifest.load();
    final lock = await _store.readLock();
    return _PackagesData(manifest: manifest, installed: lock.packages);
  }

  void _reload() {
    setState(() {
      _data = _load();
    });
  }

  Future<void> _install() async {
    if (_installing) return;
    final l10n = context.l10n;
    final request = await showDialog<_PackageRequest>(
      context: context,
      builder: (_) => const _InstallPackageDialog(),
    );
    if (request == null || !mounted) return;

    final label = request.version == null
        ? request.name
        : '${request.name}==${request.version}';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(
          Icons.warning_amber_rounded,
          color: Theme.of(context).colorScheme.error,
        ),
        title: Text(
          l10n.t('workspace.installConfirmTitle', {'package': label}),
        ),
        content: Text(l10n.t('workspace.installConfirmBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.t('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.t('workspace.installAction')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _installing = true);
    try {
      final installer =
          widget.installer ??
          WorkspacePackageInstaller(workspace: widget.workspace);
      final installed = await installer.install(
        request.name,
        version: request.version,
      );
      if (!mounted) return;
      AppFeedback.success();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.t('workspace.installDone', {
              'name': installed.name,
              'version': installed.version,
            }),
          ),
        ),
      );
      _reload();
    } on PackageInstallException catch (error) {
      if (!mounted) return;
      AppFeedback.error();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(packageInstallErrorText(l10n, error))),
      );
    } catch (_) {
      if (!mounted) return;
      AppFeedback.error();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.t('tool.packageFailed'))));
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('workspace.libraries')),
        actions: [
          IconButton(
            tooltip: l10n.t('common.refresh'),
            onPressed: _installing ? null : _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _installing ? null : _install,
        icon: _installing
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.download_outlined),
        label: Text(
          _installing
              ? l10n.t('workspace.installing')
              : l10n.t('workspace.installPackage'),
        ),
      ),
      body: SafeArea(
        child: ReadableWidth(
          maxWidth: 820,
          child: FutureBuilder<_PackagesData>(
            future: _data,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              }
              if (snapshot.hasError) {
                final error = snapshot.error;
                final message = error is PackageInstallException
                    ? packageInstallErrorText(l10n, error)
                    : l10n.t('workspace.loadFailed');
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.error_outline,
                          size: 42,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          message,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: _reload,
                          child: Text(l10n.t('common.retry')),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final data = snapshot.data!;
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                children: [
                  Text(
                    l10n.t('workspace.librariesHint'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Chip(
                      avatar: const Icon(Icons.terminal, size: 16),
                      label: Text(
                        l10n.t('workspace.pythonVersion', {
                          'version': data.manifest.pythonVersion,
                        }),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _SectionTitle(l10n.t('workspace.bundledTitle')),
                  _LibraryList(
                    libraries: data.manifest.bundled,
                    languageCode: l10n.locale.languageCode,
                  ),
                  const SizedBox(height: 18),
                  _SectionTitle(l10n.t('workspace.installedTitle')),
                  if (data.installed.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        l10n.t('workspace.installedEmpty'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    )
                  else
                    Card(
                      margin: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (var i = 0; i < data.installed.length; i++) ...[
                            if (i > 0) const Divider(height: 1),
                            _InstalledPackageTile(package: data.installed[i]),
                          ],
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 18,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.t('workspace.nativeNote'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _InstallPackageDialog extends StatefulWidget {
  const _InstallPackageDialog();

  @override
  State<_InstallPackageDialog> createState() => _InstallPackageDialogState();
}

class _InstallPackageDialogState extends State<_InstallPackageDialog> {
  final _name = TextEditingController();
  final _version = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _version.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final version = _version.text.trim();
    Navigator.pop(
      context,
      _PackageRequest(name, version.isEmpty ? null : version),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.t('workspace.installTitle')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            decoration: InputDecoration(
              labelText: l10n.t('workspace.packageName'),
              hintText: l10n.t('workspace.packageNameHint'),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _version,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            decoration: InputDecoration(
              labelText: l10n.t('workspace.packageVersion'),
              hintText: l10n.t('workspace.packageVersionHint'),
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.t('common.cancel')),
        ),
        FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : _submit,
          child: Text(l10n.t('workspace.installAction')),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, left: 4),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}

class _LibraryList extends StatelessWidget {
  const _LibraryList({required this.libraries, required this.languageCode});

  final List<PythonLibrary> libraries;
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < libraries.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.inventory_2_outlined),
              title: Text(
                '${libraries[i].name} ${libraries[i].version}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                libraries[i].summary(languageCode),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InstalledPackageTile extends StatelessWidget {
  const _InstalledPackageTile({required this.package});

  final InstalledPackage package;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return ListTile(
      leading: const Icon(Icons.extension_outlined),
      title: Text(
        '${package.name} ${package.version}',
        style: theme.textTheme.bodyMedium?.copyWith(
          fontFamily: 'monospace',
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        '${l10n.t('workspace.librarySize', {'size': _formatSize(package.sizeBytes)})}'
        ' · ${l10n.t('workspace.libraryInstalledAt', {'date': _formatDate(package.installedAt)})}',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.35,
        ),
      ),
    );
  }

  static String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes Б';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} КБ';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} МБ';
  }

  static String _formatDate(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    final local = value.toLocal();
    return '${two(local.day)}.${two(local.month)}.${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}
