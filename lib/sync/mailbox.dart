import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'secure_channel.dart';

/// Sobres sellados para el buzón del servidor: para un dispositivo que ahora no está.
///
/// Como el otro no está para hacer un saludo, la clave sale de las claves estáticas
/// fijadas al enlazar: `HKDF(DH(estática_mía, estática_suya))`. Solo los dos
/// dispositivos enlazados pueden sellar y abrir. Cada sobre lleva un nonce aleatorio de
/// 192 bits (XChaCha20-Poly1305) y autentica remitente y destinatario (datos
/// asociados `de>para`): no se puede reenviar a otro ni devolver al remitente.
/// Si el servidor repite un sobre viejo, no pasa nada: la fusión ignora lo antiguo.
abstract final class Mailbox {
  static final _aead = Xchacha20.poly1305Aead();
  static final _x = X25519();

  static Future<SecretKey> _key(Identity me, List<int> peerPublicKey) async {
    final shared = await _x.sharedSecretKey(
      keyPair: me.keyPair,
      remotePublicKey: SimplePublicKey(peerPublicKey, type: KeyPairType.x25519),
    );
    return Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: shared,
      nonce: utf8.encode('pnote/mail-salt'),
      info: utf8.encode('pnote/v1/mail'),
    );
  }

  static Future<String> seal(
    Identity me,
    String toDeviceId,
    List<int> toPublicKey,
    Map<String, Object?> message,
  ) async {
    final box = await _aead.encrypt(
      utf8.encode(jsonEncode(message)),
      secretKey: await _key(me, toPublicKey),
      aad: utf8.encode('${me.id}>$toDeviceId'),
    );
    return base64Encode(
      utf8.encode(
        jsonEncode({
          'v': 1,
          'f': me.id,
          't': toDeviceId,
          'n': base64Encode(box.nonce),
          'c': base64Encode(box.cipherText),
          'm': base64Encode(box.mac.bytes),
        }),
      ),
    );
  }

  /// Remitente que dice ser el sobre (aún sin comprobar), o `null` si no es un sobre.
  static String? senderOf(String sealed) {
    try {
      final j = jsonDecode(utf8.decode(base64Decode(sealed))) as Map;
      return j['f'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Abre un sobre de [fromPublicKey]. `null` si no es para nosotros o está manipulado.
  static Future<Map<String, Object?>?> open(
    Identity me,
    List<int> fromPublicKey,
    String sealed,
  ) async {
    try {
      final j = (jsonDecode(utf8.decode(base64Decode(sealed))) as Map)
          .cast<String, Object?>();
      if (j['t'] != me.id) return null;
      final clear = await _aead.decrypt(
        SecretBox(
          base64Decode(j['c'] as String),
          nonce: base64Decode(j['n'] as String),
          mac: Mac(base64Decode(j['m'] as String)),
        ),
        secretKey: await _key(me, fromPublicKey),
        aad: utf8.encode('${j['f']}>${me.id}'),
      );
      return (jsonDecode(utf8.decode(clear)) as Map).cast<String, Object?>();
    } catch (_) {
      return null;
    }
  }
}
