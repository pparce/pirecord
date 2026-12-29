import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;

// Copia de seguridad en tu servidor (el de reenvío): una sola copia, que se sobrescribe,
// cifrada con la contraseña del backup antes de salir del teléfono. El servidor solo
// guarda bytes que no puede leer.
//
// Dónde va la copia (el «hueco») y la clave para escribir en él salen también de la
// contraseña del backup, así que desde un dispositivo en blanco basta con ella para
// encontrarla y abrirla. Nadie más puede pisarla: la primera escritura fija la clave.

class ServerBackupException implements Exception {
  const ServerBackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// El hueco de la copia en el servidor.
class ServerSlot {
  const ServerSlot(this.id, this.writeKey);

  /// Qué copia es (64 hex). No es secreto en sí, pero solo lo sabe quien sabe la
  /// contraseña.
  final String id;

  /// Lo que hace falta para escribirla o borrarla (64 hex).
  final String writeKey;

  /// Sal fija: el mismo hueco desde cualquier dispositivo con la misma contraseña.
  static const _salt = 'pirecord/server-backup/v1';
  static const iterations = 310000;

  static Future<ServerSlot> derive(
    String password, {
    int iterations = iterations,
  }) async {
    final k = await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 512,
    ).deriveKeyFromPassword(password: password, nonce: utf8.encode(_salt));
    final b = await k.extractBytes();
    return ServerSlot(_hex(b.sublist(0, 32)), _hex(b.sublist(32)));
  }

  Map<String, Object?> toJson() => {'id': id, 'key': writeKey};

  static ServerSlot? fromJson(Map<String, Object?>? j) {
    final id = j?['id'], key = j?['key'];
    if (id is! String || key is! String) return null;
    return ServerSlot(id, key);
  }

  static String _hex(List<int> b) =>
      b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
}

/// La dirección HTTP de las copias a partir de la del servidor de reenvío
/// (`wss://dominio/relay` → `https://dominio/backup/`). `null` si no hay servidor.
Uri? backupBase(String relayUrl) {
  final u = Uri.tryParse(relayUrl.trim());
  if (u == null || u.host.isEmpty) return null;
  final scheme = switch (u.scheme) {
    'wss' || 'https' => 'https',
    'ws' || 'http' => 'http',
    _ => null,
  };
  if (scheme == null) return null;
  return Uri(
    scheme: scheme,
    host: u.host,
    port: u.hasPort ? u.port : null,
    path: '/backup/',
  );
}

/// Habla con el servidor. [client] solo para los tests.
class ServerBackupClient {
  ServerBackupClient(this.base, {http.Client? client})
    : _client = client ?? http.Client();

  final Uri base;
  final http.Client _client;

  static const _timeout = Duration(seconds: 60);

  Uri _url(ServerSlot s) => base.resolve(s.id);

  /// Sube (sustituye) la copia. Devuelve la hora a la que quedó guardada.
  Future<DateTime> upload(
    ServerSlot s,
    Uint8List bytes, {
    String? relayToken,
  }) async {
    final res = await _send(
      () => _client.put(
        _url(s),
        headers: {
          'x-backup-key': s.writeKey,
          'x-relay-token': ?relayToken,
          'content-type': 'application/octet-stream',
        },
        body: bytes,
      ),
    );
    switch (res.statusCode) {
      case 204 || 200:
        final at = int.tryParse(res.headers['x-backup-at'] ?? '');
        return at == null
            ? DateTime.now()
            : DateTime.fromMillisecondsSinceEpoch(at);
      case 403:
        throw const ServerBackupException(
          'Sul server c\'è già una copia di un\'altra persona con questa password: '
          'cambia la password del backup.',
        );
      case 401:
        throw const ServerBackupException(
          'Il server accetta solo dispositivi invitati: collegati prima con un invito '
          '(Impostazioni › Internet).',
        );
      case 413:
        throw const ServerBackupException(
          'Backup troppo grande per il server.',
        );
      case 507:
        throw const ServerBackupException('Il server è pieno.');
      default:
        throw ServerBackupException('Il server ha risposto ${res.statusCode}.');
    }
  }

  /// La copia, o `null` si no hay ninguna con esa contraseña.
  Future<({Uint8List bytes, DateTime at})?> download(ServerSlot s) async {
    final res = await _send(() => _client.get(_url(s)));
    switch (res.statusCode) {
      case 200:
        final at = int.tryParse(res.headers['x-backup-at'] ?? '');
        return (
          bytes: res.bodyBytes,
          at: at == null
              ? DateTime.now()
              : DateTime.fromMillisecondsSinceEpoch(at),
        );
      case 404:
        return null;
      case 429:
        throw const ServerBackupException(
          'Troppi tentativi: riprova tra qualche minuto.',
        );
      default:
        throw ServerBackupException('Il server ha risposto ${res.statusCode}.');
    }
  }

  /// Borra la copia del servidor (si es tuya). Sin copia, no pasa nada.
  Future<void> delete(ServerSlot s) async {
    final res = await _send(
      () => _client.delete(_url(s), headers: {'x-backup-key': s.writeKey}),
    );
    if (res.statusCode != 204 && res.statusCode != 404) {
      throw ServerBackupException('Il server ha risposto ${res.statusCode}.');
    }
  }

  static Future<http.Response> _send(Future<http.Response> Function() f) async {
    try {
      return await f().timeout(_timeout);
    } catch (_) {
      throw const ServerBackupException(
        'Server non raggiungibile. Riprovo più tardi.',
      );
    }
  }
}
