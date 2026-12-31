import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tinyasr/tinyasr.dart';

/// Con el modelo de verdad (39 MB, no va en el repo):
///   flutter test test/tinyasr_test.dart --dart-define=TINYASR=/carpeta
/// La carpeta tiene los cuatro ficheros descomprimidos y es.wav / it.wav (16 kHz, mono).
const _dir = String.fromEnvironment('TINYASR');

Uint8List _wav(Int16List pcm, {int rate = 16000}) {
  final h = ByteData(44);
  void s(int at, String v) {
    for (var i = 0; i < 4; i++) {
      h.setUint8(at + i, v.codeUnitAt(i));
    }
  }

  s(0, 'RIFF');
  h.setUint32(4, 36 + pcm.length * 2, Endian.little);
  s(8, 'WAVE');
  s(12, 'fmt ');
  h.setUint32(16, 16, Endian.little);
  h.setUint16(20, 1, Endian.little);
  h.setUint16(22, 1, Endian.little);
  h.setUint32(24, rate, Endian.little);
  h.setUint32(28, rate * 2, Endian.little);
  h.setUint16(32, 2, Endian.little);
  h.setUint16(34, 16, Endian.little);
  s(36, 'data');
  h.setUint32(40, pcm.length * 2, Endian.little);
  return Uint8List.fromList([
    ...h.buffer.asUint8List(),
    ...pcm.buffer.asUint8List(),
  ]);
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('tinyasr'));
  tearDown(() => tmp.deleteSync(recursive: true));

  const files = (
    asr: '$_dir/en-es-it-pt.tzf',
    vad: '$_dir/silero_vad.onnx',
    lid: '$_dir/tinylid.bin',
    par: '$_dir/tinypar.tpar',
  );
  String run(String wav, {String? lang, void Function(int)? onProgress}) =>
      transcribeWav(
        files,
        wav,
        lang: lang,
        candidates: const ['it', 'es', 'en'],
        threads: 2,
        onProgress: onProgress,
      );

  test('la librería está y un modelo que falta da error, no un cierre', () {
    final f = File('${tmp.path}/a.wav')..writeAsBytesSync(_wav(Int16List(100)));
    expect(
      () => transcribeWav(
        (asr: '/no', vad: '/no', lid: '/no', par: '/no'),
        f.path,
        lang: 'it',
        candidates: const ['it'],
      ),
      throwsA(isA<TinyAsrException>()),
    );
  });

  test('un audio en otro formato se rechaza', () {
    final f = File('${tmp.path}/a.wav')
      ..writeAsBytesSync(_wav(Int16List(100), rate: 44100));
    expect(() => run(f.path, lang: 'it'), throwsA(isA<TinyAsrException>()));
    f.writeAsStringSync('nada');
    expect(() => run(f.path, lang: 'it'), throwsA(isA<TinyAsrException>()));
  });

  group('con el modelo', () {
    test('español e italiano, detectando la lengua', () {
      final seen = <int>[];
      final es = run('$_dir/es.wav', onProgress: seen.add);
      expect(es.toLowerCase(), contains('aprender portugués'));
      expect(seen.last, 100);
      expect(run('$_dir/es.wav', lang: 'es'), es);
      expect(run('$_dir/it.wav').toLowerCase(), contains('dinosauri'));
    });

    test('en silencio no se inventa nada', () {
      final f = File('${tmp.path}/a.wav')
        ..writeAsBytesSync(_wav(Int16List(16000 * 70)));
      expect(run(f.path), '');
      expect(run(f.path, lang: 'it'), '');
    });
  }, skip: _dir.isEmpty ? 'Sin --dart-define=TINYASR' : false);
}
