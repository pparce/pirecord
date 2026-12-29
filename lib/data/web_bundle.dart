import 'dart:convert';

import 'package:flutter/services.dart';

/// La versión web de la app empaquetada dentro de la app móvil (un solo asset con un
/// índice), para que el móvil la sirva en la red local y no haga falta ningún
/// servidor. La genera `tool/web_al_telefono.sh`; si no está, el asset va vacío.
class WebBundle {
  WebBundle._(this._data, this._index);

  final ByteData _data;
  final Map<String, List<int>> _index;
  final _cache = <String, Uint8List>{};

  static const asset = 'assets/web_bundle.bin';

  static Future<WebBundle?> load() async {
    try {
      final data = await rootBundle.load(asset);
      if (data.lengthInBytes < 4) return null;
      final len = data.getUint32(0);
      final index = (jsonDecode(
        utf8.decode(data.buffer.asUint8List(data.offsetInBytes + 4, len)),
      ) as Map).map((k, v) => MapEntry(k as String, (v as List).cast<int>()));
      return WebBundle._(ByteData.sublistView(data, 4 + len), index);
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> read(String path) async {
    final hit = _cache[path];
    if (hit != null) return hit;
    final e = _index[path];
    if (e == null) return null;
    final bytes = Uint8List.fromList(
      _data.buffer.asUint8List(_data.offsetInBytes + e[0], e[1]),
    );
    if (bytes.length < 512 * 1024) _cache[path] = bytes;
    return bytes;
  }
}
