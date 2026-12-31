/// TinyASR por FFI. Todo bloquea: usarlo en un isolate aparte.
@DefaultAsset('package:tinyasr/tinyasr.dart')
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

@Native<
  Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Size)
>(symbol: 'tinyasr_load_file')
external Pointer<Void> _load(
  Pointer<Utf8> asr,
  Pointer<Utf8> vad,
  Pointer<Utf8> err,
  int errLen,
);
@Native<Int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, Size)>(
  symbol: 'tinyasr_set_para_file',
)
external int _setPara(
  Pointer<Void> m,
  Pointer<Utf8> path,
  Pointer<Utf8> err,
  int errLen,
);
@Native<Void Function(Pointer<Void>, Uint32)>(symbol: 'tinyasr_set_threads')
external void _setThreads(Pointer<Void> m, int n);
@Native<Void Function(Pointer<Void>)>(symbol: 'tinyasr_free')
external void _free(Pointer<Void> m);
@Native<
  Pointer<Void> Function(
    Pointer<Void>,
    Pointer<Utf8>,
    Uint32,
    Pointer<Utf8>,
    Size,
  )
>(symbol: 'tinyasr_file_new')
external Pointer<Void> _fileNew(
  Pointer<Void> m,
  Pointer<Utf8> lang,
  int beam,
  Pointer<Utf8> err,
  int errLen,
);
@Native<Void Function(Pointer<Void>, Pointer<Float>, Size)>(
  symbol: 'tinyasr_file_push',
)
external void _filePush(Pointer<Void> f, Pointer<Float> pcm, int n);
@Native<Void Function(Pointer<Void>)>(symbol: 'tinyasr_file_finish')
external void _fileFinish(Pointer<Void> f);
@Native<Pointer<Utf8> Function(Pointer<Void>)>(symbol: 'tinyasr_file_next')
external Pointer<Utf8> _fileNext(Pointer<Void> f);
@Native<Void Function(Pointer<Void>)>(symbol: 'tinyasr_file_free')
external void _fileFree(Pointer<Void> f);
@Native<Pointer<Void> Function(Pointer<Uint8>, Size)>(symbol: 'tinylid_load')
external Pointer<Void> _lidLoad(Pointer<Uint8> model, int len);
@Native<Int32 Function(Pointer<Void>, Pointer<Uint8>, Size)>(
  symbol: 'tinylid_set_vad',
)
external int _lidSetVad(Pointer<Void> m, Pointer<Uint8> vad, int len);
@Native<
  Int32 Function(
    Pointer<Void>,
    Pointer<Float>,
    Size,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Size,
    Pointer<Float>,
  )
>(symbol: 'tinylid_detect')
external int _lidDetect(
  Pointer<Void> m,
  Pointer<Float> pcm,
  int n,
  Pointer<Utf8> candidates,
  Pointer<Utf8> out,
  int outLen,
  Pointer<Float> p,
);
@Native<Void Function(Pointer<Void>)>(symbol: 'tinylid_free')
external void _lidFree(Pointer<Void> m);

class TinyAsrException implements Exception {
  TinyAsrException(this.message);
  final String message;
  @override
  String toString() => 'TinyAsrException: $message';
}

/// Los ficheros del modelo, ya descomprimidos.
typedef TinyAsrFiles = ({String asr, String vad, String lid, String par});

const _rate = 16000;
const _errLen = 512;

/// El texto de [wavPath] (WAV PCM de 16 bits, mono, 16 kHz). [lang]: el código de la
/// lengua, o `null` para detectar cuál de [candidates] se habla. Vacío si no hay voz.
/// Lee el audio a trozos: la memoria no crece con la duración.
String transcribeWav(
  TinyAsrFiles files,
  String wavPath, {
  String? lang,
  required List<String> candidates,
  int threads = 1,
  void Function(int percent)? onProgress,
}) {
  final wav = _Wav.open(wavPath);
  final arena = Arena();
  try {
    final buf = arena<Float>(_Wav.chunk * 60);
    final l = lang ?? _detect(files, wav, buf, candidates, arena);
    if (l == null) return '';
    final err = arena<Uint8>(_errLen).cast<Utf8>();
    final models = _load(
      files.asr.toNativeUtf8(allocator: arena),
      files.vad.toNativeUtf8(allocator: arena),
      err,
      _errLen,
    );
    if (models == nullptr) throw TinyAsrException(err.toDartString());
    arena.using(models, _free);
    _setThreads(models, threads);
    // Sin párrafos también vale: un fallo aquí no impide transcribir.
    _setPara(models, files.par.toNativeUtf8(allocator: arena), err, _errLen);
    final f = _fileNew(
      models,
      l.toNativeUtf8(allocator: arena),
      0,
      err,
      _errLen,
    );
    if (f == nullptr) throw TinyAsrException(err.toDartString());
    // Se libera antes que los modelos (la arena suelta en orden inverso).
    arena.using(f, _fileFree);

    final text = StringBuffer();
    void drain() {
      for (var p = _fileNext(f); p != nullptr; p = _fileNext(f)) {
        for (final w in jsonDecode(p.toDartString()) as List) {
          if (text.isNotEmpty && w['join'] != true) text.write(' ');
          text.write(w['text']);
        }
      }
    }

    wav.rewind();
    var done = 0;
    for (var n = wav.read(buf, 10); n > 0; n = wav.read(buf, 10)) {
      _filePush(f, buf, n);
      drain();
      done += n;
      onProgress?.call(done * 100 ~/ wav.samples);
    }
    _fileFinish(f);
    drain();
    return text.toString();
  } finally {
    arena.releaseAll();
    wav.close();
  }
}

