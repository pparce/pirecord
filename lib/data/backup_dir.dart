/// La carpeta de las copias de seguridad: un directorio de la app en las
/// plataformas nativas; en la web no hay (allí no se hacen copias automáticas).
library;

export 'backup_dir_io.dart' if (dart.library.js_interop) 'backup_dir_web.dart';
