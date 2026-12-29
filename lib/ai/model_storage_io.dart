import 'dart:io';

import 'package:llamadart/llamadart.dart';
import 'package:path_provider/path_provider.dart';

/// En Android e iOS, el modelo va en la carpeta de **datos** de la app, no en la de
/// caché (la que usa llamadart por defecto): el sistema puede vaciar la caché sin
/// preguntar cuando falta espacio, y serían 1,1 GB que volver a bajar.
///
/// Si ya estaba descargado en la caché (versiones anteriores), se traslada: se
/// comprueba (tamaño y SHA-256) y se mueve, sin descargar nada; dentro del mismo
/// almacenamiento es solo un cambio de nombre.
///
/// En escritorio se queda la caché compartida por usuario de llamadart.
Future<ModelDownloadManager> modelManager(
  ModelSource source, {
  String? sha256,
}) async {
  if (!Platform.isAndroid && !Platform.isIOS) {
    return DefaultModelDownloadManager();
  }
  final support = await getApplicationSupportDirectory();
  final manager = DefaultModelDownloadManager(
    defaultCacheDirectory: '${support.path}/llamadart/models',
  );
  try {
    if (await manager.get(source.cacheKey) == null) {
      final cache = await getApplicationCacheDirectory();
      final old = DefaultModelDownloadManager(
        defaultCacheDirectory: '${cache.path}/llamadart/models',
      );
      final entry = await old.get(source.cacheKey);
      if (entry != null) {
        await manager.importDownloadedFile(
          source,
          entry.filePath,
          options: ModelLoadOptions(sha256: sha256),
        );
        try {
          await old.remove(source.cacheKey);
        } catch (_) {}
        // ignore: avoid_print
        print('IA locale: modello spostato nella cartella dei dati');
      }
    }
  } catch (e) {
    // Si el traslado falla, se queda donde estaba y se descargará de nuevo.
    // ignore: avoid_print
    print('IA locale: spostamento non riuscito: $e');
  }
  return manager;
}
