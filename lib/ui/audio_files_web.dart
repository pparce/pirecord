import 'dart:typed_data';

Future<String> tempPath(String name) async => throw UnsupportedError('web');
Future<Uint8List> takeFile(String path) async => throw UnsupportedError('web');
Future<void> deleteFile(String path) async {}
Future<String> cacheFile(String name, Uint8List bytes) async =>
    throw UnsupportedError('web');
