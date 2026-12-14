import 'package:audioplayers/audioplayers.dart';

/// Короткие звуки интерфейса. Абстракция нужна, чтобы тесты проверяли
/// соблюдение настройки «Звуки» без запуска платформенного плеера.
abstract class AppSoundPlayer {
  Future<void> preload(Iterable<String> assets);

  /// true — звук воспроизведён; false — не удалось (нужен fallback).
  Future<bool> play(String asset, {double volume = 0.35});

  Future<void> dispose();
}

class AudioPlayersSoundPlayer implements AppSoundPlayer {
  final Map<String, AudioPlayer> _players = {};
  bool _preloaded = false;

  static String _assetPath(String asset) =>
      asset.startsWith('assets/') ? asset.substring('assets/'.length) : asset;

  Future<AudioPlayer> _playerFor(String asset) async {
    final existing = _players[asset];
    if (existing != null) return existing;
    final player = AudioPlayer();
    await player.setReleaseMode(ReleaseMode.stop);
    await player.setVolume(0.35);
    _players[asset] = player;
    return player;
  }

  @override
  Future<void> preload(Iterable<String> assets) async {
    if (_preloaded) return;
    _preloaded = true;
    for (final asset in assets) {
      try {
        final player = await _playerFor(asset);
        await player.setSource(AssetSource(_assetPath(asset)));
      } catch (_) {
        // Если платформа не поддерживает плеер, AppFeedback откатится на
        // системный звук.
      }
    }
  }

  @override
  Future<bool> play(String asset, {double volume = 0.35}) async {
    try {
      final player = await _playerFor(asset);
      await player.stop();
      await player.play(
        AssetSource(_assetPath(asset)),
        volume: volume,
        mode: PlayerMode.lowLatency,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> dispose() async {
    for (final player in _players.values) {
      try {
        await player.dispose();
      } catch (_) {}
    }
    _players.clear();
    _preloaded = false;
  }
}
