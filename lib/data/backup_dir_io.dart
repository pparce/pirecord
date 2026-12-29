import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'backup.dart' show backupExtensions;

/// `<soporte de la app>/backups`. En Android es lo único que entra en la copia de
/// seguridad del sistema en Google Drive (res/xml/backup_rules.xml); el almacén
/// no, porque su clave está en el Keystore y no viaja.
class BackupDir {
  BackupDir._(this._dir);
  final Directory _dir;

  String get path => _dir.path;

  static Future<BackupDir?> open() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/backups');
    await dir.create(recursive: true);
    return BackupDir._(dir);
  }

  /// Android: `Documents/Pirecord` en el almacenamiento compartido del teléfono.
  /// Está fuera de la app, así que sobrevive si se desinstala: ahí van copias
  /// cifradas que se abren con la contraseña del backup tras reinstalar.
  ///
  /// Desde Android 11 la app puede crear ficheros ahí sin permisos, pero solo ve
  /// (y borra) los suyos: los de una instalación anterior se quedan intactos y
  /// se abren con el selector del sistema.
  static Future<BackupDir?> outside() async {
    if (!Platform.isAndroid) return null;
    try {
      final ext = await getExternalStorageDirectory();
      if (ext == null) return null;
      final i = ext.path.indexOf('/Android/');
      if (i < 0) return null;
      final dir = Directory('${ext.path.substring(0, i)}/Documents/Pirecord');
      await dir.create(recursive: true);
      return BackupDir._(dir);
    } catch (_) {
      return null;
    }
  }

  /// Nombres de los ficheros de copia, del más nuevo al más viejo.
  Future<List<String>> list() async {
    final names = [
      await for (final f in _dir.list())
        if (f is File && backupExtensions.any((e) => f.path.endsWith('.$e')))
          f.uri.pathSegments.last,
    ]..sort((a, b) => b.compareTo(a));
    return names;
  }

  Future<Uint8List> read(String name) =>
      File('${_dir.path}/$name').readAsBytes();

  Future<int> size(String name) => File('${_dir.path}/$name').length();

  /// Escribe a un temporal y lo renombra: una copia a medias nunca parece buena.
  Future<void> write(String name, Uint8List bytes) async {
    final tmp = File('${_dir.path}/.$name.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename('${_dir.path}/$name');
  }

  Future<void> delete(String name) async {
    final f = File('${_dir.path}/$name');
    if (await f.exists()) await f.delete();
  }
}
