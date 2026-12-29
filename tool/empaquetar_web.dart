// Empaqueta build/web en un único asset (assets/web_bundle.bin) que la app móvil
// sirve en la red local. Formato: [u32 longitud del índice][índice JSON][datos],
// con el índice {ruta: [desplazamiento, longitud]} relativo al inicio de los datos.
// Cada fichero va comprimido con gzip: el móvil lo sirve tal cual con
// `Content-Encoding: gzip` (lo entienden todos los navegadores).
//
//   dart run tool/empaquetar_web.dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

void main() {
  final root = Directory('build/web');
  if (!root.existsSync()) {
    stderr.writeln('Falta build/web: ejecuta antes flutter build web.');
    exit(1);
  }
  final index = <String, List<int>>{};
  final data = BytesBuilder(copy: false);
  final files = root.listSync(recursive: true).whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files) {
    final rel = f.path.substring(root.path.length + 1).replaceAll(r'\', '/');
    // Sin service worker: la página la sirve el móvil por http y no hace falta caché.
    if (rel == 'flutter_service_worker.js' || rel.endsWith('.map')) continue;
    if (rel == 'assets/assets/web_bundle.bin') continue;
    // La build JS solo carga CanvasKit (completo o la variante de Chromium): fuera los
    // símbolos de depuración y los motores de la build WebAssembly.
    if (rel.endsWith('.symbols') ||
        rel.startsWith('canvaskit/skwasm') ||
        rel.startsWith('canvaskit/wimp') ||
        rel.startsWith('canvaskit/webparagraph/')) {
      continue;
    }
    final bytes = gzip.encode(f.readAsBytesSync());
    index[rel] = [data.length, bytes.length];
    data.add(bytes);
  }
  final idx = utf8.encode(jsonEncode(index));
  final out = BytesBuilder(copy: false)
    ..add((ByteData(4)..setUint32(0, idx.length)).buffer.asUint8List())
    ..add(idx)
    ..add(data.takeBytes());
  final bytes = out.takeBytes();
  File('assets/web_bundle.bin').writeAsBytesSync(bytes);
  stdout.writeln(
    'assets/web_bundle.bin: ${index.length} ficheros, '
    '${(bytes.length / 1024 / 1024).toStringAsFixed(1)} MB',
  );
}
