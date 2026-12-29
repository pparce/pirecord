import 'package:llamadart/llamadart.dart';

/// Web: lo guarda el navegador; no hay carpeta que elegir.
Future<ModelDownloadManager> modelManager(
  ModelSource source, {
  String? sha256,
}) async => DefaultModelDownloadManager();
