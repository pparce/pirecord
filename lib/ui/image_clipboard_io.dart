import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// De momento solo en Linux, con las herramientas del escritorio. En los demás hace
/// falta código nativo: allí la imagen se guarda.
bool get canCopyImage => Platform.isLinux;

/// `false` si no se ha podido (p. ej. sin `wl-copy` ni `xclip`).
Future<bool> copyImage(Uint8List bytes) async {
  // En PNG: es lo que todos los programas saben pegar.
  final png = await compute(_toPng, bytes);
  if (png == null) return false;
  for (final (cmd, args) in const [
    ('wl-copy', ['--type', 'image/png']),
    ('xclip', ['-selection', 'clipboard', '-t', 'image/png']),
  ]) {
    try {
      final p = await Process.start(cmd, args);
      p.stdin.add(png);
      await p.stdin.close();
      final code = await p.exitCode.timeout(const Duration(seconds: 5));
      if (code == 0) return true;
    } catch (_) {} // no está, o no es su tipo de escritorio: el siguiente
  }
  return false;
}

Uint8List? _toPng(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  return image == null ? null : img.encodePng(image);
}
