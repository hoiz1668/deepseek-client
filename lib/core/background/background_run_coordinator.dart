import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../l10n/app_strings.dart';
import '../text/plain_preview.dart';
import 'notifications.dart';

enum BackgroundRunKind { chat, workspace }

/// Управляет foreground-сервисом на время генерации/выполнения скрипта и
/// показывает уведомление о результате, если приложение свёрнуто.
class BackgroundRunCoordinator {
  BackgroundRunCoordinator({
    BackgroundNotifications? notifications,
    DateTime Function()? clock,
  }) : _notifications = notifications ?? MethodChannelBackgroundNotifications(),
       _clock = clock ?? DateTime.now {
    _notifications.onNotificationTap = _handleTap;
  }

  final BackgroundNotifications _notifications;
  final DateTime Function() _clock;

  /// id чата, который нужно открыть после тапа по уведомлению (в том числе
  /// после холодного старта).
  final ValueNotifier<String?> pendingConversationId = ValueNotifier(null);

  bool backgroundWorkEnabled = true;
  bool notifyOnComplete = true;
  bool appInForeground = true;

  bool _active = false;
  String? _activeConversationId;
  BackgroundRunKind _activeKind = BackgroundRunKind.chat;
  DateTime? _lastUpdateAt;
  String? _lastUpdateText;

  bool get isActive => _active;
  String? get activeConversationId => _activeConversationId;

  Future<void> init() async {
    final id = await _notifications.takePendingConversationId();
    if (id != null && id.isNotEmpty) pendingConversationId.value = id;
  }

  void configure({
    required bool backgroundWork,
    required bool notifyOnComplete,
  }) {
    backgroundWorkEnabled = backgroundWork;
    this.notifyOnComplete = notifyOnComplete;
  }

  void setAppInForeground(bool value) {
    appInForeground = value;
  }

  Future<bool> hasNotificationPermission() =>
      _notifications.hasNotificationPermission();

  Future<void> requestNotificationPermission() =>
      _notifications.requestNotificationPermission();

  int resultIdFor(String conversationId) =>
      4200 + (conversationId.hashCode.abs() % 100000);

  Future<void> begin({
    required String conversationId,
    required String title,
    BackgroundRunKind kind = BackgroundRunKind.chat,
  }) async {
    if (!backgroundWorkEnabled) return;
    if (_active && _activeConversationId == conversationId) return;
    if (_active) await _notifications.stopForeground();
    _active = true;
    _activeConversationId = conversationId;
    _activeKind = kind;
    _lastUpdateAt = null;
    _lastUpdateText = null;
    await _notifications.startForeground(
      title: _runningTitle(kind),
      text: title.trim().isEmpty
          ? _runningFallback(kind)
          : plainPreview(title, maxLength: 80),
      conversationId: conversationId,
      kind: kind.name,
    );
  }

  Future<void> update(String text) async {
    if (!_active || !backgroundWorkEnabled) return;
    final compact = plainPreview(text, maxLength: 120);
    if (compact.isEmpty || compact == _lastUpdateText) return;
    final now = _clock();
    final last = _lastUpdateAt;
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 1200)) {
      return;
    }
    _lastUpdateAt = now;
    _lastUpdateText = compact;
    await _notifications.startForeground(
      title: _runningTitle(_activeKind),
      text: compact,
      conversationId: _activeConversationId,
      kind: _activeKind.name,
    );
  }

  Future<void> complete({
    required String conversationId,
    required String title,
    String? preview,
  }) async {
    if (!_active || _activeConversationId != conversationId) return;
    final wasForeground = appInForeground;
    final kind = _activeKind;
    _clearActive();
    await _notifications.stopForeground();
    if (!notifyOnComplete || wasForeground) return;
    final body = preview == null ? '' : plainPreview(preview, maxLength: 140);
    await _notifications.showResult(
      resultId: resultIdFor(conversationId),
      conversationId: conversationId,
      title: AppStrings.current.t(
        kind == BackgroundRunKind.workspace
            ? 'background.scriptCompletedTitle'
            : 'background.completedTitle',
      ),
      body: body.isEmpty ? title : body,
      notify: true,
    );
  }

  Future<void> awaitingAction({
    required String conversationId,
    required String title,
    required String actionDescription,
  }) async {
    if (!_active || _activeConversationId != conversationId) return;
    final wasForeground = appInForeground;
    _clearActive();
    await _notifications.stopForeground();
    if (!notifyOnComplete || wasForeground) return;
    await _notifications.showResult(
      resultId: resultIdFor(conversationId),
      conversationId: conversationId,
      title: AppStrings.current.t('background.awaitingTitle'),
      body: AppStrings.current.t('background.awaitingBody', {
        'title': title,
        'action': actionDescription,
      }),
      notify: true,
    );
  }

  Future<void> fail({
    required String conversationId,
    required String title,
    required String error,
  }) async {
    if (!_active || _activeConversationId != conversationId) return;
    final wasForeground = appInForeground;
    final kind = _activeKind;
    _clearActive();
    await _notifications.stopForeground();
    if (!notifyOnComplete || wasForeground) return;
    final body = plainPreview(error, maxLength: 160);
    await _notifications.showResult(
      resultId: resultIdFor(conversationId),
      conversationId: conversationId,
      title: AppStrings.current.t(
        kind == BackgroundRunKind.workspace
            ? 'background.scriptFailedTitle'
            : 'background.failedTitle',
      ),
      body: body.isEmpty ? title : body,
      notify: true,
    );
  }

  Future<void> cancel({String? conversationId}) async {
    if (!_active) return;
    if (conversationId != null && _activeConversationId != conversationId) {
      return;
    }
    _clearActive();
    await _notifications.stopForeground();
  }

  Future<void> cancelResult(String conversationId) =>
      _notifications.cancelResult(resultIdFor(conversationId));

  void dispose() {
    _notifications.onNotificationTap = null;
    pendingConversationId.dispose();
  }

  void _clearActive() {
    _active = false;
    _activeConversationId = null;
    _lastUpdateAt = null;
    _lastUpdateText = null;
  }

  void _handleTap(String conversationId) {
    pendingConversationId.value = conversationId;
  }

  String _runningTitle(BackgroundRunKind kind) {
    final l10n = AppStrings.current;
    return l10n.t(
      kind == BackgroundRunKind.workspace
          ? 'background.workspaceTitle'
          : 'background.chatTitle',
    );
  }

  String _runningFallback(BackgroundRunKind kind) {
    final l10n = AppStrings.current;
    return l10n.t(
      kind == BackgroundRunKind.workspace
          ? 'background.workspaceRunning'
          : 'background.chatRunning',
    );
  }
}