/// La lengua del primer minuto con voz, o `null` si no hay voz en todo el audio.
String? _detect(
  TinyAsrFiles files,
  _Wav wav,
  Pointer<Float> buf,
  List<String> candidates,
  Arena arena,
) {
  Pointer<Uint8> bytes(String path, void Function(int) len) {
    final b = File(path).readAsBytesSync();
    len(b.length);
    return arena<Uint8>(b.length)..asTypedList(b.length).setAll(0, b);
  }

  var n = 0;
  final model = bytes(files.lid, (l) => n = l);
  final lid = _lidLoad(model, n);
  if (lid == nullptr) throw TinyAsrException('detector de lengua no válido');
  try {
    final vad = bytes(files.vad, (l) => n = l);
    if (_lidSetVad(lid, vad, n) != 0) {
      throw TinyAsrException('detector de voz no válido');
    }
    final list = candidates.join(',').toNativeUtf8(allocator: arena);
    final out = arena<Uint8>(32).cast<Utf8>();
    for (var n = wav.read(buf, 60); n > 0; n = wav.read(buf, 60)) {
      final r = _lidDetect(lid, buf, n, list, out, 32, nullptr);
      if (r == 1) return out.toDartString();
      if (r < 0) throw TinyAsrException('no se pudo detectar la lengua');
    }
    return null;
  } finally {
    _lidFree(lid);
  }
}

class _Wav {
  _Wav._(this._f, this._start, this.samples);

  /// Muestras de un segundo.
  static const chunk = _rate;

  final RandomAccessFile _f;
  final int _start;
  final int samples;
  int _pos = 0;

  static _Wav open(String path) {
    final f = File(path).openSync();
    try {
      final length = f.lengthSync();
      String id(List<int> b, int i) => String.fromCharCodes(b, i, i + 4);
      final riff = f.readSync(12);
      if (riff.length < 12 || id(riff, 0) != 'RIFF' || id(riff, 8) != 'WAVE') {
        throw TinyAsrException('no es un WAV');
      }
      var ok = false;
      for (var at = 12; at + 8 <= length;) {
        f.setPositionSync(at);
        final h = f.readSync(8);
        final size = ByteData.sublistView(h).getUint32(4, Endian.little);
        final body = at + 8;
        if (id(h, 0) == 'fmt ') {
          final b = ByteData.sublistView(f.readSync(16));
          ok =
              b.getUint16(0, Endian.little) == 1 &&
              b.getUint16(2, Endian.little) == 1 &&
              b.getUint32(4, Endian.little) == _rate &&
              b.getUint16(14, Endian.little) == 16;
        } else if (id(h, 0) == 'data') {
          if (!ok) break;
          final n = size < length - body ? size : length - body;
          return _Wav._(f, body, n ~/ 2);
        }
        at = body + size + (size.isOdd ? 1 : 0);
      }
      throw TinyAsrException('el WAV no es PCM de 16 bits, mono, 16 kHz');
    } catch (_) {
      f.closeSync();
      rethrow;
    }
  }

  void rewind() => _pos = 0;

  /// Lee hasta [seconds] segundos en [out]; devuelve las muestras leídas.
  int read(Pointer<Float> out, int seconds) {
    final left = samples - _pos;
    final want = left < chunk * seconds ? left : chunk * seconds;
    if (want <= 0) return 0;
    _f.setPositionSync(_start + _pos * 2);
    final b = _f.readSync(want * 2);
    final n = b.length ~/ 2;
    final data = ByteData.sublistView(b);
    final o = out.asTypedList(n);
    for (var i = 0; i < n; i++) {
      o[i] = data.getInt16(i * 2, Endian.little) / 32768;
    }
    _pos += n;
    return n;
  }

  void close() => _f.closeSync();
}
