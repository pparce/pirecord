import 'dart:convert';

import 'package:cryptography/cryptography.dart';

/// Un instalador publicado para una plataforma.
class ReleaseAsset {
  const ReleaseAsset({
    required this.version,
    required this.build,
    required this.url,
    required this.size,
    required this.sha256,
  });

  final String version;
  final int build;
  final Uri url;
  final int size;

  /// En hexadecimal, minúsculas.
  final String sha256;

  Map<String, Object?> toJson() => {
    'version': version,
    'build': build,
    'url': '$url',
    'size': size,
    'sha256': sha256,
  };

  static ReleaseAsset? tryParse(Object? j) {
    if (j is! Map) return null;
    final url = Uri.tryParse('${j['url']}');
    final build = j['build'], size = j['size'], hash = j['sha256'];
    if (url == null || !url.isScheme('https')) return null;
    if (build is! int || size is! int || size <= 0) return null;
    if (hash is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
      return null;
    }
    return ReleaseAsset(
      version: '${j['version']}',
      build: build,
      url: url,
      size: size,
      sha256: hash,
    );
  }
}

/// `latest.json`: qué instalador hay para cada plataforma, firmado (Ed25519) con la clave
/// que solo está en el ordenador que publica. El repositorio de descargas es público y
/// no se da por fiable: sin firma válida, la app no baja ni ejecuta nada.
///
/// `{"payload": <base64 de JSON>, "sig": <base64>}`. Se firma [context] + los bytes tal
/// cual, así que una firma de otra cosa (los DMG del appcast) no vale aquí.
class ReleaseManifest {
  const ReleaseManifest(this.assets);

  static const context = 'pirecord-latest-v1\n';

  /// android, windows, linux, macos.
  final Map<String, ReleaseAsset> assets;

  static List<int> _signed(List<int> payload) => [
    ...utf8.encode(context),
    ...payload,
  ];

  Future<String> sign(SimpleKeyPair key) async {
    final payload = utf8.encode(
      jsonEncode({for (final e in assets.entries) e.key: e.value.toJson()}),
    );
    final sig = await Ed25519().sign(_signed(payload), keyPair: key);
    return jsonEncode({
      'payload': base64Encode(payload),
      'sig': base64Encode(sig.bytes),
    });
  }

  /// Lanza [FormatException] si no está bien formado o la firma no es de [publicKey].
  static Future<ReleaseManifest> verify(String text, String publicKey) async {
    final j = jsonDecode(text);
    if (j is! Map || j['payload'] is! String || j['sig'] is! String) {
      throw const FormatException('Manifiesto mal formado');
    }
    final payload = base64Decode(j['payload'] as String);
    final ok = await Ed25519().verify(
      _signed(payload),
      signature: Signature(
        base64Decode(j['sig'] as String),
        publicKey: SimplePublicKey(
          base64Decode(publicKey),
          type: KeyPairType.ed25519,
        ),
      ),
    );
    if (!ok) throw const FormatException('Firma no válida');
    final m = jsonDecode(utf8.decode(payload));
    if (m is! Map) throw const FormatException('Manifiesto mal formado');
    return ReleaseManifest({
      for (final e in m.entries) '${e.key}': ?ReleaseAsset.tryParse(e.value),
    });
  }
}
