import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_services.dart';
import '../../app/widgets/adaptive_layout.dart';
import '../../core/feedback/app_feedback.dart';
import '../../core/sync/lan_sync_service.dart';
import '../../l10n/app_strings.dart';

enum _SyncMode { send, receive }

class LanSyncScreen extends ConsumerStatefulWidget {
  const LanSyncScreen({super.key});

  @override
  ConsumerState<LanSyncScreen> createState() => _LanSyncScreenState();
}

class _LanSyncScreenState extends ConsumerState<LanSyncScreen> {
  late final AppServices _services;
  _SyncMode _mode = _SyncMode.send;
  bool _running = false;
  String? _status;
  String? _error;
  double? _progress;
  LanDiscovery? _discovery;
  List<LanPeer> _peers = const [];

  @override
  void initState() {
    super.initState();
    _services = ref.read(appServicesProvider);
    unawaited(_startDiscovery());
  }

  @override
  void dispose() {
    unawaited(_discovery?.stop());
    super.dispose();
  }

  Future<void> _startDiscovery() async {
    await _discovery?.stop();
    final discovery = LanDiscovery(
      localId: 'local-${DateTime.now().microsecond}',
    );
    _discovery = discovery;
    setState(() {
      _peers = const [];
      _error = null;
      _status = null;
    });
    try {
      await discovery.start((peers) {
        if (!mounted || _mode != _SyncMode.send) return;
        setState(() => _peers = peers);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = context.l10n.t('lan.failed'));
    }
  }

  Future<void> _switchMode(_SyncMode mode) async {
    if (_running || mode == _mode) return;
    setState(() {
      _mode = mode;
      _peers = const [];
      _error = null;
      _status = null;
      _progress = null;
    });
    if (mode == _SyncMode.send) {
      await _startDiscovery();
    } else {
      await _discovery?.stop();
      _discovery = null;
    }
  }

  Future<bool> _confirmCode(String code, String peerLabel) async {
    if (!mounted) return false;
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(l10n.t('lan.codeTitle')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(
              code,
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700,
                letterSpacing: 4,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.t('lan.peerLabel', {'name': peerLabel}),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.t('lan.codeBody'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.t('lan.codeDecline')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.t('lan.codeConfirm')),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _receive() async {
    if (_running) return;
    setState(() {
      _running = true;
      _error = null;
      _status = context.l10n.t('lan.waiting');
      _progress = null;
    });
    try {
      final result = await LanReceiver.receive(
        deviceName: lanDeviceName(),
        confirmCode: _confirmCode,
        importExport: (file) => _services.exporter.importAll(
          file,
          allowedProviderIds: _services.providers.ids.toSet(),
        ),
        onProgress: (name, received, total) {
          if (!mounted) return;
          setState(() {
            _status = context.l10n.t('lan.receiving');
            _progress = total == 0 ? null : received / total;
          });
        },
      );
      _services.historyRevision.value++;
      if (!mounted) return;
      AppFeedback.success();
      setState(() {
        _status = context.l10n.t('lan.received', {
          'count': result.imported,
          'chats': context.l10n.plural('settings.chat', result.imported),
        });
        _progress = null;
      });
    } on LanSyncException catch (error) {
      if (!mounted) return;
      setState(() => _error = _messageFor(error.message));
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = context.l10n.t('lan.failed'));
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _send(LanPeer peer) async {
    if (_running) return;
    setState(() {
      _running = true;
      _error = null;
      _status = context.l10n.t('lan.connecting', {'name': peer.name});
      _progress = null;
    });
    try {
      final result = await LanSender.send(
        peer: peer,
        deviceName: lanDeviceName(),
        confirmCode: _confirmCode,
        createExport: () => _services.exporter.exportAll(),
        onProgress: (sent, total) {
          if (!mounted) return;
          setState(() {
            _status = context.l10n.t('lan.sending');
            _progress = total == 0 ? null : sent / total;
          });
        },
      );
      if (!mounted) return;
      AppFeedback.success();
      unawaited(_services.exporter.cleanupExports());
      setState(() {
        _status = context.l10n.t('lan.sent', {
          'count': result.imported,
          'chats': context.l10n.plural('settings.chat', result.imported),
        });
        _progress = null;
      });
    } on LanSyncException catch (error) {
      if (!mounted) return;
      setState(() => _error = _messageFor(error.message));
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = context.l10n.t('lan.failed'));
    } finally {
      unawaited(_services.exporter.cleanupExports());
      if (mounted) setState(() => _running = false);
    }
  }

  String _messageFor(String message) {
    final l10n = context.l10n;
    return switch (message) {
      'declined' => l10n.t('lan.declined'),
      'timeout' => l10n.t('lan.timeout'),
      _ => l10n.t('lan.failed'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.t('lan.title'))),
      body: SafeArea(
        child: ReadableWidth(
          maxWidth: 720,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    selected: _mode == _SyncMode.send,
                    onSelected: _running
                        ? null
                        : (_) => _switchMode(_SyncMode.send),
                    avatar: const Icon(Icons.upload_outlined, size: 18),
                    label: Text(l10n.t('lan.modeSend')),
                  ),
                  ChoiceChip(
                    selected: _mode == _SyncMode.receive,
                    onSelected: _running
                        ? null
                        : (_) => _switchMode(_SyncMode.receive),
                    avatar: const Icon(Icons.download_outlined, size: 18),
                    label: Text(l10n.t('lan.modeReceive')),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.4,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.dividerColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _mode == _SyncMode.send
                              ? Icons.upload_outlined
                              : Icons.download_outlined,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _mode == _SyncMode.send
                                ? l10n.t('lan.sendTitle')
                                : l10n.t('lan.receiveTitle'),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _mode == _SyncMode.send
                          ? l10n.t('lan.sendHint')
                          : l10n.t('lan.receiveHint'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_running) ...[
                      LinearProgressIndicator(value: _progress),
                      const SizedBox(height: 8),
                      Text(
                        _status ?? l10n.t('lan.waiting'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ] else if (_mode == _SyncMode.receive)
                      FilledButton.icon(
                        onPressed: _receive,
                        icon: const Icon(Icons.sensors),
                        label: Text(l10n.t('lan.startReceive')),
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: _startDiscovery,
                        icon: const Icon(Icons.refresh),
                        label: Text(l10n.t('lan.refresh')),
                      ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer.withValues(
                      alpha: 0.5,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
              if (_mode == _SyncMode.send) ...[
                const SizedBox(height: 18),
                Text(
                  l10n.t('lan.peerHint'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                if (_peers.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        _running
                            ? l10n.t('lan.searching')
                            : l10n.t('lan.noPeers'),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ),
                  )
                else
                  for (final peer in _peers)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const Icon(Icons.phone_android),
                        title: Text(peer.name),
                        subtitle: Text(peer.host),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _running ? null : () => _send(peer),
                      ),
                    ),
              ],
              if (!_running &&
                  _mode == _SyncMode.receive &&
                  _status != null) ...[
                const SizedBox(height: 12),
                Text(_status!, style: theme.textTheme.bodySmall),
              ],
              if (_running) ...[
                const SizedBox(height: 16),
                Text(
                  l10n.t('lan.secureHint'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
