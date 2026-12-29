import 'dart:convert';
import 'dart:math';

/// Lo que muestra el QR de un dispositivo que se quiere enlazar: quién es, su clave
/// pública y un secreto de un solo uso. El móvil lo lee con la cámara, así que el
/// secreto nunca pasa por la red; sin él no se puede completar el saludo de enlace.
class PairingOffer {
  PairingOffer({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.publicKey,
    required this.secret,
    this.addrs = const [],
    this.inbox,
    this.relay,
  });

  static const _prefix = 'NV1:';

  final String deviceId;
  final String name;
  final String platform;
  final String publicKey; // base64
  final List<int> secret;

  /// Direcciones `ip:puerto` en las que escucha el dispositivo (escritorio). La web no
  /// escucha: es ella la que se conecta al móvil.
  final List<String> addrs;

  /// Buzón y servidor de reenvío del dispositivo: por ahí lo encuentra el móvil por
  /// internet, aunque no estén en la misma red.
  final String? inbox;
  final String? relay;

  static List<int> newSecret() {
    final rng = Random.secure();
    return List.generate(32, (_) => rng.nextInt(256));
  }

  String encode() =>
      _prefix +
      base64Url.encode(
        utf8.encode(
          jsonEncode({
            'id': deviceId,
            'n': name,
            'p': platform,
            'k': publicKey,
            's': base64Url.encode(secret),
            'a': addrs,
            'i': ?inbox,
            'r': ?relay,
          }),
        ),
      );

  /// `null` si el texto no es un QR de enlace de esta app.
  static PairingOffer? tryParse(String text) {
    if (!text.startsWith(_prefix)) return null;
    try {
      final j = (jsonDecode(
        utf8.decode(base64Url.decode(text.substring(_prefix.length))),
      ) as Map).cast<String, Object?>();
      final secret = base64Url.decode(j['s'] as String);
      final key = base64Decode(j['k'] as String);
      if (secret.length != 32 || key.length != 32) return null;
      return PairingOffer(
        deviceId: j['id'] as String,
        name: j['n'] as String? ?? 'Dispositivo',
        platform: j['p'] as String? ?? '',
        publicKey: j['k'] as String,
        secret: secret,
        addrs: ((j['a'] as List?) ?? const []).cast<String>(),
        inbox: j['i'] as String?,
        relay: j['r'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}
