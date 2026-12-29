import 'dart:typed_data';

import 'secure_channel.dart';

class LanServer {
  int get port => 0;

  static Future<LanServer?> start({
    required void Function(Wire wire) onConnection,
    Future<Uint8List?> Function(String path)? webAsset,
  }) async => null;

  Future<List<String>> addresses() async => const [];

  Future<void> close() async {}
}
