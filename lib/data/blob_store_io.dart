import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

class BlobStore {
  BlobStore._(this._dir);

  final Directory _dir;

  static Future<BlobStore> open() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/pnote');
    await dir.create(recursive: true);
    return BlobStore._(dir);
  }

  Future<Uint8List?> read(String name) async {
    final f = File('${_dir.path}/$name');
    return await f.exists() ? f.readAsBytes() : null;
  }

  /// Escritura atómica: primero a un temporal y luego renombrar, para que un
  /// cierre a medias no deje el almacén corrupto.
  Future<void> write(String name, Uint8List bytes) async {
    final tmp = File('${_dir.path}/$name.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename('${_dir.path}/$name');
  }

  Future<void> delete(String name) async {
    final f = File('${_dir.path}/$name');
    if (await f.exists()) await f.delete();
  }
}
