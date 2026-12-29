import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

class BlobStore {
  BlobStore._(this._prefs);

  final SharedPreferences _prefs;

  static Future<BlobStore> open() async =>
      BlobStore._(await SharedPreferences.getInstance());

  Future<Uint8List?> read(String name) async {
    final s = _prefs.getString('nv.$name');
    return s == null ? null : base64Decode(s);
  }

  Future<void> write(String name, Uint8List bytes) =>
      _prefs.setString('nv.$name', base64Encode(bytes));

  Future<void> delete(String name) => _prefs.remove('nv.$name');
}
