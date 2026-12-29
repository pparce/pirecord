/// Ficheros temporales del audio: en las plataformas nativas, de verdad; en la
/// web no hay (allí no se graba y se reproduce desde un data: URI).
library;

export 'audio_files_io.dart'
    if (dart.library.js_interop) 'audio_files_web.dart';
