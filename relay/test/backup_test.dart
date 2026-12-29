import 'dart:io';

import 'package:pnote_relay/relay.dart';
import 'package:test/test.dart';

final _id = 'a' * 64;
final _key = 'b' * 64;

Future<(int, List<int>, HttpHeaders)> _req(
  RelayServer s,
  String method,
  String id, {
  String? key,
  String? token,
  List<int>? body,
}) async {
  final c = HttpClient();
  try {
    final r = await c.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${s.port}/backup/$id'),
    );
    if (key != null) r.headers.set('x-backup-key', key);
    if (token != null) r.headers.set('x-relay-token', token);
    if (body != null) r.add(body);
    final res = await r.close();
    final bytes = await res.fold<List<int>>([], (a, b) => a..addAll(b));
    return (res.statusCode, bytes, res.headers);
  } finally {
    c.close();
  }
}

void main() {
  test('una sola copia por usuario, que se sobrescribe', () async {
    final dir = await Directory.systemTemp.createTemp('relay-bk');
    var s = await RelayServer.start(
      port: 0,
      dataDir: dir.path,
      address: InternetAddress.loopbackIPv4,
    );
    expect((await _req(s, 'GET', _id)).$1, 404);
    expect((await _req(s, 'PUT', _id, key: _key, body: [1, 2, 3])).$1, 204);
    expect((await _req(s, 'PUT', _id, key: _key, body: [4, 5])).$1, 204);
    final got = await _req(s, 'GET', _id);
    expect(got.$1, 200);
    expect(got.$2, [4, 5]);
    expect(got.$3.value('x-backup-at'), isNotNull);
    // Una sola copia en disco.
    expect(
      Directory('${dir.path}/backups')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.bak'))
          .length,
      1,
    );

    // Sobrevive a reiniciar el servidor.
    await s.close();
    s = await RelayServer.start(
      port: 0,
      dataDir: dir.path,
      address: InternetAddress.loopbackIPv4,
    );
    expect((await _req(s, 'GET', _id)).$2, [4, 5]);

    // Con otra clave no se puede ni pisar ni borrar.
    expect((await _req(s, 'PUT', _id, key: 'c' * 64, body: [9])).$1, 403);
    expect((await _req(s, 'DELETE', _id, key: 'c' * 64)).$1, 403);
    expect((await _req(s, 'DELETE', _id, key: _key)).$1, 204);
    expect((await _req(s, 'GET', _id)).$1, 404);
    await s.close();
    await dir.delete(recursive: true);
  });

  test('ids y claves mal formados, y tamaño máximo', () async {
    final s = await RelayServer.start(
      port: 0,
      address: InternetAddress.loopbackIPv4,
      limits: const RelayLimits(maxBackupBytes: 10),
    );
    expect((await _req(s, 'GET', '../access.json')).$1, anyOf(400, 404));
    expect((await _req(s, 'PUT', _id, key: 'corta', body: [1])).$1, 401);
    expect(
      (await _req(s, 'PUT', _id, key: _key, body: List.filled(11, 0))).$1,
      413,
    );
    await s.close();
  });

  test(
    'en un servidor con invitación, solo escriben los autorizados',
    () async {
      final s = await RelayServer.start(
        port: 0,
        address: InternetAddress.loopbackIPv4,
        adminCode: 'secreto',
      );
      expect((await _req(s, 'PUT', _id, key: _key, body: [1])).$1, 401);
      expect(
        (await _req(s, 'PUT', _id, key: _key, token: 'f' * 64, body: [1])).$1,
        401,
      );
      // Leer no pide nada: la copia va cifrada y el id sale de la contraseña.
      expect((await _req(s, 'GET', _id)).$1, 404);
      await s.close();
    },
  );

  test('frena a quien prueba muchos ids', () async {
    final s = await RelayServer.start(
      port: 0,
      address: InternetAddress.loopbackIPv4,
    );
    var last = 0;
    for (var i = 0; i < 31; i++) {
      last = (await _req(s, 'GET', i.toRadixString(16).padLeft(64, '0'))).$1;
    }
    expect(last, 429);
    await s.close();
  });
}
