/// Dónde se guardan los bytes cifrados del almacén: un fichero en las plataformas
/// nativas y `localStorage` en la web. Quien llama nunca ve datos en claro aquí.
library;

export 'blob_store_io.dart' if (dart.library.js_interop) 'blob_store_web.dart';
