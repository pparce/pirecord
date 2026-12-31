/// TinyASR (paquete local `packages/tinyasr`) en las plataformas nativas; en la
/// web no hay (usa `dart:ffi`).
library;

export 'tinyasr_engine_stub.dart' if (dart.library.io) 'tinyasr_engine_io.dart';
