// Copiar una imagen al portapapeles del sistema (Flutter solo sabe copiar texto).
export 'image_clipboard_stub.dart'
    if (dart.library.io) 'image_clipboard_io.dart';
