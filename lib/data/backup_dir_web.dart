import 'dart:typed_data';

/// En la web no hay carpeta de copias.
class BackupDir {
  BackupDir._();
  String get path => '';
  static Future<BackupDir?> open() async => null;
  static Future<BackupDir?> outside() async => null;
  Future<List<String>> list() async => const [];
  Future<Uint8List> read(String name) => throw UnsupportedError('web');
  Future<int> size(String name) async => 0;
  Future<void> write(String name, Uint8List bytes) async {}
  Future<void> delete(String name) async {}
}
