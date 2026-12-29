import 'dart:io';

import 'package:whisper_ggml/whisper_ggml.dart';

/// Whisper corre en Android, iOS, macOS, Windows y Linux.
bool get whisperSupported =>
    Platform.isAndroid ||
    Platform.isIOS ||
    Platform.isMacOS ||
    Platform.isWindows ||
    Platform.isLinux;

final _controller = WhisperController();

WhisperModel _model(String name) => switch (name) {
  'tiny' => WhisperModel.tiny,
  'small' => WhisperModel.small,
  _ => WhisperModel.base,
};

Future<String> whisperModelPath(String model) =>
    _controller.getPath(_model(model));

/// Si el modelo está entero en el disco.
Future<bool> whisperHasModel(String model) async {
  final f = File(await whisperModelPath(model));
  return f.existsSync() && f.lengthSync() == _model(model).sizeBytes;
}

/// Descarga el modelo (comprobando tamaño y SHA-256). Si falla, no deja nada.
Future<void> whisperDownload(String model) =>
    _controller.downloadModel(_model(model));

/// Lo bajado hasta ahora de una descarga en curso (el paquete no da progreso:
/// se mira el fichero parcial).
Future<int> whisperPartialBytes(String model) async {
  final f = File('${await whisperModelPath(model)}.download');
  try {
    return f.existsSync() ? f.lengthSync() : 0;
  } catch (_) {
    return 0;
  }
}

Future<void> whisperDelete(String model) async {
  final f = File(await whisperModelPath(model));
  if (f.existsSync()) await f.delete();
}

/// El texto de [audioPath] (m4a, ogg, wav…: lo convierte el paquete), o `null`
/// si falla. Corre en otro isolate.
Future<String?> whisperTranscribe(
  String model,
  String audioPath, {
  String lang = 'auto',
  void Function(int percent)? onProgress,
}) async {
  final r = await _controller.transcribe(
    model: _model(model),
    audioPath: audioPath,
    lang: lang,
    // Que una frase inventada no se repita por toda una grabación larga.
    maxContext: 0,
    suppressNonSpeechTokens: true,
    onProgress: onProgress,
  );
  return r?.transcription.text;
}
