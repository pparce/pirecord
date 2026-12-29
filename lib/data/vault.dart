import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'blob_store.dart';

/// Cómo se protege la clave de datos de este dispositivo.
enum VaultMode {
  /// Aún no hay almacén.
  none,

  /// Clave aleatoria guardada en el llavero del sistema (Keychain / Keystore).
  /// Es la del móvil; el acceso a la app se protege con huella / PIN del sistema.
  device,

  /// Clave envuelta con una derivada de la contraseña (escritorio y web).
  password,
}

/// El almacén cifrado en reposo. Todo lo que se escribe a disco o a `localStorage`
/// pasa por aquí: una clave de datos (DEK) aleatoria de 256 bits cifra el contenido
/// con ChaCha20-Poly1305, y esa DEK queda o en el llavero del sistema o envuelta
/// con una clave derivada de la contraseña (PBKDF2-HMAC-SHA256).
class Vault {
  Vault._(this._blobs, this._dek, this._header);

  static const _file = 'vault.bin';
  static const _dekKey = 'nv.dek';
  static final _magic = ascii.encode('NV1');
  static final _aead = Chacha20.poly1305Aead();
  // En macOS, el Llavero de protección de datos exige el entitlement
  // keychain-access-groups, que solo existe con firma de un equipo de Apple; las
  // compilaciones locales (firma ad hoc) fallan con -34018. El Llavero clásico
  // del usuario no lo necesita y sigue protegido por su sesión.
  static const _storage = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  final BlobStore _blobs;
  final SecretKey _dek;
  Map<String, Object?> _header;

  VaultMode get mode =>
      _header['mode'] == 'password' ? VaultMode.password : VaultMode.device;

  /// PBKDF2 en Dart puro es lento en el navegador cuando la página no es un
  /// contexto seguro; se guarda en la cabecera, así que se puede subir más adelante.
  static int get _iterations => kIsWeb ? 120000 : 310000;

  static Future<VaultMode> probe(BlobStore blobs) async {
    final raw = await blobs.read(_file);
    if (raw == null) return VaultMode.none;
    final header = _split(raw).header;
    return header['mode'] == 'password' ? VaultMode.password : VaultMode.device;
  }

  static Future<Vault> createWithDeviceKey(BlobStore blobs) async {
    final dek = await _aead.newSecretKey();
    await _storage.write(
      key: _dekKey,
      value: base64Encode(await dek.extractBytes()),
    );
    final v = Vault._(blobs, dek, {'mode': 'device'});
    await v.save(const {});
    return v;
  }

  static Future<Vault> openWithDeviceKey(BlobStore blobs) async {
    final b64 = await _storage.read(key: _dekKey);
    if (b64 == null) {
      throw StateError(
        'La clave del almacén no está en el llavero de este dispositivo.',
      );
    }
    final raw = (await blobs.read(_file))!;
    return Vault._(blobs, SecretKey(base64Decode(b64)), _split(raw).header);
  }

  static Future<Vault> createWithPassword(
    BlobStore blobs,
    String password,
  ) async {
    final dek = await _aead.newSecretKey();
    final v = Vault._(blobs, dek, await _wrap(dek, password));
    await v.save(const {});
    return v;
  }

  /// Devuelve `null` si la contraseña no es la buena.
  static Future<Vault?> openWithPassword(
    BlobStore blobs,
    String password,
  ) async {
    final raw = (await blobs.read(_file))!;
    final header = _split(raw).header;
    final kek = await _kek(
      password,
      base64Decode(header['salt'] as String),
      (header['iter'] as num).toInt(),
    );
    try {
      final dek = await _aead.decrypt(
        _box(base64Decode(header['wrapped'] as String)),
        secretKey: kek,
      );
      return Vault._(blobs, SecretKey(dek), header);
    } on SecretBoxAuthenticationError {
      return null;
    }
  }

  Future<void> changePassword(String password) async {
    _header = await _wrap(_dek, password);
    await save(await load() ?? const {});
  }

  Future<Map<String, Object?>?> load() async {
    final raw = await _blobs.read(_file);
    if (raw == null) return null;
    final body = _split(raw).body;
    final clear = await _aead.decrypt(_box(body), secretKey: _dek);
    return (jsonDecode(utf8.decode(clear)) as Map).cast<String, Object?>();
  }

  Future<void> save(Map<String, Object?> data) async {
    final box = await _aead.encrypt(
      utf8.encode(jsonEncode(data)),
      secretKey: _dek,
    );
    final header = utf8.encode(jsonEncode(_header));
    final out = BytesBuilder(copy: false)
      ..add(_magic)
      ..add((ByteData(4)..setUint32(0, header.length)).buffer.asUint8List())
      ..add(header)
      ..add(box.concatenation());
    await _blobs.write(_file, out.toBytes());
  }

  /// Borra el almacén y su clave (al restablecer el dispositivo).
  static Future<void> wipe(BlobStore blobs) async {
    await blobs.delete(_file);
    if (!kIsWeb) await _storage.delete(key: _dekKey);
  }

  static Future<Map<String, Object?>> _wrap(
    SecretKey dek,
    String password,
  ) async {
    final rng = Random.secure();
    final salt = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));
    final iter = _iterations;
    final kek = await _kek(password, salt, iter);
    final wrapped = await _aead.encrypt(
      await dek.extractBytes(),
      secretKey: kek,
    );
    return {
      'mode': 'password',
      'salt': base64Encode(salt),
      'iter': iter,
      'wrapped': base64Encode(wrapped.concatenation()),
    };
  }

  static Future<SecretKey> _kek(
    String password,
    List<int> salt,
    int iterations,
  ) => Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: iterations,
    bits: 256,
  ).deriveKeyFromPassword(password: password, nonce: salt);

  static SecretBox _box(List<int> bytes) =>
      SecretBox.fromConcatenation(bytes, nonceLength: 12, macLength: 16);

  static ({Map<String, Object?> header, Uint8List body}) _split(Uint8List raw) {
    if (raw.length < 7 || ascii.decode(raw.sublist(0, 3)) != 'NV1') {
      throw const FormatException('Almacén con formato desconocido.');
    }
    final len = ByteData.sublistView(raw, 3, 7).getUint32(0);
    final header = (jsonDecode(utf8.decode(raw.sublist(7, 7 + len))) as Map)
        .cast<String, Object?>();
    return (header: header, body: raw.sublist(7 + len));
  }
}
