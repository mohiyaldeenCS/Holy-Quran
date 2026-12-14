import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

const _sampleRate = 8000;
const _toneHz = 220.0;
// Quiet enough to leave in a pocket, loud enough that a person next to the
// phone can tell it is playing.
const _amplitude = 0.08;

/// A mono 16-bit PCM WAV of [length] holding a plain tone. It is not a
/// recitation and says nothing: the audio scenarios measure the player, not
/// what is played.
Uint8List syntheticToneWav(Duration length) {
  final samples = _sampleRate * length.inSeconds;
  final bytes = ByteData(44 + samples * 2);
  void tag(int at, String text) {
    for (var i = 0; i < text.length; i++) {
      bytes.setUint8(at + i, text.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  bytes.setUint32(4, 36 + samples * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  bytes
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, _sampleRate, Endian.little)
    ..setUint32(28, _sampleRate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  tag(36, 'data');
  bytes.setUint32(40, samples * 2, Endian.little);
  for (var i = 0; i < samples; i++) {
    final value = math.sin(2 * math.pi * _toneHz * i / _sampleRate);
    bytes.setInt16(
      44 + i * 2,
      (value * _amplitude * 32767).round(),
      Endian.little,
    );
  }
  return bytes.buffer.asUint8List();
}

/// Writes [syntheticToneWav] to `tone.wav` in [folder] and returns the file.
Future<File> writeSyntheticTone(Directory folder, Duration length) async {
  final file = File('${folder.path}/tone.wav');
  await file.writeAsBytes(syntheticToneWav(length), flush: true);
  return file;
}
