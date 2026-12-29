import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Una ruta nueva en la carpeta temporal.
Future<String> tempPath(String name) async {
  final dir = await getTemporaryDirectory();
  // En macOS la carpeta temporal (dentro de Caches) puede no existir aún.
  if (!await dir.exists()) await dir.create(recursive: true);
  return '${dir.path}/$name';
}

/// Lee el fichero y lo borra.
Future<Uint8List> takeFile(String path) async {
  final f = File(path);
  final bytes = await f.readAsBytes();
  await f.delete();
  return bytes;
}

Future<void> deleteFile(String path) async {
  final f = File(path);
  if (await f.exists()) await f.delete();
}

/// Escribe [bytes] en la carpeta temporal (si no estaba ya) y da su ruta.
Future<String> cacheFile(String name, Uint8List bytes) async {
  final f = File(await tempPath(name));
  if (!await f.exists()) await f.writeAsBytes(bytes);
  return f.path;
}
