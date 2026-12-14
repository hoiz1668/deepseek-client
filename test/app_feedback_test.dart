import 'package:flutter_test/flutter_test.dart';
import 'package:ownkey/core/feedback/app_feedback.dart';
import 'package:ownkey/core/feedback/sound_player.dart';

class _FakeSoundPlayer implements AppSoundPlayer {
  final List<String> played = [];

  @override
  Future<void> preload(Iterable<String> assets) async {}

  @override
  Future<bool> play(String asset, {double volume = 0.35}) async {
    played.add(asset);
    return true;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeSoundPlayer player;

  setUp(() {
    player = _FakeSoundPlayer();
    AppFeedback.soundPlayer = player;
    AppFeedback.configure(haptics: false, sounds: true);
  });

  tearDown(() {
    AppFeedback.soundPlayer = AudioPlayersSoundPlayer();
    AppFeedback.configure(haptics: true, sounds: true);
  });

  test('звуки выключены — плеер не вызывается', () async {
    AppFeedback.configure(haptics: false, sounds: false);
    AppFeedback.success();
    AppFeedback.error();
    AppFeedback.taskCompleted();
    AppFeedback.taskFailed();
    await Future<void>.delayed(Duration.zero);
    expect(player.played, isEmpty);
  });

  test('успех/ошибка и задачи используют свои ассеты', () async {
    AppFeedback.success();
    AppFeedback.error();
    AppFeedback.taskCompleted();
    AppFeedback.taskFailed();
    await Future<void>.delayed(Duration.zero);

    expect(player.played.where((a) => a == AppFeedback.successAsset).length, 2);
    expect(player.played.where((a) => a == AppFeedback.errorAsset).length, 2);
  });
}
