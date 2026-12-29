/// Whisper (whisper.cpp, paquete `whisper_ggml`) en las plataformas nativas; en
/// la web no hay (usa `dart:ffi`).
library;

export 'whisper_engine_stub.dart' if (dart.library.io) 'whisper_engine_io.dart';
