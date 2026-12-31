import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/dart.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tinyasr/tinyasr.dart';
import 'package:whisper_ggml/whisper_ggml.dart' show WhisperAudioConvert;

/// Un fichero del modelo: se baja en gzip y se guarda descomprimido.
typedef _File = ({String name, String sha256, int gzip, int size});

/// La revisión exacta de Hugging Face: lo que cambien después no afecta a la app.
const _base =
    'https://huggingface.co/TelegramMessenger/TinyASR/resolve/'
    '0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models';

const _asr = (
  name: 'en-es-it-pt.tzf',
  sha256: '7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20',
  gzip: 32201841,
  size: 36923569,
);
const _vad = (
  name: 'silero_vad.onnx',
  sha256: '4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13',
  gzip: 1936861,
  size: 2204103,
);
const _lid = (
  name: 'tinylid.bin',
  sha256: '40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876',
  gzip: 3877996,
  size: 4443098,
);
const _par = (
  name: 'tinypar.tpar',
  sha256: 'cc84c450dd4e4fd84932e09f1e4154cced22ce2026a2e949d26ceeca072a4d50',
  gzip: 714826,
  size: 809036,
);
const List<_File> _files = [_asr, _vad, _lid, _par];

/// Las lenguas entre las que elige «Automatica» (las de Impostazioni).
const _candidates = ['it', 'es', 'en'];

Future<Directory> _dir() async =>
    Directory('${(await getApplicationSupportDirectory()).path}/tinyasr');

bool _whole(Directory dir, _File f) {
  final file = File('${dir.path}/${f.name}');
  return file.existsSync() && file.lengthSync() == f.size;
}

/// Si el modelo está entero en el disco.
Future<bool> tinyHasModel() async {
  final dir = await _dir();
  return _files.every((f) => _whole(dir, f));
}

int _received = 0;

/// Lo bajado hasta ahora de una descarga en curso.
int get tinyReceivedBytes => _received;

/// Descarga lo que falte del modelo (comprobando tamaño y SHA-256). Un fichero solo
/// queda con su nombre cuando está entero.
Future<void> tinyDownload() async {
  _received = 0;
  final dir = await _dir();
  await dir.create(recursive: true);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    for (final f in _files) {
      if (_whole(dir, f)) {
        _received += f.gzip;
      } else {
        await _fetch(client, dir, f);
      }
    }
  } finally {
    client.close(force: true);
  }
}

Future<void> _fetch(HttpClient client, Directory dir, _File f) async {
  final uri = Uri.parse('$_base/${f.name}.gz');
  final gz = File('${dir.path}/${f.name}.gz.download');
  final raw = File('${dir.path}/${f.name}.download');
  try {
    final res = await (await client.getUrl(uri)).close();
    if (res.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${res.statusCode}', uri: uri);
    }
    final hash = const DartSha256().newHashSink();
    var got = 0;
    final out = gz.openWrite();
    try {
      await out.addStream(
        res.timeout(const Duration(seconds: 60)).map((chunk) {
          got += chunk.length;
          if (got > f.gzip) throw HttpException('Tamaño inesperado', uri: uri);
          hash.add(chunk);
          _received += chunk.length;
          return chunk;
        }),
      );
    } finally {
      await out.close();
    }
    hash.close();
    final sum = [
      for (final b in (await hash.hash()).bytes)
        b.toRadixString(16).padLeft(2, '0'),
    ].join();
    if (got != f.gzip || sum != f.sha256) {
      throw HttpException('El fichero no coincide', uri: uri);
    }
    await gz.openRead().transform(gzip.decoder).pipe(raw.openWrite());
    if (raw.lengthSync() != f.size) {
      throw HttpException('El fichero no coincide', uri: uri);
    }
    await raw.rename('${dir.path}/${f.name}');
  } finally {
    for (final t in [gz, raw]) {
      if (t.existsSync()) await t.delete();
    }
  }
}

Future<void> tinyDelete() async {
  final dir = await _dir();
  if (dir.existsSync()) await dir.delete(recursive: true);
}

/// El texto de [audioPath] (m4a, ogg, wav…), o `null` si falla. Corre en otro isolate.
Future<String?> tinyTranscribe(
  String audioPath, {
  String lang = 'auto',
  void Function(int percent)? onProgress,
}) async {
  final wav = File('$audioPath.16k.wav');
  final port = ReceivePort();
  try {
    final converted = await WhisperAudioConvert(
      audioInput: File(audioPath),
      audioOutput: wav,
    ).convert();
    if (converted == null) return null;
    final dir = (await _dir()).path;
    port.listen((p) => onProgress?.call(p as int));
    return await _inIsolate(dir, wav.path, lang, port.sendPort);
  } catch (e) {
    debugPrint('TinyASR: $e');
    return null;
  } finally {
    port.close();
    if (wav.existsSync()) await wav.delete();
  }
}

// Función aparte: el isolate solo se lleva lo que recibe aquí.
Future<String> _inIsolate(
  String dir,
  String wav,
  String lang,
  SendPort progress,
) => Isolate.run(
  () => transcribeWav(
    (
      asr: '$dir/${_asr.name}',
      vad: '$dir/${_vad.name}',
      lid: '$dir/${_lid.name}',
      par: '$dir/${_par.name}',
    ),
    wav,
    lang: lang == 'auto' ? null : lang,
    candidates: _candidates,
    // Solo los núcleos rápidos: mezclarlos con los lentos va peor.
    threads: Platform.isAndroid || Platform.isIOS
        ? 2
        : (Platform.numberOfProcessors ~/ 2).clamp(1, 4),
    onProgress: (p) => progress.send(min(p, 99)),
  ),
);
