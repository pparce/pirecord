// Copias de seguridad cifradas (.pirecordbak; antes .precordbak y .pnotebak, que se siguen
// abriendo igual): el formato de intercambio .pnote
// (exchange.dart) entero, cifrado con una clave sacada de una contraseña de backup.
//
// La contraseña es aparte de la de la app a propósito: en el móvil las notas se
// abren con una clave del llavero del dispositivo, que no sale de él; si el
// teléfono se pierde, esa clave se va con él. La copia tiene que poder abrirse en
// otro dispositivo, así que su clave sale de algo que tú sabes.
//
// Fichero: "PNB1" · u32 (big endian) con la longitud de la cabecera · cabecera
// JSON (sin datos de las notas: formato, fecha, sal e iteraciones) · caja
// ChaCha20-Poly1305 (nonce 12 + cifrado + mac 16) del JSON .pnote.

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

const backupExtension = 'pirecordbak';

/// Extensiones de copia que se reconocen: la de ahora y la de antes de llamarse
/// Pirecord.
const backupExtensions = ['pirecordbak', 'precordbak', 'pnotebak'];
const _magic = 'PNB1';
final _aead = Chacha20.poly1305Aead();

/// Iteraciones PBKDF2 de las copias nuevas (como el almacén con contraseña).
const backupIterations = 310000;

class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// La clave de las copias, ya derivada de la contraseña: se guarda en el llavero
/// del dispositivo para hacer copias sin pedir la contraseña cada vez.
class BackupKey {
  const BackupKey(this.bytes, this.salt, this.iterations);
  final List<int> bytes;
  final List<int> salt;
  final int iterations;

  static Future<BackupKey> derive(
    String password, {
    List<int>? salt,
    int iterations = backupIterations,
  }) async {
    final s = salt ?? _aead.newNonce() + _aead.newNonce(); // 24 bytes al azar
    final key = await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    ).deriveKeyFromPassword(password: password, nonce: s);
    return BackupKey(await key.extractBytes(), s, iterations);
  }

  Map<String, Object?> toJson() => {
    'key': base64Encode(bytes),
    'salt': base64Encode(salt),
    'iter': iterations,
  };

  static BackupKey? fromJson(Map<String, Object?>? j) {
    if (j == null) return null;
    try {
      return BackupKey(
        base64Decode(j['key'] as String),
        base64Decode(j['salt'] as String),
        (j['iter'] as num).toInt(),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Cifra [data] (un .pnote) en un fichero de copia.
Future<Uint8List> sealBackup(
  Map<String, Object?> data,
  BackupKey key, {
  DateTime? at,
}) async {
  final header = utf8.encode(
    jsonEncode({
      'format': 'pnote-backup',
      'version': 1,
      'createdAt': (at ?? DateTime.now()).toIso8601String(),
      'kdf': 'pbkdf2-sha256',
      'iter': key.iterations,
      'salt': base64Encode(key.salt),
    }),
  );
  final box = await _aead.encrypt(
    utf8.encode(jsonEncode(data)),
    secretKey: SecretKey(key.bytes),
    aad: header,
  );
  final out = BytesBuilder(copy: false)
    ..add(ascii.encode(_magic))
    ..add((ByteData(4)..setUint32(0, header.length)).buffer.asUint8List())
    ..add(header)
    ..add(box.concatenation());
  return out.toBytes();
}

/// La cabecera de una copia (sin descifrar): fecha, sal, iteraciones.
Map<String, Object?> backupHeader(Uint8List raw) => _split(raw).header;

/// La fecha en que se hizo una copia, o `null` si el fichero no es una copia.
DateTime? backupDate(Uint8List raw) {
  try {
    return DateTime.tryParse(backupHeader(raw)['createdAt'] as String? ?? '');
  } catch (_) {
    return null;
  }
}

/// Descifra una copia con su contraseña. Lanza [BackupException] si el fichero no
/// es una copia o la contraseña no es la suya.
Future<Map<String, Object?>> openBackup(Uint8List raw, String password) async {
  final (:header, :headerBytes, :body) = _split(raw);
  final salt = base64Decode(header['salt'] as String? ?? '');
  final iter = (header['iter'] as num?)?.toInt() ?? backupIterations;
  final key = await BackupKey.derive(password, salt: salt, iterations: iter);
  return openBackupWithKey(raw, key, headerBytes: headerBytes, body: body);
}

/// Como [openBackup], con la clave ya derivada (la de este dispositivo).
Future<Map<String, Object?>> openBackupWithKey(
  Uint8List raw,
  BackupKey key, {
  List<int>? headerBytes,
  Uint8List? body,
}) async {
  if (headerBytes == null || body == null) {
    final s = _split(raw);
    headerBytes = s.headerBytes;
    body = s.body;
  }
  final List<int> clear;
  try {
    clear = await _aead.decrypt(
      SecretBox.fromConcatenation(body, nonceLength: 12, macLength: 16),
      secretKey: SecretKey(key.bytes),
      aad: headerBytes,
    );
  } on SecretBoxAuthenticationError {
    throw const BackupException('Password del backup sbagliata.');
  }
  final data = jsonDecode(utf8.decode(clear));
  if (data is! Map) throw const BackupException('Backup danneggiato.');
  return data.cast<String, Object?>();
}

({Map<String, Object?> header, List<int> headerBytes, Uint8List body}) _split(
  Uint8List raw,
) {
  if (raw.length < 8 || ascii.decode(raw.sublist(0, 4)) != _magic) {
    throw const BackupException('Non è un backup di Pirecord.');
  }
  final len = ByteData.sublistView(raw, 4, 8).getUint32(0);
  if (8 + len > raw.length) throw const BackupException('Backup danneggiato.');
  final headerBytes = raw.sublist(8, 8 + len);
  final header = (jsonDecode(utf8.decode(headerBytes)) as Map)
      .cast<String, Object?>();
  return (header: header, headerBytes: headerBytes, body: raw.sublist(8 + len));
}
