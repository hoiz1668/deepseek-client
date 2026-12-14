import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// Генерирует короткие WAV-ассеты для AppFeedback.
/// Запуск: dart run tool/generate_sounds.dart
void main() {
  Directory('assets/sounds').createSync(recursive: true);
  _writeWav(
    'assets/sounds/success.wav',
    _render(
      durationMs: 85,
      tones: const [
        (frequency: 880, startMs: 0, lengthMs: 45, gain: 0.34),
        (frequency: 1320, startMs: 35, lengthMs: 45, gain: 0.25),
      ],
    ),
  );
  _writeWav(
    'assets/sounds/error.wav',
    _render(
      durationMs: 150,
      tones: const [
        (frequency: 260, startMs: 0, lengthMs: 90, gain: 0.3),
        (frequency: 190, startMs: 65, lengthMs: 80, gain: 0.25),
      ],
    ),
  );
}

List<int> _render({
  required int durationMs,
  required List<({int frequency, int startMs, int lengthMs, double gain})>
  tones,
  int sampleRate = 44100,
}) {
  final samples = (sampleRate * durationMs / 1000).round();
  final pcm = Int16List(samples);
  for (final tone in tones) {
    final start = (sampleRate * tone.startMs / 1000).round();
    final length = (sampleRate * tone.lengthMs / 1000).round();
    for (var i = 0; i < length && start + i < samples; i++) {
      final t = i / sampleRate;
      final progress = i / length;
      // Мягкая атака и экспоненциальное затухание — без резких щелчков.
      final attack = math.min(1.0, progress / 0.12);
      final decay = math.exp(-4.2 * progress);
      final envelope = attack * decay;
      final value =
          math.sin(2 * math.pi * tone.frequency * t) * tone.gain * envelope;
      pcm[start + i] = (pcm[start + i] + value * 32767).round().clamp(-32768, 32767);
    }
  }
  return pcm.toList();
}

void _writeWav(String path, List<int> samples) {
  const sampleRate = 44100;
  const channels = 1;
  const bits = 16;
  final dataSize = samples.length * 2;
  final bytes = BytesBuilder();
  void ascii(String value) => bytes.add(value.codeUnits);
  void u16(int value) =>
      bytes.add([value & 0xff, (value >> 8) & 0xff]);
  void u32(int value) => bytes.add([
    value & 0xff,
    (value >> 8) & 0xff,
    (value >> 16) & 0xff,
    (value >> 24) & 0xff,
  ]);

  ascii('RIFF');
  u32(36 + dataSize);
  ascii('WAVE');
  ascii('fmt ');
  u32(16);
  u16(1); // PCM
  u16(channels);
  u32(sampleRate);
  u32(sampleRate * channels * bits ~/ 8);
  u16(channels * bits ~/ 8);
  u16(bits);
  ascii('data');
  u32(dataSize);
  for (final sample in samples) {
    u16(sample & 0xffff);
  }
  File(path).writeAsBytesSync(bytes.takeBytes());
}
